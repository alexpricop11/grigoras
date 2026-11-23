#ifndef RUNNER_ALARM_SCHEDULER_H_
#define RUNNER_ALARM_SCHEDULER_H_

#include <windows.h>
#include <optional>
#include <string>

namespace grigoras {

struct AlarmScheduleResult {
  HRESULT status = S_OK;
  std::string message;
};

// Validate a UTC ISO timestamp and round fractional seconds up. This helper has
// no COM or Task Scheduler side effects and can be used by native unit tests.
bool NormalizeAlarmWakeTime(const std::wstring& input, std::wstring* output);

// Register/update exactly the current user's Grigoras.Alarm.<SID> task. A null
// time deletes only that same task. Uses the existing interactive token, no
// password, elevation, network, or sleep-wake requirement. The C++ smoke test
// may select a fixed .SelfTest suffix; the Flutter channel never exposes it.
AlarmScheduleResult ScheduleAlarmWake(
    const std::optional<std::wstring>& utc_start, bool self_test = false);

}  // namespace grigoras

#endif  // RUNNER_ALARM_SCHEDULER_H_
