#include "../../windows/runner/input_region.h"
#include <iostream>

int main() {
  for (double scale : {1.0, 1.25, 1.5, 2.0}) {
    HRGN region = CreateRectRgn(0, 0, 0, 0);
    if (!AddLogicalInputRect(region, {50, 30, 230, 250}, scale, {8, 12})) return 1;
    if (!PtInRegion(region, static_cast<int>(100 * scale) + 8,
                    static_cast<int>(100 * scale) + 12)) return 2;
    if (PtInRegion(region, 10, static_cast<int>(100 * scale))) return 3;
    // A notification can add a separate interactive island.
    if (!AddLogicalInputRect(region, {10, 0, 270, 20}, scale, {8, 12})) return 4;
    if (!PtInRegion(region, static_cast<int>(20 * scale) + 8, 14)) return 5;
    HWND window = CreateWindowExW(0, L"STATIC", L"Region regression test",
        WS_POPUP, 0, 0, 560, 640, nullptr, nullptr, GetModuleHandleW(nullptr), nullptr);
    if (!window || !SetWindowRgn(window, region, FALSE)) return 6;
    HRGN applied = CreateRectRgn(0, 0, 0, 0);
    if (GetWindowRgn(window, applied) == ERROR) return 7;
    if (!PtInRegion(applied, static_cast<int>(100 * scale) + 8,
                    static_cast<int>(100 * scale) + 12)) return 8;
    if (PtInRegion(applied, 10, 100)) return 9;
    // Opening a panel or dialog restores the complete window.
    if (!SetWindowRgn(window, nullptr, FALSE)) return 10;
    if (GetWindowRgn(window, applied) != ERROR) return 11;
    DeleteObject(applied);
    DestroyWindow(window);
  }
  std::cout << "Native region tests passed at 100%, 125%, 150% and 200% DPI.\n";
  return 0;
}
