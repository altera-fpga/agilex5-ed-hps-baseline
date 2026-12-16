/* Bao partition config — Agilex5 four FreeRTOS guests (no Linux).
 * ----------------------------------------------------------------------
 * Partition (cpu_affinity LSB = pCPU0):
 *   pCPU0 / A55-0 (0x1): UART0 collector
 *   pCPU1 / A55-1 (0x2): HPS timer2 worker
 *   pCPU2 / A76-0 (0x4): FPGA interval-timer + ILC worker
 *   pCPU3 / A76-1 (0x8): HPS GPIO LED worker
 *
 * Each guest is a separate FreeRTOS image (.incbin via indexed
 * FRTOS_IMG_PATH_* from config.mk). All four use the same guest IPA
 * 0x90000000; Stage-2 is private per VM so Bao backs them with distinct
 * colored PAs. Boot loads bao.bin (see BAO_LOAD_ADDR / boot.cmd).
 *
 * IPC: three SPSC rings in one 64 KiB shmem at IPA 0xC4000000. Workers
 * issue Bao IPC event 0/1/2; the collector receives SGI 2/3/4. Only the
 * collector maps UART0.
 */

#include <config.h>

#ifndef FRTOS_IMG_PATH_0
#error "indexed FreeRTOS image paths are required"
#endif

#define VM_RAM_BASE 0x90000000
#define VM_RAM_SIZE 0x01000000
#define IPC_BASE 0xC4000000
#define IPC_SIZE 0x00010000

/* Disjoint 4-color L3 slices (Agilex5: 16 colors × 128 KiB). */
#define COLLECTOR_COLORS 0x000F /* colors 0–3; hyp shares this slice */
#define TIMER_COLORS 0x00F0 /* colors 4–7 */
#define ILC_COLORS 0x0F00 /* colors 8–11 */
#define GPIO_COLORS 0xF000 /* colors 12–15 */

VM_IMAGE(collector_image, XSTR(FRTOS_IMG_PATH_0))
VM_IMAGE(timer_image, XSTR(FRTOS_IMG_PATH_1))
VM_IMAGE(ilc_image, XSTR(FRTOS_IMG_PATH_2))
VM_IMAGE(gpio_image, XSTR(FRTOS_IMG_PATH_3))

struct config config = {
    CONFIG_HEADER

    .hyp = { .colors = COLLECTOR_COLORS },

    .shmemlist_size = 1,
    .shmemlist = (struct shmem[]) {
        [0] = {
            /* Ring ABI lives in freertos/apps/quad_demo/ipc/. */
            .size = IPC_SIZE,
            .place_phys = false,
        },
    },

    .vmlist_size = 4,
    .vmlist = (struct vm_config[]) {
        {
            /* VM1 — collector on A55-0: sole UART0 owner and ring drain. */
            .image = {
                .base_addr = VM_RAM_BASE,
                .load_addr = VM_IMAGE_OFFSET(collector_image),
                .size = VM_IMAGE_SIZE(collector_image),
            },
            .entry = VM_RAM_BASE,
            .cpu_affinity = 0x1,
            .colors = COLLECTOR_COLORS,
            .platform = {
                .cpu_num = 1,
                .mmu = true,
                .region_num = 1,
                .regions = (struct vm_mem_region[]) {
                    /* place_phys omitted: Bao allocates colored PA. */
                    { .base = VM_RAM_BASE, .size = VM_RAM_SIZE },
                },
                .ipc_num = 1,
                .ipcs = (struct ipc[]) {
                    {
                        .base = IPC_BASE,
                        .size = IPC_SIZE,
                        .shmem_id = 0,
                        /* event 0/1/2 → SGI 2/3/4 (timer / ILC / GPIO). */
                        .interrupt_num = 3,
                        .interrupts = (irqid_t[]) { 2, 3, 4 },
                    },
                },
                .dev_num = 3,
                .devs = (struct vm_dev_region[]) {
                    {
                        /* Per-vCPU EL1 virtual timer: FreeRTOS tick. */
                        .interrupt_num = 1,
                        .interrupts = (irqid_t[]) { 27 },
                    },
                    {
                        /* UART0 — GIC SPI 108 → irqid 140. Exclusive. */
                        .pa = 0x10C02000,
                        .va = 0x10C02000,
                        .size = 0x1000,
                        .interrupt_num = 1,
                        .interrupts = (irqid_t[]) { 140 },
                    },
                    {
                        /* Reset manager: collector releases timer2/GPIO once
                         * before publishing IPC readiness; workers wait. */
                        .pa = 0x10D11000,
                        .va = 0x10D11000,
                        .size = 0x1000,
                    },
                },
                .arch = {
                    .gic = {
                        .gicd_addr = 0x1D000000,
                        .gicr_addr = 0x1D060000,
                        /* Covers UART SPI 108 (irqid 140). */
                        .interrupt_num = 160,
                    },
                },
            },
        },
        {
            /* VM2 — timer worker on A55-1: HPS timer2 expiries + IPC latency. */
            .image = {
                .base_addr = VM_RAM_BASE,
                .load_addr = VM_IMAGE_OFFSET(timer_image),
                .size = VM_IMAGE_SIZE(timer_image),
            },
            .entry = VM_RAM_BASE,
            .cpu_affinity = 0x2,
            .colors = TIMER_COLORS,
            .platform = {
                .cpu_num = 1,
                .mmu = true,
                .region_num = 1,
                .regions = (struct vm_mem_region[]) {
                    { .base = VM_RAM_BASE, .size = VM_RAM_SIZE },
                },
                .ipc_num = 1,
                .ipcs = (struct ipc[]) {
                    {
                        /* Worker only sends HVC doorbells; no inbound IPC IRQ. */
                        .base = IPC_BASE,
                        .size = IPC_SIZE,
                        .shmem_id = 0,
                        .interrupt_num = 0,
                    },
                },
                .dev_num = 2,
                .devs = (struct vm_dev_region[]) {
                    {
                        .interrupt_num = 1,
                        .interrupts = (irqid_t[]) { 27 },
                    },
                    {
                        /* Timer2 at 0x10d00000 — SPI 115 → irqid 147. */
                        .pa = 0x10D00000,
                        .va = 0x10D00000,
                        .size = 0x1000,
                        .interrupt_num = 1,
                        .interrupts = (irqid_t[]) { 147 },
                    },
                },
                .arch = {
                    .gic = {
                        .gicd_addr = 0x1D000000,
                        .gicr_addr = 0x1D060000,
                        /* Covers timer2 SPI 115 (irqid 147). */
                        .interrupt_num = 160,
                    },
                },
            },
        },
        {
            /* VM3 — ILC worker on A76-0: FPGA interval timer + ILC soft-IP. */
            .image = {
                .base_addr = VM_RAM_BASE,
                .load_addr = VM_IMAGE_OFFSET(ilc_image),
                .size = VM_IMAGE_SIZE(ilc_image),
            },
            .entry = VM_RAM_BASE,
            .cpu_affinity = 0x4,
            .colors = ILC_COLORS,
            .platform = {
                .cpu_num = 1,
                .mmu = true,
                .region_num = 1,
                .regions = (struct vm_mem_region[]) {
                    { .base = VM_RAM_BASE, .size = VM_RAM_SIZE },
                },
                .ipc_num = 1,
                .ipcs = (struct ipc[]) {
                    {
                        .base = IPC_BASE,
                        .size = IPC_SIZE,
                        .shmem_id = 0,
                        .interrupt_num = 0,
                    },
                },
                .dev_num = 2,
                .devs = (struct vm_dev_region[]) {
                    {
                        .interrupt_num = 1,
                        .interrupts = (irqid_t[]) { 27 },
                    },
                    {
                        /* LWH2F: interval timer + ILC. F2H IRQ → SPI 18 →
                         * irqid 50. Needs fpga.rbf and `bridge enable`
                         * before go (see boot.cmd). */
                        .pa = 0x20000000,
                        .va = 0x20000000,
                        .size = 0x1000,
                        .interrupt_num = 1,
                        .interrupts = (irqid_t[]) { 50 },
                    },
                },
                .arch = {
                    .gic = {
                        .gicd_addr = 0x1D000000,
                        .gicr_addr = 0x1D060000,
                        .interrupt_num = 64,
                    },
                },
            },
        },
        {
            /* VM4 — GPIO worker on A76-1: blink hps_led0 (liveness). */
            .image = {
                .base_addr = VM_RAM_BASE,
                .load_addr = VM_IMAGE_OFFSET(gpio_image),
                .size = VM_IMAGE_SIZE(gpio_image),
            },
            .entry = VM_RAM_BASE,
            .cpu_affinity = 0x8,
            .colors = GPIO_COLORS,
            .platform = {
                .cpu_num = 1,
                .mmu = true,
                .region_num = 1,
                .regions = (struct vm_mem_region[]) {
                    { .base = VM_RAM_BASE, .size = VM_RAM_SIZE },
                },
                .ipc_num = 1,
                .ipcs = (struct ipc[]) {
                    {
                        .base = IPC_BASE,
                        .size = IPC_SIZE,
                        .shmem_id = 0,
                        .interrupt_num = 0,
                    },
                },
                .dev_num = 2,
                .devs = (struct vm_dev_region[]) {
                    {
                        .interrupt_num = 1,
                        .interrupts = (irqid_t[]) { 27 },
                    },
                    {
                        /* GPIO0/1 page at 0x10c03000 (also timer0/1). No IRQ.
                         * Premium 065A hps_led0 is GPIO0 porta bit 11; reset
                         * deassert is collector-owned. */
                        .pa = 0x10C03000,
                        .va = 0x10C03000,
                        .size = 0x1000,
                    },
                },
                .arch = {
                    .gic = {
                        .gicd_addr = 0x1D000000,
                        .gicr_addr = 0x1D060000,
                        .interrupt_num = 64,
                    },
                },
            },
        },
    },
};
