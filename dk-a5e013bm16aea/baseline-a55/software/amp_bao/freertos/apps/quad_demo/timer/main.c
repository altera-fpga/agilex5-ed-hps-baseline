/*
 * SPDX-FileCopyrightText: Copyright (C) 2026 Altera Corporation
 * SPDX-License-Identifier: MIT-0
 */

#include "quad_ipc.h"

#include "FreeRTOS.h"
#include "task.h"

#include "socfpga_interrupt.h"

#include <stdint.h>

#define TASK_STACK 1024U
#define TASK_PRIORITY (tskIDLE_PRIORITY + 2U)

#define HPS_TIMER2_BASE 0x10D00000UL
/* Timer2 counts at ~100 MHz on this platform, so this load count is a 5 s
 * period. The register is 32-bit: keep the value below 0xFFFFFFFF. */
#define HPS_TIMER_LOAD 500000000U
#define HPS_TIMER_LOADCOUNT 0x00UL
#define HPS_TIMER_CONTROL 0x08UL
#define HPS_TIMER_EOI 0x0CUL
#define HPS_TIMER_CONTROL_ENABLE (1U << 0)
#define HPS_TIMER_CONTROL_PERIODIC (1U << 1)
#define HPS_TIMER_CONTROL_MASK (1U << 2)
#define HPS_TIMER2_INTID 147U

static volatile TaskHandle_t g_timer_task;
static volatile uint32_t g_expiry_count;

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

static void timer_isr(void *user_data)
{
    (void)user_data;
    (void)mmio_read32(HPS_TIMER2_BASE + HPS_TIMER_EOI);
    g_expiry_count++;

    BaseType_t higher_priority_woken = pdFALSE;
    TaskHandle_t task = g_timer_task;
    if (task != NULL) {
        vTaskNotifyGiveFromISR(task, &higher_priority_woken);
        portYIELD_FROM_ISR(higher_priority_woken);
    }
}

static void timer_task(void *parameter)
{
    (void)parameter;
    while (!quad_ipc_ready()) {
        vTaskDelay(pdMS_TO_TICKS(10U));
    }

    mmio_write32(HPS_TIMER2_BASE + HPS_TIMER_CONTROL, HPS_TIMER_CONTROL_MASK);
    mmio_write32(HPS_TIMER2_BASE + HPS_TIMER_LOADCOUNT, HPS_TIMER_LOAD);
    (void)mmio_read32(HPS_TIMER2_BASE + HPS_TIMER_EOI);
    if (interrupt_register_isr((socfpga_hpu_interrupt_t)HPS_TIMER2_INTID, timer_isr, NULL) != ERR_OK) {
        halt();
    }
    if (interrupt_spi_enable((socfpga_hpu_interrupt_t)HPS_TIMER2_INTID, SPI_INTERRUPT_TYPE_LEVEL,
                             SPI_INTERRUPT_MODE_TARGET, interrupt_min_interrupt_priority) != ERR_OK) {
        halt();
    }
    mmio_write32(HPS_TIMER2_BASE + HPS_TIMER_CONTROL, HPS_TIMER_CONTROL_ENABLE | HPS_TIMER_CONTROL_PERIODIC);

    while (!quad_ipc_send(QUAD_ROLE_TIMER, QUAD_MSG_BOOT, 0U, 0U, 0U, 0U)) {
        vTaskDelay(pdMS_TO_TICKS(10U));
    }
    quad_ipc_notify(QUAD_ROLE_TIMER);

    for (;;) {
        (void)ulTaskNotifyTake(pdTRUE, portMAX_DELAY);
        if (quad_ipc_send(QUAD_ROLE_TIMER, QUAD_MSG_TIMER, g_expiry_count, HPS_TIMER_LOAD, 0U, 0U)) {
            quad_ipc_notify(QUAD_ROLE_TIMER);
        }
    }
}

int main(void)
{
    interrupt_init_gic();
    TaskHandle_t task = NULL;
    if (xTaskCreate(timer_task, "timer2", TASK_STACK, NULL, TASK_PRIORITY, &task) == pdPASS) {
        g_timer_task = task;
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
