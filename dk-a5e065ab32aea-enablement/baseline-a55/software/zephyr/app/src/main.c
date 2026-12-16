/*
 * Copyright (c) 2026 Altera Corporation
 *
 * SPDX-License-Identifier: Apache-2.0
 *
 * Custom application for the baseline-a55 FPGA design.
 *
 * The CLI is the Zephyr shell (CONFIG_SHELL). Its event loop runs in a
 * dedicated shell thread that starts automatically on the UART backend
 * at boot, so main() does not need to run a loop.
 *
 * Add your own code here, or add source files under app/src/ and list
 * them in app/CMakeLists.txt.
 */

#include <zephyr/kernel.h>
#include <zephyr/shell/shell.h>
#include <zephyr/shell/shell_uart.h>

#include <app/lib/custom_lib.h>

int main(void)
{
    int result;
    const struct shell *sh = shell_backend_uart_get_ptr();

    while (!shell_ready(sh)) {
        k_msleep(10);
    }

    shell_print(sh, "======================================================");
    shell_print(sh, "  Zephyr RTOS on Altera Agilex 5 E-Series (Cortex-A55)");
    shell_print(sh, "  Demonstrating Altera Baseline_a55 System Design Example");
    shell_print(sh, "======================================================");

    result = custom_lib_compute(21);
    shell_print(sh, "custom_lib_compute(21) = %d\n", result);

    return 0;
}
