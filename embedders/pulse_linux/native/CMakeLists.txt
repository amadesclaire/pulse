# Pulse Linux desktop embedder — native GTK3/Cairo C host.
#
# Build flow (mirrors embedders/pulse_embedder_abi/verify_c_abi.sh):
#   1. Build the embedder ABI static library + header with Blood:
#        blood build pulse_embedder_abi --emit staticlib --emit-header /path/pulse_embedder_abi.h \
#            -o /path/libpulse_embedder_abi.a
#   2. Configure with the library and header location:
#        cmake -S embedders/pulse_linux/native -B build \
#            -DPULSE_ABI_LIB=/path/libpulse_embedder_abi.a \
#            -DPULSE_ABI_INCLUDE_DIR=/path
#   3. Build: cmake --build build
#   4. Run headless check:  ./build/pulse_linux_host
#      Run GTK window:       ./build/pulse_linux_host --gtk   (Linux only)
#
# The headless driver links only against the ABI static library and runs on any
# host (including macOS). The GTK window is built only when GTK3 + Cairo are
# found (Linux); on the macOS development host these are absent, so the GTK
# window is reported as untested (see docs/evidence/T-029.md).

cmake_minimum_required(VERSION 3.16)
project(pulse_linux_host C)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)

if(NOT DEFINED PULSE_ABI_LIB)
  message(FATAL_ERROR "PULSE_ABI_LIB must point to libpulse_embedder_abi.a")
endif()
if(NOT DEFINED PULSE_ABI_INCLUDE_DIR)
  message(FATAL_ERROR "PULSE_ABI_INCLUDE_DIR must point to the directory containing pulse_embedder_abi.h")
endif()

add_executable(pulse_linux_host linux_host.c)
target_include_directories(pulse_linux_host PRIVATE "${PULSE_ABI_INCLUDE_DIR}")
target_link_libraries(pulse_linux_host PRIVATE "${PULSE_ABI_LIB}")

# Platform link libraries for the ABI static library.
if(UNIX)
  target_link_libraries(pulse_linux_host PRIVATE m)
endif()
if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
  target_link_libraries(pulse_linux_host PRIVATE pthread dl)
endif()

# Optional GTK3 + Cairo window (Linux).
find_package(PkgConfig QUIET)
if(PkgConfig_FOUND)
  pkg_check_modules(GTK3 QUIET gtk+-3.0)
  pkg_check_modules(CAIRO QUIET cairo)
endif()

if(GTK3_FOUND AND CAIRO_FOUND)
  target_compile_definitions(pulse_linux_host PRIVATE HAVE_GTK3)
  target_include_directories(pulse_linux_host PRIVATE ${GTK3_INCLUDE_DIRS} ${CAIRO_INCLUDE_DIRS})
  target_link_libraries(pulse_linux_host PRIVATE ${GTK3_LIBRARIES} ${CAIRO_LIBRARIES})
  message(STATUS "GTK3 + Cairo found: building the GTK window driver")
else()
  message(STATUS "GTK3 + Cairo not found: building the headless ABI driver only (GTK window untested)")
endif()
