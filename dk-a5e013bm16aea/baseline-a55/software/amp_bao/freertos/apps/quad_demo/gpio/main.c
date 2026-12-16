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

#define GPIO0_BASE 0x10C03200UL
#define GPIO_DATA 0x00UL
#define GPIO_DIRECTION 0x04UL
#define GPIO_LED0 (1U << 0)
#define GPIO_LED1 (1U << 11)
#define GPIO_TOGGLE_PERIOD_MS 5000U

static inline uint32_t mmio_read32(uintptr_t address)
{
    return *(volatile uint32_t *)address;
}

static inline void mmio_write32(uintptr_t address, uint32_t value)
{
    *(volatile uint32_t *)address = value;
}

static void gpio_task(void *parameter)
{
    (void)parameter;
    uint32_t state = 0U;
    uint32_t toggles = 0U;

    while (!quad_ipc_ready()) {
        vTaskDelay(pdMS_TO_TICKS(10U));
    }

    uint32_t direction = mmio_read32(GPIO0_BASE + GPIO_DIRECTION);
    mmio_write32(GPIO0_BASE + GPIO_DIRECTION, direction | GPIO_LED0 | GPIO_LED1);
    uint32_t data = mmio_read32(GPIO0_BASE + GPIO_DATA);
    mmio_write32(GPIO0_BASE + GPIO_DATA, data & ~(GPIO_LED0 | GPIO_LED1));

    while (!quad_ipc_send(QUAD_ROLE_GPIO, QUAD_MSG_BOOT, 0U, 0U, 0U, 0U)) {
        vTaskDelay(pdMS_TO_TICKS(10U));
    }
    quad_ipc_notify(QUAD_ROLE_GPIO);

    for (;;) {
        vTaskDelay(pdMS_TO_TICKS(GPIO_TOGGLE_PERIOD_MS));
        state ^= 1U;
        toggles++;

        uint32_t data = mmio_read32(GPIO0_BASE + GPIO_DATA);
        data &= ~(GPIO_LED0 | GPIO_LED1);
        if (state != 0U) {
            data |= GPIO_LED0 | GPIO_LED1;
        }
        mmio_write32(GPIO0_BASE + GPIO_DATA, data);

        if (quad_ipc_send(QUAD_ROLE_GPIO, QUAD_MSG_GPIO, toggles, state, 0U, 0U)) {
            quad_ipc_notify(QUAD_ROLE_GPIO);
        }
    }
}

int main(void)
{
    interrupt_init_gic();
    if (xTaskCreate(gpio_task, "gpio", TASK_STACK, NULL, TASK_PRIORITY, NULL) == pdPASS) {
        vTaskStartScheduler();
    }
    for (;;) {
    }
}

void vApplicationMallocFailedHook(void)
{
    taskDISABLE_INTERRUPTS();
    for (;;) {
    }
}

void vApplicationStackOverflowHook(TaskHandle_t task, char *name)
{
    (void)task;
    (void)name;
    taskDISABLE_INTERRUPTS();
    for (;;) {
    }
}

void vApplicationIdleHook(void)
{
}

void vApplicationTickHook(void)
{
}
