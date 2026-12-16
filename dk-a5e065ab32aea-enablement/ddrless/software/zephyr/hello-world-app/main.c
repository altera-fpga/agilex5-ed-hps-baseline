/*
 * Copyright (c) 2026 Altera Corporation
 *
 * SPDX-License-Identifier: Apache-2.0
 *
 * Zephyr hello world for Agilex5 ddrless OCRAM boot.
 * BL2 and BL31 share HPS OCRAM with this application.
 *
 * Writes "Hello World" to the FPGA RAM and reads it back verifying the contents;
 * then, begins SMP having each core print its own greeting every 5 seconds
 * along with the number of times it has printed.
 *
 * The HPS-to-FPGA bridge is enabled by ATF BL2 before handoff to BL33.
 * The H2F window is mapped at runtime via device_map() rather than as a
 * static MMU region, keeping the OCRAM boot patch focused on boot concerns.
 */

#include <zephyr/kernel.h>
#include <zephyr/kernel/mm.h>
#include <zephyr/sys/atomic.h>
#include <zephyr/sys/barrier.h>
#include <zephyr/sys/device_mmio.h>
#include <zephyr/sys/printk.h>

#define NUM_CORES CONFIG_MP_MAX_NUM_CPUS
#define STACK_SIZE 2048U
#define BOOT_MSG_DELAY_MS K_MSEC(5000)
#define CORE_MSG_INTERVAL_MS K_MSEC(5000)
#define FPGA_RAM_BASE_PHYS 0x40000000UL
#define FPGA_RAM_SIZE 0x00080000UL /* 512 KB H2F window */

/* Zephyr specific defines and declarations */
K_THREAD_STACK_ARRAY_DEFINE(cpu_thread_stacks, NUM_CORES, STACK_SIZE);
K_MUTEX_DEFINE(uart_mutex); /* Required for safe execution of printk during SMP. */
static atomic_t core_print_counts[NUM_CORES];
static struct k_thread cpu_threads[NUM_CORES];

static void fpga_ram_write_readback(void)
{
    static const char FPGA_RAM_MSG[] = "Hello World";
    size_t msg_len = sizeof(FPGA_RAM_MSG) - 1;

    /* Runtime map: Normal WB, non-shareable (K_MEM_CACHE_WB). The OCRAM-boot
     * MMU batch forces NSH on MT_NORMAL, which the H2F bridge requires.
     * Use the virtual addrress returned here to access the H2F window. */
    mm_reg_t fpga_ram_va;
    device_map(&fpga_ram_va, FPGA_RAM_BASE_PHYS, FPGA_RAM_SIZE, K_MEM_CACHE_WB | K_MEM_PERM_RW);

    printk("\n--- Write Message to FPGA RAM (H2F phys 0x%08x) ---\n", (unsigned int)FPGA_RAM_BASE_PHYS);

    for (size_t i = 0; i < msg_len; ++i) {
        ((volatile char *)fpga_ram_va)[i] = FPGA_RAM_MSG[i];
    }

    barrier_dsync_fence_full();

    int mismatch_count = 0;
    for (size_t i = 0; i < msg_len; ++i) {
        char val = ((volatile char *)fpga_ram_va)[i];

        if (val != FPGA_RAM_MSG[i]) {
            mismatch_count++;
        }
        printk("  0x%08x: %c\n", (unsigned int)(FPGA_RAM_BASE_PHYS + i), (val == ' ' ? '_' : val));
    }

    printk("--- FPGA RAM READBACK %s (%d mismatch(es)) ---\n\n", mismatch_count == 0 ? "PASS" : "FAIL", mismatch_count);
}

static void core_smp_entry(void *unused1, void *unused2, void *unused3)
{
    /* Suppress compiler warnings about unused parameters. */
    ARG_UNUSED(unused1);
    ARG_UNUSED(unused2);
    ARG_UNUSED(unused3);

    unsigned int core_id = arch_curr_cpu()->id;
    if (core_id >= NUM_CORES) {
        k_panic();
    }

    while (1) {
        atomic_val_t hello_count = atomic_inc(&core_print_counts[core_id]) + 1;

        k_mutex_lock(&uart_mutex, K_FOREVER);
        printk("Hello from Core %u! (Printed %ld time(s))\n", core_id, hello_count);
        k_mutex_unlock(&uart_mutex);

        k_sleep(CORE_MSG_INTERVAL_MS);
    }
}

int main(void)
{
    k_sleep(BOOT_MSG_DELAY_MS);
    printk("Hello World: Agilex5 Zephyr DDRless OCRAM boot!\n");

    fpga_ram_write_readback();

    printk("SMP Hello starting (each core prints its own line)\n");

    /* SMP Setup and Launch */
    for (size_t core_id = 0; core_id < NUM_CORES; ++core_id) {
        /* Create a thread for each core with a scheduling delay of K_FOREVER to ensure
         * that it is not scheduled until AFTER it is tied to a specific core. */
        k_tid_t thread_id = k_thread_create(&cpu_threads[core_id], cpu_thread_stacks[core_id], STACK_SIZE,
                                            core_smp_entry, NULL, NULL, NULL, K_PRIO_PREEMPT(5), 0, K_FOREVER);

        /* Tying the execution of the created thread to a specific 
         * core for SMP BEFORE starting the thread. */
        k_thread_cpu_mask_clear(thread_id);
        k_thread_cpu_mask_enable(thread_id, core_id);

        k_thread_start(thread_id);
    }

    return 0;
}
