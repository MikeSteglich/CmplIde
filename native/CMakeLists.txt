# The XlsData library is part of cmpl (Cmpl2, src/XlsData), so that both read and write Excel files the same way.
# It is taken from there at a fixed commit. For changes to the library set the environment variable CMPL_XLSDATA_DIR
# to the folder src/XlsData of a local copy.
cmake_minimum_required(VERSION 3.16)
project(cmpl_studio_native CXX C)

set(COMMIT 0801203eb4d939a4bf7403d7a19d673ff257b34f)
set(FILES # name and SHA-256
  CMakeLists.txt da068f66a7f239ce0e535024c533e232ca9a31395bb0af5fc0b731d463e29659
  xlsdata.h 4623041f8d0e6203ae03a20301978f80043da486a357ddbf13e5749d970d16e2
  xlsdata.cpp b3c039e856d116519bc0aa2a087c99076e28e0216ae11f31e7aa3ab43abb0bd1
  xlsfile.cpp a5d6f82ff75144e8e652af270b9b5dd81cf0723fc3c91fdf8dc3f2d5b75bd877)

set(XLSDATA_SHARED ON CACHE BOOL "" FORCE)
if(DEFINED ENV{CMPL_XLSDATA_DIR})
  set(source "$ENV{CMPL_XLSDATA_DIR}")
else()
  set(source "${CMAKE_BINARY_DIR}/xlsdata-source")
  while(FILES)
    list(POP_FRONT FILES name hash)
    set(found "")
    foreach(wait 0 2 5 10 20) # the server does not always answer
      if(EXISTS "${source}/${name}")
        file(SHA256 "${source}/${name}" found)
      endif()
      if(found STREQUAL hash)
        break()
      endif()
      execute_process(COMMAND "${CMAKE_COMMAND}" -E sleep ${wait})
      file(DOWNLOAD "https://raw.githubusercontent.com/MikeSteglich/Cmpl2/${COMMIT}/src/XlsData/${name}"
        "${source}/${name}" STATUS status TLS_VERIFY ON)
      message(STATUS "${name}: ${status}")
    endforeach()
    file(SHA256 "${source}/${name}" found)
    if(NOT found STREQUAL hash)
      message(FATAL_ERROR "${name} could not be loaded or is not the expected file: ${status}")
    endif()
  endwhile()
endif()
add_subdirectory("${source}" xlsdata)
