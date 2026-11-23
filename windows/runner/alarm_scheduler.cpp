#include "alarm_scheduler.h"

#include <taskschd.h>
#include <sddl.h>
#include <wrl/client.h>

#include <cstdio>
#include <filesystem>
#include <vector>

namespace grigoras {
namespace {
using Microsoft::WRL::ComPtr;

class ComApartment {
 public:
  ComApartment() : result_(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED)) {}
  ~ComApartment() { if (SUCCEEDED(result_)) CoUninitialize(); }
  HRESULT result() const {
    return result_ == RPC_E_CHANGED_MODE ? S_OK : result_;
  }
 private:
  HRESULT result_;
};

class Bstr {
 public:
  explicit Bstr(const std::wstring& text) : value_(SysAllocString(text.c_str())) {}
  ~Bstr() { SysFreeString(value_); }
  Bstr(const Bstr&) = delete;
  Bstr& operator=(const Bstr&) = delete;
  operator BSTR() const { return value_; }
  bool valid() const { return value_ != nullptr; }
 private:
  BSTR value_;
};

class Variant {
 public:
  Variant() { VariantInit(&value_); }
  explicit Variant(const std::wstring& text) : Variant() {
    value_.vt = VT_BSTR;
    value_.bstrVal = SysAllocString(text.c_str());
  }
  ~Variant() { VariantClear(&value_); }
  Variant(const Variant&) = delete;
  Variant& operator=(const Variant&) = delete;
  VARIANT get() const { return value_; }
  bool valid() const { return value_.vt != VT_BSTR || value_.bstrVal != nullptr; }
 private:
  VARIANT value_;
};

std::string Utf8(const std::wstring& text) {
  if (text.empty()) return {};
  const int count = WideCharToMultiByte(CP_UTF8, 0, text.c_str(),
      static_cast<int>(text.size()), nullptr, 0, nullptr, nullptr);
  std::string output(count, '\0');
  if (count > 0) WideCharToMultiByte(CP_UTF8, 0, text.c_str(),
      static_cast<int>(text.size()), output.data(), count, nullptr, nullptr);
  return output;
}

AlarmScheduleResult Error(HRESULT status, const char* operation) {
  wchar_t* system_message = nullptr;
  const DWORD count = FormatMessageW(FORMAT_MESSAGE_ALLOCATE_BUFFER |
      FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS,
      nullptr, static_cast<DWORD>(status), 0,
      reinterpret_cast<LPWSTR>(&system_message), 0, nullptr);
  char hex[16]{};
  std::snprintf(hex, sizeof(hex), "0x%08lX", static_cast<unsigned long>(status));
  std::string message = std::string(operation) + " (" + hex + ").";
  if (count && system_message) {
    message += " " + Utf8(std::wstring(system_message, count));
  }
  if (system_message) LocalFree(system_message);
  if (status == E_ACCESSDENIED) {
    message += " Windows policy denied this user's scheduled task. Check Task Scheduler permissions.";
  } else if (status == HRESULT_FROM_WIN32(ERROR_SERVICE_DISABLED) ||
             status == SCHED_E_SERVICE_NOT_RUNNING) {
    message += " The Windows Task Scheduler service must be available.";
  }
  return {status, message};
}

HRESULT CurrentUserSid(std::wstring* sid) {
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) {
    return HRESULT_FROM_WIN32(GetLastError());
  }
  DWORD length = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &length);
  if (length == 0) {
    const HRESULT error = HRESULT_FROM_WIN32(GetLastError());
    CloseHandle(token);
    return error;
  }
  std::vector<BYTE> bytes(length);
  if (!GetTokenInformation(token, TokenUser, bytes.data(), length, &length)) {
    const HRESULT error = HRESULT_FROM_WIN32(GetLastError());
    CloseHandle(token);
    return error;
  }
  CloseHandle(token);
  LPWSTR text = nullptr;
  const auto* user = reinterpret_cast<const TOKEN_USER*>(bytes.data());
  if (!ConvertSidToStringSidW(user->User.Sid, &text)) {
    return HRESULT_FROM_WIN32(GetLastError());
  }
  *sid = text;
  LocalFree(text);
  return S_OK;
}

HRESULT ExecutablePath(std::wstring* path) {
  std::vector<wchar_t> buffer(32768);
  const DWORD length = GetModuleFileNameW(nullptr, buffer.data(),
      static_cast<DWORD>(buffer.size()));
  if (!length) return HRESULT_FROM_WIN32(GetLastError());
  if (length >= buffer.size()) return HRESULT_FROM_WIN32(ERROR_FILENAME_EXCED_RANGE);
  path->assign(buffer.data(), length);
  return S_OK;
}

int Digits(const std::wstring& text, size_t start, size_t count) {
  int result = 0;
  for (size_t i = start; i < start + count; ++i) {
    if (text[i] < L'0' || text[i] > L'9') return -1;
    result = result * 10 + static_cast<int>(text[i] - L'0');
  }
  return result;
}
}  // namespace

bool NormalizeAlarmWakeTime(const std::wstring& input, std::wstring* output) {
  if (!output || input.size() < 20 || input.size() > 30 ||
      input[4] != L'-' || input[7] != L'-' || input[10] != L'T' ||
      input[13] != L':' || input[16] != L':' || input.back() != L'Z') return false;
  bool round_up = false;
  if (input.size() != 20) {
    if (input.size() < 22 || input[19] != L'.') return false;
    for (size_t i = 20; i + 1 < input.size(); ++i) {
      if (input[i] < L'0' || input[i] > L'9') return false;
      round_up = round_up || input[i] != L'0';
    }
  }
  const int year = Digits(input, 0, 4), month = Digits(input, 5, 2),
      day = Digits(input, 8, 2), hour = Digits(input, 11, 2),
      minute = Digits(input, 14, 2), second = Digits(input, 17, 2);
  if (year < 1601 || year > 9999 || month < 1 || month > 12 ||
      day < 1 || day > 31 || hour < 0 || hour > 23 ||
      minute < 0 || minute > 59 || second < 0 || second > 59) return false;
  SYSTEMTIME time{};
  time.wYear = static_cast<WORD>(year);
  time.wMonth = static_cast<WORD>(month);
  time.wDay = static_cast<WORD>(day);
  time.wHour = static_cast<WORD>(hour);
  time.wMinute = static_cast<WORD>(minute);
  time.wSecond = static_cast<WORD>(second);
  FILETIME file{};
  if (!SystemTimeToFileTime(&time, &file)) return false;
  SYSTEMTIME checked{};
  if (!FileTimeToSystemTime(&file, &checked) || checked.wYear != time.wYear ||
      checked.wMonth != time.wMonth || checked.wDay != time.wDay) return false;
  if (round_up) {
    ULARGE_INTEGER ticks{};
    ticks.LowPart = file.dwLowDateTime;
    ticks.HighPart = file.dwHighDateTime;
    ticks.QuadPart += 10000000ULL;
    file.dwLowDateTime = ticks.LowPart;
    file.dwHighDateTime = ticks.HighPart;
    if (!FileTimeToSystemTime(&file, &checked) || checked.wYear > 9999) return false;
  }
  wchar_t normalized[32]{};
  swprintf_s(normalized, L"%04u-%02u-%02uT%02u:%02u:%02uZ",
      static_cast<unsigned>(checked.wYear), static_cast<unsigned>(checked.wMonth),
      static_cast<unsigned>(checked.wDay), static_cast<unsigned>(checked.wHour),
      static_cast<unsigned>(checked.wMinute), static_cast<unsigned>(checked.wSecond));
  *output = normalized;
  return true;
}

AlarmScheduleResult ScheduleAlarmWake(const std::optional<std::wstring>& utc_start, bool self_test) {
  std::wstring normalized;
  if (utc_start && !NormalizeAlarmWakeTime(*utc_start, &normalized)) {
    return Error(E_INVALIDARG, "Expected a valid UTC ISO alarm timestamp ending in Z");
  }
  ComApartment apartment;
  if (FAILED(apartment.result())) return Error(apartment.result(), "Initialize scheduler COM access");
  std::wstring sid;
  HRESULT hr = CurrentUserSid(&sid);
  if (FAILED(hr)) return Error(hr, "Read current Windows user identity");
  const std::wstring task_name = L"Grigoras.Alarm." + sid + (self_test ? L".SelfTest" : L"");
  Bstr name(task_name), root_name(L"\\");
  if (!name.valid() || !root_name.valid()) return Error(E_OUTOFMEMORY, "Allocate task name");
  ComPtr<ITaskService> service;
  hr = CoCreateInstance(CLSID_TaskScheduler, nullptr, CLSCTX_INPROC_SERVER,
      IID_PPV_ARGS(service.GetAddressOf()));
  if (FAILED(hr)) return Error(hr, "Open Windows Task Scheduler");
  Variant empty;
  hr = service->Connect(empty.get(), empty.get(), empty.get(), empty.get());
  if (FAILED(hr)) return Error(hr, "Connect to Windows Task Scheduler for the current user");
  ComPtr<ITaskFolder> root;
  hr = service->GetFolder(root_name, root.GetAddressOf());
  if (FAILED(hr)) return Error(hr, "Open Task Scheduler root folder");
  if (!utc_start) {
    hr = root->DeleteTask(name, 0);
    if (hr == HRESULT_FROM_WIN32(ERROR_FILE_NOT_FOUND) ||
        hr == HRESULT_FROM_WIN32(ERROR_PATH_NOT_FOUND)) hr = S_OK;
    return FAILED(hr) ? Error(hr, "Remove this user's Grigoras alarm task") : AlarmScheduleResult{};
  }
  ComPtr<ITaskDefinition> definition;
  hr = service->NewTask(0, definition.GetAddressOf());
  if (FAILED(hr)) return Error(hr, "Create alarm task definition");
  ComPtr<IRegistrationInfo> registration;
  hr = definition->get_RegistrationInfo(registration.GetAddressOf());
  if (FAILED(hr)) return Error(hr, "Read task registration settings");
  Bstr author(L"Grigoras"), description(L"Reopens Grigoras for the next local alarm while this user is logged in.");
  if (!author.valid() || !description.valid()) return Error(E_OUTOFMEMORY, "Allocate task description");
  if (FAILED(hr = registration->put_Author(author))) return Error(hr, "Set task author");
  if (FAILED(hr = registration->put_Description(description))) return Error(hr, "Set task description");
  ComPtr<IPrincipal> principal;
  hr = definition->get_Principal(principal.GetAddressOf());
  if (FAILED(hr)) return Error(hr, "Read task execution identity");
  Bstr user_sid(sid);
  if (!user_sid.valid()) return Error(E_OUTOFMEMORY, "Allocate user identity");
  if (FAILED(hr = principal->put_UserId(user_sid))) return Error(hr, "Set current-user task identity");
  if (FAILED(hr = principal->put_LogonType(TASK_LOGON_INTERACTIVE_TOKEN))) return Error(hr, "Set logged-in-user execution");
  if (FAILED(hr = principal->put_RunLevel(TASK_RUNLEVEL_LUA))) return Error(hr, "Set normal-privilege execution");
  ComPtr<ITaskSettings> settings;
  hr = definition->get_Settings(settings.GetAddressOf());
  if (FAILED(hr)) return Error(hr, "Read alarm task settings");
  if (FAILED(hr = settings->put_Enabled(VARIANT_TRUE))) return Error(hr, "Enable alarm task");
  if (FAILED(hr = settings->put_StartWhenAvailable(VARIANT_TRUE))) return Error(hr, "Allow delayed recovery of missed alarms");
  if (FAILED(hr = settings->put_DisallowStartIfOnBatteries(VARIANT_FALSE))) return Error(hr, "Allow alarms on battery power");
  if (FAILED(hr = settings->put_StopIfGoingOnBatteries(VARIANT_FALSE))) return Error(hr, "Keep alarms running on battery power");
  if (FAILED(hr = settings->put_RunOnlyIfIdle(VARIANT_FALSE))) return Error(hr, "Allow alarms while the computer is in use");
  if (FAILED(hr = settings->put_RunOnlyIfNetworkAvailable(VARIANT_FALSE))) return Error(hr, "Keep alarms independent of network access");
  if (FAILED(hr = settings->put_WakeToRun(VARIANT_FALSE))) return Error(hr, "Disable sleep-wake requirements");
  if (FAILED(hr = settings->put_MultipleInstances(TASK_INSTANCES_IGNORE_NEW))) return Error(hr, "Avoid duplicate scheduled instances");
  Bstr unlimited(L"PT0S");
  if (!unlimited.valid()) return Error(E_OUTOFMEMORY, "Allocate execution limit");
  if (FAILED(hr = settings->put_ExecutionTimeLimit(unlimited))) return Error(hr, "Keep the companion running after an alarm");
  ComPtr<ITriggerCollection> triggers;
  hr = definition->get_Triggers(triggers.GetAddressOf());
  if (FAILED(hr)) return Error(hr, "Read task triggers");
  ComPtr<ITrigger> trigger;
  hr = triggers->Create(TASK_TRIGGER_TIME, trigger.GetAddressOf());
  if (FAILED(hr)) return Error(hr, "Create one-time alarm trigger");
  Bstr boundary(normalized), end_boundary(L"9999-12-31T23:59:59Z");
  if (!boundary.valid() || !end_boundary.valid()) return Error(E_OUTOFMEMORY, "Allocate UTC alarm boundary");
  if (FAILED(hr = trigger->put_StartBoundary(boundary))) return Error(hr, "Set UTC alarm time");
  // StartWhenAvailable applies to finite time triggers with an end boundary.
  if (FAILED(hr = trigger->put_EndBoundary(end_boundary))) return Error(hr, "Set missed-alarm recovery boundary");
  if (FAILED(hr = trigger->put_Enabled(VARIANT_TRUE))) return Error(hr, "Enable alarm trigger");
  ComPtr<IActionCollection> actions;
  hr = definition->get_Actions(actions.GetAddressOf());
  if (FAILED(hr)) return Error(hr, "Read task actions");
  ComPtr<IAction> action;
  hr = actions->Create(TASK_ACTION_EXEC, action.GetAddressOf());
  if (FAILED(hr)) return Error(hr, "Create app-launch action");
  ComPtr<IExecAction> exec;
  hr = action.As(&exec);
  if (FAILED(hr)) return Error(hr, "Open executable action settings");
  std::wstring executable;
  hr = ExecutablePath(&executable);
  if (FAILED(hr)) return Error(hr, "Locate the installed Grigoras executable");
  Bstr path(executable), arguments(L"--alarm-wakeup"),
      working_directory(std::filesystem::path(executable).parent_path().wstring());
  if (!path.valid() || !arguments.valid() || !working_directory.valid()) return Error(E_OUTOFMEMORY, "Allocate app-launch paths");
  if (FAILED(hr = exec->put_Path(path))) return Error(hr, "Set Grigoras executable");
  if (FAILED(hr = exec->put_Arguments(arguments))) return Error(hr, "Set alarm launch argument");
  if (FAILED(hr = exec->put_WorkingDirectory(working_directory))) return Error(hr, "Set Grigoras working directory");
  Variant user(sid);
  if (!user.valid()) return Error(E_OUTOFMEMORY, "Allocate registration identity");
  ComPtr<IRegisteredTask> registered;
  hr = root->RegisterTaskDefinition(name, definition.Get(), TASK_CREATE_OR_UPDATE,
      user.get(), empty.get(), TASK_LOGON_INTERACTIVE_TOKEN, empty.get(), registered.GetAddressOf());
  if (FAILED(hr)) return Error(hr, "Register this user's alarm launch task");
  return {};
}

}  // namespace grigoras
