#ifndef GRIGORAS_INPUT_REGION_H_
#define GRIGORAS_INPUT_REGION_H_
#include <windows.h>
#include <array>
#include <cmath>

// Flutter reports logical client coordinates; SetWindowRgn expects physical
// coordinates relative to the complete native window, including any frame.
inline bool AddLogicalInputRect(HRGN combined,
                                const std::array<double, 4>& logical,
                                double scale, POINT offset) {
  HRGN part = CreateRectRgn(
      static_cast<int>(std::floor(logical[0] * scale)) + offset.x,
      static_cast<int>(std::floor(logical[1] * scale)) + offset.y,
      static_cast<int>(std::ceil(logical[2] * scale)) + offset.x,
      static_cast<int>(std::ceil(logical[3] * scale)) + offset.y);
  if (!part) return false;
  const int status = CombineRgn(combined, combined, part, RGN_OR);
  DeleteObject(part);
  return status != ERROR;
}
#endif
