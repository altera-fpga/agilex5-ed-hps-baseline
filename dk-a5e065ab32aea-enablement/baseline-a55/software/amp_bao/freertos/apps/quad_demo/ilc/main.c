/*
 * SPDX-FileCopyrightText: Copyright (C) 2026 Altera Corporation
 * SPDX-License-Identifier: MIT-0
 */

#include "quad_ipc.h"

#include "FreeRTOS.h"
#include "task.h"

#include "socfpga_interrupt.h"

#include <stdbool.h>
#include <stdint.h>

#define TASK_STACK 1024U
#define TASK_PRIORITY (tskIDLE_PRIORITY + 2U)

#define ITIMER_BASE 0x20000000UL
#define ITIMER_STATUS (ITIMER_BASE + 0x00UL)
#define ITIMER_CONTROL (ITIMER_BASE + 0x04UL)
#define ITIMER_CONTROL_RUN ((1U << 0) | (1U << 1) | (1U << 2))
#define ITIMER_CONTROL_STOP (1U << 3)
#define ILC_BASE 0x20000100UL
#define ILC_COUNT (ILC_BASE + 0x00UL)
#define ILC_CONTROL (ILC_BASE + 0x80UL)
#define ILC_FREQUENCY (ILC_BASE + 0x84UL)
#define ILC_STOP (ILC_BASE + 0x88UL)
#define ILC_VALID (ILC_BASE + 0x8CUL)
#define ILC_INTID 50U
#define ILC_FREQ_HZ 100000000UL
#define ILC_NS_PER_TICK (1000000000UL / ILC_FREQ_HZ)
#define ILC_SAMPLES_PER_LINE 10U
/* ILC_CONTROL: enable + arm (same value as the linux_freertos ILC guest). */
#define ILC_CONTROL_ENABLE_ARM 0x205U

#define ILC_VGIC_GICD_BASE 0x1D000000UL
#define ILC_VGIC_GICD_IROUTER ((volatile uint32_t *)(uintptr_t)(ILC_VGIC_GICD_BASE + 0x6000UL))

static volatile TaskHandle_t g_ilc_task;
static volatile uint32_t g_win_count;
static volatile uint32_t g_win_min = UINT32_MAX;
static volatile uint32_t g_win_max;
static volatile uint64_t g_win_sum;

static inline uint32_t mmio_read32(uintptr_t address)
{
    return *(volatile uint32_t *)address;
}

static inline void mmio_write32(uintptr_t address, uint32_t value)
{
    *(volatile uint32_t *)address = value;
}

static void halt(void)
{
    taskDISABLE_INTERRUPTS();
    for (;;) {
    }
}

static void ilc_route_irq_to_vcpu(void)
{
    /* GICD_IROUTER<n> is 64-bit at 0x6000 + 8*n. The GIC driver can skip
     * the write for INTID 50; program affinity 0 after interrupt_spi_enable
     * so that later gic_set_int_route cannot clobber it. */
    volatile uint32_t *route = &ILC_VGIC_GICD_IROUTER[ILC_INTID * 2U];
    route[0] = 0U;
    route[1] = 0U;
    __asm__ volatile("dsb ish; isb" ::: "memory");
}

static void ilc_isr(void *user_data)
{
    (void)user_data;
    mmio_write32(ILC_STOP, 1U);

    bool sample_valid = (mmio_read32(ILC_VALID) & 1U) != 0U;
    if (sample_valid) {
        uint32_t cycles = mmio_read32(ILC_COUNT);
        g_win_count++;
        if (cycles < g_win_min) {
            g_win_min = cycles;
        }
        if (cycles > g_win_max) {
            g_win_max = cycles;
        }
        g_win_sum += cycles;
    }

    mmio_write32(ITIMER_STATUS, 0U);
    mmio_write32(ILC_STOP, 0U);

    if (sample_valid && (g_win_count >= ILC_SAMPLES_PER_LINE)) {
        BaseType_t higher_priority_woken = pdFALSE;
        TaskHandle_t task = g_ilc_task;
        if (task != NULL) {
            vTaskNotifyGiveFromISR(task, &higher_priority_woken);
            portYIELD_FROM_ISR(higher_priority_woken);
        }
    }
}

static void ilc_task(void *parameter)
{
    (void)parameter;
    while (!quad_ipc_ready()) {
        vTaskDelay(pdMS_TO_TICKS(10U));
    }

    mmio_write32(ILC_CONTROL, 0U);
    mmio_write32(ILC_STOP, 0U);
    mmio_write32(ILC_CONTROL, ILC_CONTROL_ENABLE_ARM);
    (void)mmio_read32(ILC_FREQUENCY);
    mmio_write32(ITIMER_CONTROL, ITIMER_CONTROL_STOP);
    mmio_write32(ITIMER_STATUS, 0U);

    if (interrupt_register_isr((socfpga_hpu_interrupt_t)ILC_INTID, ilc_isr, NULL) != ERR_OK) {
        halt();
    }
    /* This ISR calls FreeRTOS FromISR APIs, so it must use a syscall-safe
     * priority rather than GIC priority 0. MODE_ANY matches the proven
     * linux_freertos ILC guest on a 1-vCPU VM. */
    if (interrupt_spi_enable((socfpga_hpu_interrupt_t)ILC_INTID, SPI_INTERRUPT_TYPE_LEVEL, SPI_INTERRUPT_MODE_ANY,
                             interrupt_min_interrupt_priority) != ERR_OK) {
        halt();
    }
    ilc_route_irq_to_vcpu();
    mmio_write32(ITIMER_CONTROL, ITIMER_CONTROL_RUN);

    while (!quad_ipc_send(QUAD_ROLE_ILC, QUAD_MSG_BOOT, 0U, 0U, 0U, 0U)) {
        vTaskDelay(pdMS_TO_TICKS(10U));
    }
    quad_ipc_notify(QUAD_ROLE_ILC);

    for (;;) {
        (void)ulTaskNotifyTake(pdTRUE, portMAX_DELAY);

        uint32_t count;
        uint32_t minimum;
        uint32_t maximum;
        uint64_t sum;
        taskENTER_CRITICAL();
        count = g_win_count;
        minimum = g_win_min;
        maximum = g_win_max;
        sum = g_win_sum;
        if (count >= ILC_SAMPLES_PER_LINE) {
            g_win_count = 0U;
            g_win_min = UINT32_MAX;
            g_win_max = 0U;
            g_win_sum = 0U;
        }
        taskEXIT_CRITICAL();
        if (count < ILC_SAMPLES_PER_LINE) {
            continue;
        }

        uint32_t min_ns = minimum * (uint32_t)ILC_NS_PER_TICK;
        uint32_t max_ns = maximum * (uint32_t)ILC_NS_PER_TICK;
        uint32_t avg_ns = (uint32_t)((sum * (uint64_t)ILC_NS_PER_TICK) / (uint64_t)count);

        if (quad_ipc_send(QUAD_ROLE_ILC, QUAD_MSG_ILC, count, min_ns, max_ns, avg_ns)) {
            quad_ipc_notify(QUAD_ROLE_ILC);
        }
    }
}

int main(void)
{
    interrupt_init_gic();
    TaskHandle_t task = NULL;
    if (xTaskCreate(ilc_task, "ilc", TASK_STACK, NULL, TASK_PRIORITY, &task) == pdPASS) {
        g_ilc_task = task;
        vTaskStartScheduler();
    }
    halt();
}

void vApplicationMallocFailedHook(void)
{
    halt();
}

void vApplicationStackOverflowHook(TaskHandle_t task, char *name)
{
    (void)task;
    (void)name;
    halt();
}

void vApplicationIdleHook(void)
{
}

void vApplicationTickHook(void)
{
}
