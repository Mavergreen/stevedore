cmake_minimum_required(VERSION 3.16)
project(stevedore LANGUAGES C)

set(CMAKE_C_STANDARD 99)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS OFF)

find_package(MavericksShipyard REQUIRED)
if(APPLE)
  set(MAVERICKS_REQUIRE_APPLECLANG OFF)
  include(Mavericks)
endif()

file(STRINGS "${CMAKE_SOURCE_DIR}/components/zlib/version" STEVEDORE_ZLIB_VERSION LIMIT_COUNT 1)
file(STRINGS "${CMAKE_SOURCE_DIR}/components/zlib/sha256" STEVEDORE_ZLIB_SHA256 LIMIT_COUNT 1)
set(ZLIB_SRC "${CMAKE_BINARY_DIR}/zlib-src")
set(_zlib_stamp "${STEVEDORE_ZLIB_VERSION} ${STEVEDORE_ZLIB_SHA256}")
set(_zlib_have "")
if(EXISTS "${ZLIB_SRC}/.stevedore-pin")
  file(STRINGS "${ZLIB_SRC}/.stevedore-pin" _zlib_have LIMIT_COUNT 1)
endif()
if(NOT _zlib_have STREQUAL _zlib_stamp)
  execute_process(
    COMMAND ${CMAKE_COMMAND} -E env "SHIPYARD_SCRIPTS=${MavericksShipyard_DIR}/scripts"
            sh "${CMAKE_SOURCE_DIR}/build/fetch-zlib.sh" "${ZLIB_SRC}"
    RESULT_VARIABLE _zlib_rc OUTPUT_QUIET)
  if(NOT _zlib_rc EQUAL 0)
    message(FATAL_ERROR "build/fetch-zlib.sh could not provide zlib ${STEVEDORE_ZLIB_VERSION} (exit ${_zlib_rc})")
  endif()
  file(WRITE "${ZLIB_SRC}/.stevedore-pin" "${_zlib_stamp}\n")
endif()
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
  "${CMAKE_SOURCE_DIR}/components/zlib/version" "${CMAKE_SOURCE_DIR}/components/zlib/sha256")

add_library(stevedore_zlib STATIC
  ${ZLIB_SRC}/adler32.c ${ZLIB_SRC}/compress.c ${ZLIB_SRC}/crc32.c ${ZLIB_SRC}/deflate.c
  ${ZLIB_SRC}/infback.c ${ZLIB_SRC}/inffast.c ${ZLIB_SRC}/inflate.c ${ZLIB_SRC}/inftrees.c
  ${ZLIB_SRC}/trees.c ${ZLIB_SRC}/uncompr.c ${ZLIB_SRC}/zutil.c)
target_include_directories(stevedore_zlib SYSTEM PUBLIC "${ZLIB_SRC}")
set_target_properties(stevedore_zlib PROPERTIES C_EXTENSIONS ON)

configure_file(src/zlib_pin.h.in "${CMAKE_BINARY_DIR}/generated/zlib_pin.h" @ONLY)

file(STRINGS "${CMAKE_SOURCE_DIR}/components/bzip2/version" STEVEDORE_BZIP2_VERSION LIMIT_COUNT 1)
file(STRINGS "${CMAKE_SOURCE_DIR}/components/bzip2/sha256" STEVEDORE_BZIP2_SHA256 LIMIT_COUNT 1)
set(BZIP2_SRC "${CMAKE_BINARY_DIR}/bzip2-src")
set(_bzip2_stamp "${STEVEDORE_BZIP2_VERSION} ${STEVEDORE_BZIP2_SHA256}")
set(_bzip2_have "")
if(EXISTS "${BZIP2_SRC}/.stevedore-pin")
  file(STRINGS "${BZIP2_SRC}/.stevedore-pin" _bzip2_have LIMIT_COUNT 1)
endif()
if(NOT _bzip2_have STREQUAL _bzip2_stamp)
  execute_process(
    COMMAND ${CMAKE_COMMAND} -E env "SHIPYARD_SCRIPTS=${MavericksShipyard_DIR}/scripts"
            sh "${CMAKE_SOURCE_DIR}/build/fetch-bzip2.sh" "${BZIP2_SRC}"
    RESULT_VARIABLE _bzip2_rc OUTPUT_QUIET)
  if(NOT _bzip2_rc EQUAL 0)
    message(FATAL_ERROR "build/fetch-bzip2.sh could not provide bzip2 ${STEVEDORE_BZIP2_VERSION} (exit ${_bzip2_rc})")
  endif()
  file(WRITE "${BZIP2_SRC}/.stevedore-pin" "${_bzip2_stamp}\n")
endif()
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
  "${CMAKE_SOURCE_DIR}/components/bzip2/version" "${CMAKE_SOURCE_DIR}/components/bzip2/sha256")

add_library(stevedore_bzip2 STATIC
  ${BZIP2_SRC}/blocksort.c ${BZIP2_SRC}/huffman.c ${BZIP2_SRC}/crctable.c ${BZIP2_SRC}/randtable.c
  ${BZIP2_SRC}/compress.c ${BZIP2_SRC}/decompress.c ${BZIP2_SRC}/bzlib.c)
target_include_directories(stevedore_bzip2 SYSTEM PUBLIC "${BZIP2_SRC}")
target_compile_definitions(stevedore_bzip2 PUBLIC BZ_NO_STDIO)
set_target_properties(stevedore_bzip2 PROPERTIES C_EXTENSIONS ON)

configure_file(src/bzip2_pin.h.in "${CMAKE_BINARY_DIR}/generated/bzip2_pin.h" @ONLY)

set(STEVEDORE_VERSION_FILE "${CMAKE_SOURCE_DIR}/UPSTREAM_VERSION")
if(EXISTS "${CMAKE_SOURCE_DIR}/VERSION")
  set(STEVEDORE_VERSION_FILE "${CMAKE_SOURCE_DIR}/VERSION")
endif()
file(STRINGS "${STEVEDORE_VERSION_FILE}" STEVEDORE_VERSION LIMIT_COUNT 1)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${STEVEDORE_VERSION_FILE}")

set(STEVEDORE_SOURCES src/main.c src/buf.c src/cli.c src/gz.c src/tree.c src/cpio.c src/bom.c src/plist.c
  src/sha1.c src/xar.c src/component.c src/xml.c src/product.c src/bz.c)

add_executable(stevedore ${STEVEDORE_SOURCES})
target_include_directories(stevedore PRIVATE src "${CMAKE_BINARY_DIR}/generated")
target_compile_definitions(stevedore PRIVATE STEVEDORE_VERSION="${STEVEDORE_VERSION}")
target_link_libraries(stevedore PRIVATE stevedore_zlib stevedore_bzip2)

add_executable(stevedore-golden ${STEVEDORE_SOURCES})
target_include_directories(stevedore-golden PRIVATE src "${CMAKE_BINARY_DIR}/generated")
target_compile_definitions(stevedore-golden PRIVATE STEVEDORE_VERSION="0-golden")
target_link_libraries(stevedore-golden PRIVATE stevedore_zlib stevedore_bzip2)

add_executable(stevedore-pin-mismatch ${STEVEDORE_SOURCES})
target_include_directories(stevedore-pin-mismatch PRIVATE src "${CMAKE_BINARY_DIR}/generated")
target_compile_definitions(stevedore-pin-mismatch PRIVATE FP_ZLIB_PINNED="0.0.0-not-the-pin" STEVEDORE_VERSION="0-pin-mismatch")
target_link_libraries(stevedore-pin-mismatch PRIVATE stevedore_zlib stevedore_bzip2)

add_executable(stevedore-bzip2-pin-mismatch ${STEVEDORE_SOURCES})
target_include_directories(stevedore-bzip2-pin-mismatch PRIVATE src "${CMAKE_BINARY_DIR}/generated")
target_compile_definitions(stevedore-bzip2-pin-mismatch PRIVATE FP_BZIP2_PINNED="0.0.0-not-the-pin" STEVEDORE_VERSION="0-bzip2-pin-mismatch")
target_link_libraries(stevedore-bzip2-pin-mismatch PRIVATE stevedore_zlib stevedore_bzip2)

add_executable(stevedore-component-limits tests/component-limits.c src/buf.c src/cli.c src/gz.c src/tree.c src/cpio.c
  src/bom.c src/plist.c src/sha1.c src/xar.c src/bz.c)
target_include_directories(stevedore-component-limits PRIVATE src "${CMAKE_BINARY_DIR}/generated")
target_compile_definitions(stevedore-component-limits PRIVATE STEVEDORE_VERSION="0-limits")
target_link_libraries(stevedore-component-limits PRIVATE stevedore_zlib stevedore_bzip2)

add_executable(stevedore-cpio-limits tests/cpio-limits.c src/buf.c src/tree.c src/cpio.c)
target_include_directories(stevedore-cpio-limits PRIVATE src)

if(APPLE)
  mavericks_assert_binary_compatible(stevedore)
endif()
