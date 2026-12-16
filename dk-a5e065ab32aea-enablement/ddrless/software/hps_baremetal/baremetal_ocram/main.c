#include <stdint.h>
#include <stddef.h>
#include <stdio.h>

#include "fpga_bridge_plat.h"
#include "lib_fault_probe.h"
#include "uart_api.h"
#include "platform_def.h"
#include "socfpga_interrupt.h"

/* Defined in examples/hello/hello_selftest.c */
void cmd_hello_world(const char *args);

/* Fabric on-chip RAM behind the H2F bridge */
#ifndef FPGA_RAM_BASE
#define FPGA_RAM_BASE FPGA_H2F_WINDOW_BASE
#endif

static const char HELLO_MSG[] = "Hello World";

/* CPU busy-loop count per millisecond. Nothing has started the hardware timers
 * yet, so the delay is a CPU spin. Override with -DDELAY_ITERS_PER_MS=<n>. */
#ifndef DELAY_ITERS_PER_MS
#define DELAY_ITERS_PER_MS 1000ULL
#endif

/* Busy-wait for (approximately) the requested number of milliseconds. */
static void delay_ms(uint32_t ms)
{
    uint64_t spin = (uint64_t)ms * DELAY_ITERS_PER_MS;

    /* nop keeps the loop from being optimized away without a volatile counter. */
    while (spin != 0U) {
        __asm__ volatile("nop");
        spin--;
    }
}

/* Write a message into the FPGA on-chip RAM and read it back */
static void fpga_ram_demo(void)
{
    volatile char *ram = (volatile char *)(uintptr_t)FPGA_RAM_BASE;
    size_t len = sizeof(HELLO_MSG) - 1U;
    size_t i;

    printf("\n--- Write Message to FPGA RAM (H2F phys 0x%08lx) ---\n", (unsigned long)FPGA_RAM_BASE);

    for (i = 0U; i < len; i++) {
        ram[i] = HELLO_MSG[i];
    }

    __asm__ volatile("dsb sy" ::: "memory");

    for (i = 0U; i < len; i++) {
        char c = ram[i];

        printf("  0x%08lx: %c\n", (unsigned long)(FPGA_RAM_BASE + i), (c == ' ') ? '_' : c);
    }

    printf("--- Finished FPGA RAM Readback ---\n\n");
}

void main(void)
{
    /* OCRAM/FSBL boot: lock the PLLs to 100 MHz, then set the console baud
     * from the live L4_SP clock (no hardcoded rate). */
    platform_pll_init();
    uart_init(0, 115200, platform_get_l4sp_clk());

    platform_print_info();

    /* Open the H2F bridge */
    (void)platform_fpga_bridge_init(FPGA_BRIDGE_SOC2FPGA);

    fpga_ram_demo();

    while (1) {
        cmd_hello_world(NULL);
        delay_ms(1000);
    }
}
