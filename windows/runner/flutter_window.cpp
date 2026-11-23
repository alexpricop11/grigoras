#include "flutter_window.h"

#include <optional>
#include <algorithm>
#include <cmath>
#include <mmsystem.h>
#include "resource.h"
#include "input_region.h"
#include "alarm_scheduler.h"
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  flutter::MethodChannel<flutter::EncodableValue> channel(
      flutter_controller_->engine()->messenger(), "grigoras/windows",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "scheduleAlarmWake") {
      const auto* args = call.arguments();
      std::optional<std::wstring> start;
      if (args && !std::holds_alternative<std::monostate>(*args)) {
        const auto* text = std::get_if<std::string>(args);
        // UTC ISO timestamps are ASCII. Reject embedded NUL / unexpected bytes
        // rather than accepting a truncated or locale-dependent boundary.
        if (!text || text->size() > 30 || text->find_first_not_of(
              "0123456789-T:.Z") != std::string::npos) {
          result->Error("alarm-scheduler", "Expected a UTC ISO timestamp or null");
          return;
        }
        start = std::wstring(text->begin(), text->end());
      }
      const auto scheduled = grigoras::ScheduleAlarmWake(start);
      if (FAILED(scheduled.status)) {
        result->Error("alarm-scheduler", scheduled.message,
                      flutter::EncodableValue(static_cast<int64_t>(scheduled.status)));
        return;
      }
      result->Success();
      return;
    }
    if (call.method_name() == "startAlarmSound" ||
        call.method_name() == "playNotificationSound") {
      const bool loop = call.method_name() == "startAlarmSound";
      const DWORD flags = SND_RESOURCE | SND_ASYNC | SND_NODEFAULT |
                          (loop ? SND_LOOP : 0);
      if (!PlaySoundW(MAKEINTRESOURCEW(IDR_ALARM_SOUND),
                      GetModuleHandleW(nullptr), flags)) {
        result->Error("alarm-audio", "Windows could not start the alarm sound");
        return;
      }
      result->Success();
      return;
    }
    if (call.method_name() == "stopAlarmSound") {
      if (!PlaySoundW(nullptr, nullptr, 0)) {
        result->Error("alarm-audio", "Windows could not stop the alarm sound");
        return;
      }
      result->Success();
      return;
    }
    if (call.method_name() == "walkGeometry") {
      RECT bounds{};
      GetWindowRect(GetHandle(), &bounds);
      flutter::EncodableList areas;
      EnumDisplayMonitors(nullptr, nullptr, [](HMONITOR monitor, HDC, LPRECT, LPARAM data) -> BOOL {
        MONITORINFO info{sizeof(MONITORINFO)};
        if (GetMonitorInfoW(monitor, &info)) {
          auto* output = reinterpret_cast<flutter::EncodableList*>(data);
          output->emplace_back(flutter::EncodableList{
            flutter::EncodableValue(static_cast<double>(info.rcWork.left)),
            flutter::EncodableValue(static_cast<double>(info.rcWork.top)),
            flutter::EncodableValue(static_cast<double>(info.rcWork.right)),
            flutter::EncodableValue(static_cast<double>(info.rcWork.bottom))});
        }
        return TRUE;
      }, reinterpret_cast<LPARAM>(&areas));
      result->Success(flutter::EncodableMap{
        {flutter::EncodableValue("x"), flutter::EncodableValue(static_cast<double>(bounds.left))},
        {flutter::EncodableValue("y"), flutter::EncodableValue(static_cast<double>(bounds.top))},
        {flutter::EncodableValue("width"), flutter::EncodableValue(static_cast<double>(bounds.right - bounds.left))},
        {flutter::EncodableValue("height"), flutter::EncodableValue(static_cast<double>(bounds.bottom - bounds.top))},
        {flutter::EncodableValue("areas"), flutter::EncodableValue(areas)}});
      return;
    }
    if (call.method_name() == "setWalkPosition") {
      const auto* args = call.arguments();
      const auto* point = args ? std::get_if<flutter::EncodableList>(args) : nullptr;
      if (!point || point->size() != 2) {
        result->Error("walk-position", "Expected physical x and y"); return;
      }
      const auto* x = std::get_if<double>(&(*point)[0]);
      const auto* y = std::get_if<double>(&(*point)[1]);
      if (!x || !y || !std::isfinite(*x) || !std::isfinite(*y) ||
          std::abs(*x) > 100000 || std::abs(*y) > 100000) {
        result->Error("walk-position", "Invalid position"); return;
      }
      int left = static_cast<int>(std::round(*x));
      int top = static_cast<int>(std::round(*y));
      RECT current{};
      GetWindowRect(GetHandle(), &current);
      RECT desired{left, top, left + current.right - current.left,
                    top + current.bottom - current.top};
      MONITORINFO monitor{sizeof(MONITORINFO)};
      if (GetMonitorInfoW(MonitorFromRect(&desired, MONITOR_DEFAULTTONEAREST), &monitor)) {
        // Window size can change during WM_DPICHANGED; clamp with its current
        // physical size rather than the dimensions captured before dragging.
        const auto& work = monitor.rcWork;
        left = std::max(static_cast<int>(work.left), std::min(left,
            static_cast<int>(work.right - std::min(current.right - current.left, work.right - work.left))));
        top = std::max(static_cast<int>(work.top), std::min(top,
            static_cast<int>(work.bottom - std::min(current.bottom - current.top, work.bottom - work.top))));
      }
      if (!SetWindowPos(GetHandle(), nullptr, left, top, 0, 0,
                        SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE)) {
        result->Error("walk-position", "Cannot move window"); return;
      }
      result->Success(); return;
    }
    if (call.method_name() == "dragForDestination") {
      // Avoid entering a modal move loop if a very quick drag already ended.
      if (!(GetAsyncKeyState(VK_LBUTTON) & 0x8000)) {
        result->Success(flutter::EncodableValue(false)); return;
      }
      ReleaseCapture();
      SendMessageW(GetHandle(), WM_SYSCOMMAND, SC_MOVE | HTCAPTION, 0);
      result->Success(flutter::EncodableValue(true)); return;
    }
    if (call.method_name() == "inputRegion") {
      const auto* args = call.arguments();
      if (!args || std::holds_alternative<std::monostate>(*args)) {
        SetWindowRgn(GetHandle(), nullptr, TRUE);
        result->Success();
        return;
      }
      const auto* rects = std::get_if<flutter::EncodableList>(args);
      if (!rects || rects->size() > 1024) {
        result->Error("invalid-region", "Expected logical rectangles");
        return;
      }
      const double scale = static_cast<double>(GetDpiForWindow(GetHandle())) / 96.0;
      POINT origin{0, 0};
      ClientToScreen(GetHandle(), &origin);
      RECT window{};
      GetWindowRect(GetHandle(), &window);
      HRGN combined = CreateRectRgn(0, 0, 0, 0);
      for (const auto& value : *rects) {
        const auto* rect = std::get_if<flutter::EncodableList>(&value);
        if (!rect || rect->size() != 4) {
          DeleteObject(combined);
          result->Error("invalid-region", "Invalid rectangle");
          return;
        }
        std::array<double, 4> edge;
        for (int i = 0; i < 4; ++i) {
          const auto* number = std::get_if<double>(&(*rect)[i]);
          if (!number || !std::isfinite(*number) || std::abs(*number) > 100000) {
            DeleteObject(combined);
            result->Error("invalid-region", "Invalid coordinate");
            return;
          }
          edge[i] = *number;
        }
        const POINT offset{origin.x - window.left, origin.y - window.top};
        if (!AddLogicalInputRect(combined, edge, scale, offset)) {
          DeleteObject(combined);
          result->Error("input-region", "Cannot build native window region");
          return;
        }
      }
      // Ownership transfers to Windows only on success.
      if (!SetWindowRgn(GetHandle(), combined, TRUE)) {
        DeleteObject(combined);
        result->Error("input-region", "Cannot update native window region");
        return;
      }
      result->Success();
      return;
    }
    if (call.method_name() != "state") { result->NotImplemented(); return; }
    POINT point{};
    GetCursorPos(&point);
    RECT window_rect{};
    GetWindowRect(GetHandle(), &window_rect);
    const double scale = static_cast<double>(GetDpiForWindow(GetHandle())) / 96.0;
    LASTINPUTINFO input{sizeof(LASTINPUTINFO), 0};
    GetLastInputInfo(&input);
    const DWORD elapsed = GetTickCount() - input.dwTime;
    result->Success(flutter::EncodableValue(flutter::EncodableMap{
      {flutter::EncodableValue("x"), flutter::EncodableValue(static_cast<double>(point.x))},
      {flutter::EncodableValue("y"), flutter::EncodableValue(static_cast<double>(point.y))},
      {flutter::EncodableValue("localX"), flutter::EncodableValue((point.x - window_rect.left) / scale)},
      {flutter::EncodableValue("localY"), flutter::EncodableValue((point.y - window_rect.top) / scale)},
      {flutter::EncodableValue("idle"), flutter::EncodableValue(static_cast<int>(elapsed / 1000))}
    }));
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  // Stop asynchronous resource playback before destroying the application.
  PlaySoundW(nullptr, nullptr, 0);
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

