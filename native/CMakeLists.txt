# The XlsData library is part of cmpl (Cmpl2, src/XlsData), so that both read and write Excel files the same way.
# It is taken from there at a fixed commit. For changes to the library set the environment variable CMPL_XLSDATA_DIR
# to the folder src/XlsData of a local copy.
cmake_minimum_required(VERSION 3.16)
project(cmpl_studio_native CXX C)

set(COMMIT 38818e9573627eb5a008b72b7cf0e4c51689940c)
set(FILES # name and SHA-256
  CMakeLists.txt b1580b6aaa28221e1187b7c226286d1aa6d267ae71e18c776913838d277f4b83
  xlsdata.h 4623041f8d0e6203ae03a20301978f80043da486a357ddbf13e5749d970d16e2
  xlsdata.cpp becc2866777e1c3f72220a84bb08f3b98d926abbfbe07fec4e58ba2a57f00d90
  xlsfile.cpp a5d6f82ff75144e8e652af270b9b5dd81cf0723fc3c91fdf8dc3f2d5b75bd877)

set(XLSDATA_SHARED ON CACHE BOOL "" FORCE)
if(DEFINED ENV{CMPL_XLSDATA_DIR})
  set(source "$ENV{CMPL_XLSDATA_DIR}")
else()
  set(source "${CMAKE_BINARY_DIR}/xlsdata-source")
  while(FILES)
    list(POP_FRONT FILES name hash)
    file(DOWNLOAD "https://raw.githubusercontent.com/MikeSteglich/Cmpl2/${COMMIT}/src/XlsData/${name}" "${source}/${name}"
      EXPECTED_HASH SHA256=${hash} TLS_VERIFY ON)
  endwhile()
endif()
add_subdirectory("${source}" xlsdata)
