#include "../../windows/runner/alarm_scheduler.h"

#include <taskschd.h>
#include <sddl.h>
#include <wrl/client.h>
#include <cstdio>
#include <filesystem>
#include <iostream>
#include <vector>

using Microsoft::WRL::ComPtr;

namespace {
class Bstr {
 public:
  explicit Bstr(const std::wstring& text) : value_(SysAllocString(text.c_str())) {}
  ~Bstr() { SysFreeString(value_); }
  operator BSTR() const { return value_; }
 private:
  BSTR value_;
};
class ComScope {
 public:
  ComScope() : status(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED)) {}
  ~ComScope() { if (SUCCEEDED(status)) CoUninitialize(); }
  HRESULT status;
};
bool Check(bool condition, const char* message) {
  if (!condition) std::cerr << "FAIL: " << message << "\n";
  return condition;
}
bool ReadString(HRESULT result, BSTR raw, const std::wstring& expected, const char* label) {
  const std::wstring value = raw ? raw : L"";
  SysFreeString(raw);
  return Check(SUCCEEDED(result) && value == expected, label);
}
std::wstring CurrentSid() {
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return {};
  DWORD length = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &length);
  std::vector<BYTE> bytes(length);
  const BOOL read = GetTokenInformation(token, TokenUser, bytes.data(), length, &length);
  CloseHandle(token);
  if (!read) return {};
  LPWSTR text = nullptr;
  if (!ConvertSidToStringSidW(reinterpret_cast<TOKEN_USER*>(bytes.data())->User.Sid, &text)) return {};
  const std::wstring result(text);
  LocalFree(text);
  return result;
}
bool IdentityMatches(BSTR raw, const std::wstring& expected_sid) {
  if (!raw) return false;
  if (std::wstring(raw) == expected_sid) return true;
  DWORD sid_length = 0, domain_length = 0;
  SID_NAME_USE use{};
  LookupAccountNameW(nullptr, raw, nullptr, &sid_length, nullptr, &domain_length, &use);
  if (sid_length == 0) return false;
  std::vector<BYTE> actual(sid_length);
  std::vector<wchar_t> domain(domain_length);
  if (!LookupAccountNameW(nullptr, raw, actual.data(), &sid_length,
      domain.data(), &domain_length, &use)) return false;
  PSID expected = nullptr;
  if (!ConvertStringSidToSidW(expected_sid.c_str(), &expected)) return false;
  const bool same = EqualSid(actual.data(), expected) != FALSE;
  LocalFree(expected);
  return same;
}
bool TimeTicks(const std::wstring& text, LONGLONG* result) {
  SYSTEMTIME time{};
  if (swscanf_s(text.c_str(), L"%4hu-%2hu-%2huT%2hu:%2hu:%2hu",
      &time.wYear, &time.wMonth, &time.wDay, &time.wHour, &time.wMinute, &time.wSecond) != 6) return false;
  FILETIME file{};
  if (!SystemTimeToFileTime(&time, &file)) return false;
  ULARGE_INTEGER ticks{};
  ticks.LowPart = file.dwLowDateTime;
  ticks.HighPart = file.dwHighDateTime;
  *result = static_cast<LONGLONG>(ticks.QuadPart);
  return true;
}
bool BoundaryMatches(BSTR raw, const std::wstring& expected) {
  if (!raw) return false;
  const std::wstring actual(raw);
  if (actual == expected) return true;
  // Windows canonicalizes a Z boundary to the local date with an explicit
  // timezone offset. Compare instants, not the textual timezone representation.
  if (actual.size() != 25 || (actual[19] != L'+' && actual[19] != L'-')) return false;
  int hours = 0, minutes = 0;
  if (swscanf_s(actual.c_str() + 20, L"%2d:%2d", &hours, &minutes) != 2) return false;
  LONGLONG observed = 0, wanted = 0;
  if (!TimeTicks(actual, &observed) || !TimeTicks(expected, &wanted)) return false;
  const LONGLONG offset = (hours * 60LL + minutes) * 60LL * 10000000LL;
  observed += actual[19] == L'+' ? -offset : offset;
  return observed == wanted;
}

std::wstring Tomorrow() {
  FILETIME now{};
  GetSystemTimeAsFileTime(&now);
  ULARGE_INTEGER ticks{};
  ticks.LowPart = now.dwLowDateTime;
  ticks.HighPart = now.dwHighDateTime;
  ticks.QuadPart += 86400ULL * 10000000ULL;
  now.dwLowDateTime = ticks.LowPart;
  now.dwHighDateTime = ticks.HighPart;
  SYSTEMTIME time{};
  FileTimeToSystemTime(&now, &time);
  wchar_t text[32]{};
  swprintf_s(text, L"%04u-%02u-%02uT%02u:%02u:%02uZ",
      static_cast<unsigned>(time.wYear), static_cast<unsigned>(time.wMonth),
      static_cast<unsigned>(time.wDay), static_cast<unsigned>(time.wHour),
      static_cast<unsigned>(time.wMinute), static_cast<unsigned>(time.wSecond));
  return text;
}
bool ValidateNormalization() {
  std::wstring output;
  bool ok = true;
  ok &= Check(grigoras::NormalizeAlarmWakeTime(L"2026-12-31T23:59:59.001Z", &output) && output == L"2027-01-01T00:00:00Z", "Fraction rounds up across year boundary");
  ok &= Check(grigoras::NormalizeAlarmWakeTime(L"2028-02-29T12:34:56.000000Z", &output) && output == L"2028-02-29T12:34:56Z", "Zero fraction and leap day normalize");
  for (const auto* invalid : {L"2026-02-29T12:00:00Z", L"2026-11-23T24:00:00Z", L"2026-11-23T12:00:00+02:00", L"2026-11-23T12:00:00.Z", L"2026-11-23T12:00:00.abcZ", L"2026-11-23T12:00:00"}) {
    ok &= Check(!grigoras::NormalizeAlarmWakeTime(invalid, &output), "Invalid UTC timestamp rejected");
  }
  return ok;
}

bool InspectRegisteredTask(const std::wstring& sid, const std::wstring& boundary) {
  ComScope apartment;
  if (!Check(SUCCEEDED(apartment.status), "Initialize test COM")) return false;
  VARIANT empty{};
  VariantInit(&empty);
  ComPtr<ITaskService> service;
  if (!Check(SUCCEEDED(CoCreateInstance(CLSID_TaskScheduler, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(service.GetAddressOf()))), "Open scheduler for inspection")) return false;
  if (!Check(SUCCEEDED(service->Connect(empty, empty, empty, empty)), "Connect for inspection")) return false;
  ComPtr<ITaskFolder> folder;
  if (!Check(SUCCEEDED(service->GetFolder(Bstr(L"\\"), folder.GetAddressOf())), "Open root folder")) return false;
  ComPtr<IRegisteredTask> task;
  if (!Check(SUCCEEDED(folder->GetTask(Bstr(L"Grigoras.Alarm." + sid + L".SelfTest"), task.GetAddressOf())), "Read isolated SelfTest task")) return false;
  ComPtr<ITaskDefinition> definition;
  if (!Check(SUCCEEDED(task->get_Definition(definition.GetAddressOf())), "Read task definition")) return false;
  bool ok = true;
  ComPtr<IPrincipal> principal;
  if (!Check(SUCCEEDED(definition->get_Principal(principal.GetAddressOf())), "Read principal")) return false;
  TASK_LOGON_TYPE logon = TASK_LOGON_NONE;
  TASK_RUNLEVEL_TYPE runlevel = TASK_RUNLEVEL_HIGHEST;
  ok &= Check(SUCCEEDED(principal->get_LogonType(&logon)) && logon == TASK_LOGON_INTERACTIVE_TOKEN, "Existing interactive token, no password");
  ok &= Check(SUCCEEDED(principal->get_RunLevel(&runlevel)) && runlevel == TASK_RUNLEVEL_LUA, "Normal user privilege");
  BSTR raw = nullptr;
  HRESULT hr = principal->get_UserId(&raw);
  ok &= Check(SUCCEEDED(hr) && IdentityMatches(raw, sid), "Task belongs to current user SID");
  SysFreeString(raw);
  ComPtr<ITaskSettings> settings;
  if (!Check(SUCCEEDED(definition->get_Settings(settings.GetAddressOf())), "Read task settings")) return false;
  VARIANT_BOOL value = VARIANT_FALSE;
  ok &= Check(SUCCEEDED(settings->get_StartWhenAvailable(&value)) && value == VARIANT_TRUE, "Missed trigger recovery enabled");
  ok &= Check(SUCCEEDED(settings->get_DisallowStartIfOnBatteries(&value)) && value == VARIANT_FALSE, "Start on battery");
  ok &= Check(SUCCEEDED(settings->get_StopIfGoingOnBatteries(&value)) && value == VARIANT_FALSE, "Continue on battery");
  ok &= Check(SUCCEEDED(settings->get_RunOnlyIfIdle(&value)) && value == VARIANT_FALSE, "No idle requirement");
  ok &= Check(SUCCEEDED(settings->get_RunOnlyIfNetworkAvailable(&value)) && value == VARIANT_FALSE, "No network requirement");
  ok &= Check(SUCCEEDED(settings->get_WakeToRun(&value)) && value == VARIANT_FALSE, "No sleep wake-up requirement");
  TASK_INSTANCES_POLICY multiple = TASK_INSTANCES_PARALLEL;
  ok &= Check(SUCCEEDED(settings->get_MultipleInstances(&multiple)) && multiple == TASK_INSTANCES_IGNORE_NEW, "Ignore duplicate scheduled instances");
  raw = nullptr;
  hr = settings->get_ExecutionTimeLimit(&raw);
  ok &= ReadString(hr, raw, L"PT0S", "No forced runtime limit");
  ComPtr<ITriggerCollection> triggers;
  if (!Check(SUCCEEDED(definition->get_Triggers(triggers.GetAddressOf())), "Read triggers")) return false;
  LONG count = 0;
  ok &= Check(SUCCEEDED(triggers->get_Count(&count)) && count == 1, "Exactly one time trigger");
  ComPtr<ITrigger> trigger;
  if (!Check(SUCCEEDED(triggers->get_Item(1, trigger.GetAddressOf())), "Read trigger")) return false;
  TASK_TRIGGER_TYPE2 type = TASK_TRIGGER_EVENT;
  ok &= Check(SUCCEEDED(trigger->get_Type(&type)) && type == TASK_TRIGGER_TIME, "Time trigger type");
  raw = nullptr;
  hr = trigger->get_StartBoundary(&raw);
  ok &= Check(SUCCEEDED(hr) && BoundaryMatches(raw, boundary), "UTC alarm trigger preserved");
  SysFreeString(raw);
  ComPtr<IActionCollection> actions;
  if (!Check(SUCCEEDED(definition->get_Actions(actions.GetAddressOf())), "Read actions")) return false;
  count = 0;
  ok &= Check(SUCCEEDED(actions->get_Count(&count)) && count == 1, "Exactly one executable action");
  ComPtr<IAction> action;
  if (!Check(SUCCEEDED(actions->get_Item(1, action.GetAddressOf())), "Read action")) return false;
  ComPtr<IExecAction> exec;
  if (!Check(SUCCEEDED(action.As(&exec)), "Executable action interface")) return false;
  raw = nullptr;
  hr = exec->get_Arguments(&raw);
  ok &= ReadString(hr, raw, L"--alarm-wakeup", "Alarm wake launch argument");
  std::vector<wchar_t> path(32768);
  const DWORD length = GetModuleFileNameW(nullptr, path.data(), static_cast<DWORD>(path.size()));
  const std::wstring executable(path.data(), length);
  raw = nullptr;
  hr = exec->get_Path(&raw);
  ok &= ReadString(hr, raw, executable, "Exact current executable path");
  raw = nullptr;
  hr = exec->get_WorkingDirectory(&raw);
  ok &= ReadString(hr, raw, std::filesystem::path(executable).parent_path().wstring(), "Executable working directory");
  return ok;
}
}  // namespace

int main(int argc, char**) {
  // If an interrupted test ever leaves its future task behind, the action must
  // never create another task or run a recursive test when it eventually fires.
  if (argc > 1) return 0;
  if (!ValidateNormalization()) return 1;
  const std::wstring sid = CurrentSid();
  if (!Check(!sid.empty(), "Obtain test user SID")) return 1;
  const auto boundary = Tomorrow();
  const auto registered = grigoras::ScheduleAlarmWake(boundary, true);
  bool ok = Check(SUCCEEDED(registered.status), registered.message.c_str());
  if (ok) ok = InspectRegisteredTask(sid, boundary);
  const auto removed = grigoras::ScheduleAlarmWake(std::nullopt, true);
  ok &= Check(SUCCEEDED(removed.status), removed.message.c_str());
  // Removing the same own task twice is intentionally idempotent.
  const auto removed_again = grigoras::ScheduleAlarmWake(std::nullopt, true);
  ok &= Check(SUCCEEDED(removed_again.status), "Missing own SelfTest task cancellation succeeds");
  if (ok) std::cout << "PASS: UTC normalization, isolated Task Scheduler registration, properties, and cleanup\n";
  return ok ? 0 : 1;
}
