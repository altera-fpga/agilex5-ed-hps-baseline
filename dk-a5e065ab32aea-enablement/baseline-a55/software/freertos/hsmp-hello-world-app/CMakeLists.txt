cmake_minimum_required(VERSION 3.5...3.28)

# FreeRTOS config
set(SOC AGILEX5 CACHE STRING "Target SoC" FORCE)
set(PFG_QSPI "null" CACHE STRING "PFG path")
set(SOF_PATH "null" CACHE STRING "SOF File path")
set(FREERTOS_FATFS n)
set(FREERTOS_USB n)
set(FREERTOS_TCPIP n)
set(FREERTOS_LIBRSU n)
set(FREERTOS_LIBFCS n)
set(CORE A55 CACHE STRING "Boot core" FORCE)
set(MULTICORE_MODE "HSMP" CACHE STRING "FreeRTOS multicore mode (SMP or HSMP)")
set_property(CACHE MULTICORE_MODE PROPERTY STRINGS SMP HSMP)
string(TOUPPER "${MULTICORE_MODE}" MULTICORE_MODE_UPPER)

if(MULTICORE_MODE_UPPER STREQUAL "SMP")
    set(CORE_COUNT 2 CACHE STRING "Number of cores with allocated stacks" FORCE)
    set(SMP On CACHE STRING "Enable cluster-only SMP" FORCE)
    set(HSMP Off CACHE STRING "Disable heterogeneous SMP" FORCE)
elseif(MULTICORE_MODE_UPPER STREQUAL "HSMP")
    set(CORE_COUNT 4 CACHE STRING "Number of cores with allocated stacks" FORCE)
    # SMP is evaluated before HSMP and would enable only the A55 pair.
    set(SMP Off CACHE STRING "Disable cluster-only SMP" FORCE)
    set(HSMP On CACHE STRING "Enable heterogeneous SMP" FORCE)
else()
    message(FATAL_ERROR "MULTICORE_MODE must be SMP or HSMP, got '${MULTICORE_MODE}'")
endif()
message(STATUS "FreeRTOS multicore mode: ${MULTICORE_MODE_UPPER}")

# Get the freertos repo
include(FetchContent)
FetchContent_Declare(
    freertos
    GIT_REPOSITORY https://github.com/altera-fpga/freertos-socfpga
    # Full commit so configure does not fetch the moving branch and every tag.
    GIT_TAG 89f267f1bd04d0e24958a0ca07b303d4447cf9b5
)
FetchContent_MakeAvailable(freertos)
FetchContent_GetProperties(freertos)

# Add executable
project(hsmp_hello_world C CXX ASM)

# Include freertos
set(LINKER_SCRIPT "${freertos_SOURCE_DIR}/lscript.ld")
include(${freertos_SOURCE_DIR}/tools/target_socfpga.cmake)
add_executable(${PROJECT_NAME}.elf)

# Apply optimization flag -O3
target_compile_options(${PROJECT_NAME}.elf PRIVATE -O3)

# Generate binary
generate_bin_file(${PROJECT_NAME}.elf)

# Link to FreeRTOS
target_link_libraries(${PROJECT_NAME}.elf
    PRIVATE freertos_socfpga
)

# Sources
target_sources(${PROJECT_NAME}.elf PRIVATE main.c)

# Set link options
target_link_options(${PROJECT_NAME}.elf PRIVATE -T "${LINKER_SCRIPT}")

set(FPGA_BINARIES_DIR "${CMAKE_BINARY_DIR}/fpga_binaries")

# Derive objcopy from the C compiler's toolchain directory so it works
# without relying on PATH at build time
get_filename_component(_TOOLCHAIN_DIR "${CMAKE_C_COMPILER}" DIRECTORY)
find_program(AARCH64_OBJCOPY
    NAMES aarch64-none-elf-objcopy
    HINTS "${_TOOLCHAIN_DIR}"
    REQUIRED
)

# Copy bl2.bin and bl31.bin from qspi_atf_binaries (ATF output) into fpga_binaries
add_custom_command(
    OUTPUT "${FPGA_BINARIES_DIR}/bl2.bin" "${FPGA_BINARIES_DIR}/bl31.bin"
    COMMAND ${CMAKE_COMMAND} -E make_directory "${FPGA_BINARIES_DIR}"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "${QSPI_ARTIFACTS_DIR}/bl2.bin" "${FPGA_BINARIES_DIR}/bl2.bin"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "${QSPI_ARTIFACTS_DIR}/bl31.bin" "${FPGA_BINARIES_DIR}/bl31.bin"
    DEPENDS atf-bl2-bl31-qspi
    COMMENT "Copying ATF binaries to fpga_binaries"
)

# Convert bl2.bin -> bl2.hex (needed to embed BL2 into the FPGA SOF)
add_custom_command(
    OUTPUT "${FPGA_BINARIES_DIR}/bl2.hex"
    COMMAND ${AARCH64_OBJCOPY}
            -I binary -O ihex --change-addresses 0x0
            "${FPGA_BINARIES_DIR}/bl2.bin"
            "${FPGA_BINARIES_DIR}/bl2.hex"
    DEPENDS "${FPGA_BINARIES_DIR}/bl2.bin"
    COMMENT "Generating bl2.hex"
)

add_custom_target(generate-bl2-hex ALL
    DEPENDS "${FPGA_BINARIES_DIR}/bl2.hex"
)

# hsmp_hello_world.elf depends on ATF targets being built first
add_dependencies(${PROJECT_NAME}.elf atf-bl2-bl31-qspi atf-fiptool)

# Package BL31 + hsmp_hello_world.bin into a Firmware Image Package (fip.bin)
add_custom_command(
    OUTPUT "${FPGA_BINARIES_DIR}/fip.bin"
    COMMAND "${CMAKE_BINARY_DIR}/fiptool" create
            --soc-fw "${FPGA_BINARIES_DIR}/bl31.bin"
            --nt-fw  "${CMAKE_BINARY_DIR}/${PROJECT_NAME}.bin"
            "${FPGA_BINARIES_DIR}/fip.bin"
    DEPENDS "${FPGA_BINARIES_DIR}/bl31.bin" atf-fiptool ${PROJECT_NAME}.elf
    COMMENT "Generating fip.bin"
)

add_custom_target(generate-fip ALL
    DEPENDS "${FPGA_BINARIES_DIR}/fip.bin"
)
