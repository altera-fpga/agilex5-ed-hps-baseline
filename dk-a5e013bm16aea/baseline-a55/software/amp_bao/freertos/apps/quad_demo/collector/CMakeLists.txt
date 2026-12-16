cmake_minimum_required(VERSION 3.5...3.28)

if(NOT DEFINED FREERTOS_SOCFPGA_DIR OR NOT DEFINED QUAD_SHMEM_BASE)
    message(FATAL_ERROR "quad_demo/collector needs FREERTOS_SOCFPGA_DIR and QUAD_SHMEM_BASE")
endif()

if(NOT BAO_GUEST)
    include(${FREERTOS_SOCFPGA_DIR}/FreeRTOS/Demo/SOCFPGA/apps/download_dep.cmake)
endif()

include(FetchContent)
set(FREERTOS_FATFS n)
set(FREERTOS_USB n)
set(FREERTOS_TCPIP n)
set(FREERTOS_LIBRSU n)
set(FREERTOS_LIBFCS n)
FetchContent_Declare(freertos SOURCE_DIR ${FREERTOS_SOCFPGA_DIR})
FetchContent_MakeAvailable(freertos)

project(freertos_collector C CXX ASM)
set(LINKER_SCRIPT "${freertos_SOURCE_DIR}/lscript.ld")
set(QUAD_IPC_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../ipc")
include(${freertos_SOURCE_DIR}/tools/target_socfpga.cmake)

add_executable(${PROJECT_NAME}.elf)
generate_bin_file(${PROJECT_NAME}.elf)
target_sources(${PROJECT_NAME}.elf PRIVATE main.c ${QUAD_IPC_DIR}/quad_ipc.c)
target_include_directories(${PROJECT_NAME}.elf PRIVATE ${QUAD_IPC_DIR})
target_compile_definitions(${PROJECT_NAME}.elf PRIVATE QUAD_SHMEM_BASE=${QUAD_SHMEM_BASE})
target_link_libraries(${PROJECT_NAME}.elf PRIVATE freertos_socfpga)
target_link_options(${PROJECT_NAME}.elf PRIVATE -T ${LINKER_SCRIPT})

if(BAO_GUEST)
    target_link_options(${PROJECT_NAME}.elf PRIVATE
        "LINKER:--defsym=HV_GUEST_LOAD_ADDR=${HV_GUEST_LOAD_ADDR}"
        "LINKER:--defsym=HV_GUEST_MEM_SIZE=${HV_GUEST_MEM_SIZE}"
    )
endif()
