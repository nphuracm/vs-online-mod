cmake_minimum_required(VERSION 3.16)
project(csm_vfs_image LANGUAGES C)

if(NOT WIN32 OR NOT CMAKE_SIZEOF_VOID_P EQUAL 8)
    message(FATAL_ERROR "CSM VFS Image requires a 64-bit Windows toolchain")
endif()

add_library(csm_vfs_image SHARED src/vfs_image.c)
set_target_properties(csm_vfs_image PROPERTIES PREFIX "" C_STANDARD 99 C_STANDARD_REQUIRED YES)
target_link_libraries(csm_vfs_image PRIVATE ole32 windowscodecs uuid)
if(CMAKE_C_COMPILER_ID MATCHES "GNU|Clang" AND NOT MSVC)
    target_compile_options(csm_vfs_image PRIVATE -Wall -Wextra)
endif()

# The install prefix is the mod root (or a staging directory).
install(TARGETS csm_vfs_image RUNTIME DESTINATION raw)
