cmake_minimum_required(VERSION 3.14)
project(starter LANGUAGES CXX)

# The program at the top of the package for Windows. It starts the app in the folder app beside it, where the DLLs of
# Flutter are, see main.cpp. Cmpl2/dist/buildDist.py takes it from the folder starter of the bundle.

# Its own runtime library, because the DLLs of the Visual C++ runtime are in the folder app, too
foreach(flags CMAKE_CXX_FLAGS_DEBUG CMAKE_CXX_FLAGS_PROFILE CMAKE_CXX_FLAGS_RELEASE)
  string(REPLACE "/MD" "/MT" ${flags} "${${flags}}")
endforeach()

add_executable(starter WIN32
  "main.cpp"
  "../runner/Runner.rc"
  "../runner/runner.exe.manifest"
)
set_target_properties(starter PROPERTIES OUTPUT_NAME "Cmpl Studio")
apply_standard_settings(starter)
target_include_directories(starter PRIVATE "../runner")
target_compile_definitions(starter PRIVATE
  "FLUTTER_VERSION=\"${FLUTTER_VERSION}\""
  "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}"
  "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}"
  "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}"
  "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}"
)
