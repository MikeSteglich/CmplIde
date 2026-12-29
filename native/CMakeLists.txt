# The XlsData library is part of cmpl (Cmpl2, src/XlsData), so that both read and write Excel files the same way.
# It is taken from there at a fixed commit. For changes to the library set the environment variable CMPL_XLSDATA_DIR
# to the folder src/XlsData of a local copy.
cmake_minimum_required(VERSION 3.16)
project(cmpl_studio_native CXX C)

set(COMMIT a26ed953529ae3bed1dff7d072e2e047848e5905)
set(FILES # name and SHA-256
  XlsData/CMakeLists.txt bc0d2ba01b5884b89b45f013b8312c064742fcd2d2ae2cd8b3ca3b61a0a8cceb
  XlsData/xlsdata.h 2ce68a5f83625eb80c93d1a68deca07b8271505241330d33137f8c4753e36be8
  XlsData/xlsdata.cpp 713eeefb8989b453eff1cf6691c9276d582f373b687ecd108b1f8336154619ac
  XlsData/xlsfile.cpp a5d6f82ff75144e8e652af270b9b5dd81cf0723fc3c91fdf8dc3f2d5b75bd877
  CommonData/JsonValue.hh cf4c23d6885b0c9702b2e397db16234a2c9ec6d57f386132c01b2dc7188941ba
  CommonData/JsonValue.cc 220cdad28c56728e3a399e97c6137d4640264acadead05dd74dd2956d79939c0)

set(XLSDATA_SHARED ON CACHE BOOL "" FORCE)
if(DEFINED ENV{CMPL_XLSDATA_DIR})
  set(source "$ENV{CMPL_XLSDATA_DIR}")
else()
  set(folder "${CMAKE_BINARY_DIR}/xlsdata-source")
  set(source "${folder}/XlsData")
  while(FILES)
    list(POP_FRONT FILES name hash)
    set(found "")
    foreach(wait 0 2 5 10 20) # the server does not always answer
      if(EXISTS "${folder}/${name}")
        file(SHA256 "${folder}/${name}" found)
      endif()
      if(found STREQUAL hash)
        break()
      endif()
      execute_process(COMMAND "${CMAKE_COMMAND}" -E sleep ${wait})
      file(DOWNLOAD "https://raw.githubusercontent.com/MikeSteglich/Cmpl2/${COMMIT}/src/${name}"
        "${folder}/${name}" STATUS status TLS_VERIFY ON)
      message(STATUS "${name}: ${status}")
    endforeach()
    file(SHA256 "${folder}/${name}" found)
    if(NOT found STREQUAL hash)
      message(FATAL_ERROR "${name} could not be loaded or is not the expected file: ${status}")
    endif()
  endwhile()
endif()
add_subdirectory("${source}" xlsdata)
