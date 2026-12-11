cmake_minimum_required(VERSION 3.22)
project(aura_fingerprint LANGUAGES C CXX)

include(FetchContent)
set(CMAKE_TLS_VERIFY ON)
FetchContent_Declare(
  cp
  URL https://github.com/acoustid/chromaprint/releases/download/v1.6.2/chromaprint-1.6.2.tar.gz
  URL_HASH SHA256=d54ada62c16b2db396d3251ec54fc7a58909c163131a1cfcf7fa6407dbc14360
  TIMEOUT 90
)
FetchContent_GetProperties(cp)
if(NOT cp_POPULATED)
  FetchContent_Populate(cp)
endif()

set(BUILD_SHARED_LIBS ON CACHE BOOL "")
set(BUILD_TESTS OFF CACHE BOOL "")
set(BUILD_TOOLS OFF CACHE BOOL "")
set(FFT_LIB kissfft CACHE STRING "")
set(KISSFFT_SOURCE_DIR "${cp_SOURCE_DIR}/src/3rdparty/kissfft")
set(CMAKE_DISABLE_FIND_PACKAGE_FFmpeg ON)
add_subdirectory(
  "${cp_SOURCE_DIR}"
  "${cp_BINARY_DIR}"
)

# Android APKs package unversioned .so files.
set_property(TARGET chromaprint PROPERTY VERSION)
set_property(TARGET chromaprint PROPERTY SOVERSION)
add_library(aura_fingerprint SHARED fingerprint_jni.cpp)
target_include_directories(aura_fingerprint PRIVATE "${cp_SOURCE_DIR}/src")
target_link_libraries(aura_fingerprint PRIVATE chromaprint)
