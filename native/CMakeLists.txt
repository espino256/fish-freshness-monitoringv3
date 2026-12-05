cmake_minimum_required(VERSION 3.22)
project(aquasense_image LANGUAGES C)
include(FetchContent)
set(CMAKE_POLICY_VERSION_MINIMUM 3.5)
# TensorFlow v2.21.0 third_party/jpeg/workspace.bzl pins this exact archive.
# Source is vendored and hash checked so APK builds need no new network fetch.
set(ENABLE_SHARED OFF CACHE BOOL "" FORCE)
set(ENABLE_STATIC ON CACHE BOOL "" FORCE)
set(WITH_TURBOJPEG OFF CACHE BOOL "" FORCE)
set(WITH_SIMD OFF CACHE BOOL "" FORCE)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
# A short dependency name keeps Ninja's generated stamp paths below Windows'
# 260-character limit in downloaded workspaces. Source/hash/options stay pinned.
FetchContent_Declare(aqj
  URL "${CMAKE_CURRENT_SOURCE_DIR}/third_party/libjpeg-turbo-2.1.4.tar.gz"
  URL_HASH SHA256=a78b05c0d8427a90eb5b4eb08af25309770c8379592bb0b8a863373128e6143f)
FetchContent_MakeAvailable(aqj)
set_property(DIRECTORY "${aqj_SOURCE_DIR}" PROPERTY EXCLUDE_FROM_ALL TRUE)
add_library(aquasense_image SHARED gills_jpeg.c)
target_include_directories(aquasense_image PRIVATE
  "${aqj_SOURCE_DIR}" "${aqj_BINARY_DIR}")
target_link_libraries(aquasense_image PRIVATE jpeg-static)
if(NOT WIN32)
  target_link_libraries(aquasense_image PRIVATE m)
endif()
if(MSVC)
  target_compile_options(aquasense_image PRIVATE /fp:strict)
else()
  target_compile_options(aquasense_image PRIVATE -ffp-contract=off)
endif()
set_target_properties(aquasense_image PROPERTIES C_VISIBILITY_PRESET hidden)
