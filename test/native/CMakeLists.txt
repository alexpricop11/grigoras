cmake_minimum_required(VERSION 3.14)
project(grigoras_native_tests LANGUAGES CXX)
add_executable(input_region_test input_region_test.cpp)
target_compile_features(input_region_test PRIVATE cxx_std_17)
target_compile_definitions(input_region_test PRIVATE NOMINMAX UNICODE _UNICODE)
target_link_libraries(input_region_test PRIVATE user32 gdi32)

# Registers only a future Grigoras.Alarm.<SID>.SelfTest task and removes it.
# Never runs the registered action or touches the production task.
add_executable(alarm_scheduler_test alarm_scheduler_test.cpp ../../windows/runner/alarm_scheduler.cpp)
target_compile_features(alarm_scheduler_test PRIVATE cxx_std_17)
target_compile_definitions(alarm_scheduler_test PRIVATE NOMINMAX UNICODE _UNICODE)
target_compile_options(alarm_scheduler_test PRIVATE /W4 /WX /EHsc)
target_link_libraries(alarm_scheduler_test PRIVATE taskschd ole32 oleaut32 advapi32)
