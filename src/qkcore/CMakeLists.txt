cmake_minimum_required(VERSION 3.20)

option(QKCORE_ENABLE_CUDA  "Build CUDA batch backend for qkcore" OFF)
option(QKCORE_ENABLE_METAL "Build Apple Silicon Metal backend for qkcore" OFF)

set(_qk_langs C)
if(QKCORE_ENABLE_CUDA)
    list(APPEND _qk_langs CUDA)
endif()
if(QKCORE_ENABLE_METAL)
    list(APPEND _qk_langs OBJCXX)
endif()

project(qkcore LANGUAGES ${_qk_langs})

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

add_library(qkcore_cpu STATIC src/qkcore.c)
target_include_directories(qkcore_cpu PUBLIC include)
if(MSVC)
    target_compile_options(qkcore_cpu PRIVATE /W4 /WX)
else()
    target_compile_options(qkcore_cpu PRIVATE -Wall -Wextra -Wpedantic -Werror)
endif()

add_library(qkcore_cpu_shared SHARED src/qkcore.c)
target_include_directories(qkcore_cpu_shared PUBLIC include)

add_library(qkcore ALIAS qkcore_cpu)

if(QKCORE_ENABLE_CUDA)
    if(NOT DEFINED CMAKE_CUDA_ARCHITECTURES)
        set(CMAKE_CUDA_ARCHITECTURES native)
    endif()

    add_library(qkcore_cuda STATIC
        src/cuda/qk_batch.cu
        src/cuda/qk_runner.cu
    )
    target_include_directories(qkcore_cuda PUBLIC include src/cuda)
    target_link_libraries(qkcore_cuda PUBLIC qkcore_cpu)
    set_target_properties(qkcore_cuda PROPERTIES
        CUDA_STANDARD 17
        CUDA_STANDARD_REQUIRED ON
        CUDA_SEPARABLE_COMPILATION ON
    )
endif()

if(QKCORE_ENABLE_METAL)
    if(NOT APPLE)
        message(FATAL_ERROR "QKCORE_ENABLE_METAL is supported only on Apple platforms")
    endif()

    add_library(qkcore_metal STATIC
        src/metal/qk_metal.mm
    )
    target_include_directories(qkcore_metal PUBLIC include)
    target_link_libraries(qkcore_metal PUBLIC
        qkcore_cpu
        "-framework Metal"
        "-framework Foundation"
    )
    set_target_properties(qkcore_metal PROPERTIES
        OBJCXX_STANDARD 17
        OBJCXX_STANDARD_REQUIRED ON
    )

    find_program(XCRUN_EXE xcrun REQUIRED)
    set(QK_METAL_SRC "${CMAKE_CURRENT_SOURCE_DIR}/src/metal/qk_kernels.metal")
    set(QK_METAL_AIR "${CMAKE_CURRENT_BINARY_DIR}/qk_kernels.air")
    set(QK_METAL_LIB "${CMAKE_CURRENT_BINARY_DIR}/qkcore.metallib")

    add_custom_command(
        OUTPUT "${QK_METAL_AIR}"
        COMMAND "${XCRUN_EXE}" -sdk macosx metal -c "${QK_METAL_SRC}" -o "${QK_METAL_AIR}"
        DEPENDS "${QK_METAL_SRC}"
        COMMENT "Compiling Metal shader to AIR"
    )
    add_custom_command(
        OUTPUT "${QK_METAL_LIB}"
        COMMAND "${XCRUN_EXE}" -sdk macosx metallib "${QK_METAL_AIR}" -o "${QK_METAL_LIB}"
        DEPENDS "${QK_METAL_AIR}"
        COMMENT "Linking Metal library qkcore.metallib"
    )
    add_custom_target(qkcore_metallib ALL DEPENDS "${QK_METAL_LIB}")
    add_dependencies(qkcore_metal qkcore_metallib)
endif()
