# T-030 Win32/DIBSection host for Pulse.
# Live Windows compilation and GUI execution are untested on the macOS
# founding host; see docs/evidence/T-030.md.
#
# Expected layout after building the Blood ABI:
#   blood build pulse_embedder_abi --emit staticlib --emit-header pulse_embedder_abi.h
#
# Configure (Windows):
#   cmake -S embedders/pulse_windows/native -B build/pulse_windows \
#     -DPULSE_ABI_LIB=/path/to/libpulse_embedder_abi.a \
#     -DPULSE_ABI_INCLUDE=/path/to/header/dir

cmake_minimum_required(VERSION 3.16)
project(pulse_windows_host C)

if(NOT WIN32)
  message(WARNING "pulse_windows_host is a Win32 GUI runner; this generator is not Windows. Skipping the executable.")
  return()
endif()

if(NOT PULSE_ABI_LIB)
  message(FATAL_ERROR "Set PULSE_ABI_LIB to the pulse_embedder_abi static library")
endif()
if(NOT PULSE_ABI_INCLUDE)
  message(FATAL_ERROR "Set PULSE_ABI_INCLUDE to the directory containing pulse_embedder_abi.h")
endif()

add_executable(pulse_win32_host WIN32 win32_host.c)
target_include_directories(pulse_win32_host PRIVATE "${PULSE_ABI_INCLUDE}")
target_link_libraries(pulse_win32_host PRIVATE "${PULSE_ABI_LIB}" user32 gdi32)
target_compile_definitions(pulse_win32_host PRIVATE UNICODE _UNICODE)
