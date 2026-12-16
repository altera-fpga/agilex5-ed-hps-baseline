/*
 * SPDX-FileCopyrightText: Copyright (C) 2026 Altera Corporation
 * SPDX-License-Identifier: MIT-0
 */

#include "quad_ipc.h"

#include "FreeRTOS.h"
#include "task.h"

#include "socfpga_console.h"
#include "socfpga_interrupt.h"

#include <stdint.h>
#include <stdio.h>

#define TASK_STACK 1024U
#define TASK_PRIORITY (tskIDLE_PRIORITY + 2U)

#define RSTMGR_BASE 0x10D11000UL
#define RSTMGR_PER1MODRST 0x28UL
#define RSTMGR_L4SYSTIMER0 (1U << 4)
#define RSTMGR_GPIO0 (1U << 24)
#define RSTMGR_GPIO1 (1U << 25)

static volatile TaskHandle_t g_collector_task;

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

static void ipc_isr(void *user_data)
{
    (void)user_data;
    BaseType_t higher_priority_woken = pdFALSE;
    TaskHandle_t task = g_collector_task;
    if (task != NULL) {
        vTaskNotifyGiveFromISR(task, &higher_priority_woken);
        portYIELD_FROM_ISR(higher_priority_woken);
    }
}

static const char *role_name(uint32_t role)
{
    switch (role) {
    case QUAD_ROLE_TIMER:
        return "VM2 A55-1 timer2";
    case QUAD_ROLE_ILC:
        return "VM3 A76-0 ILC";
    case QUAD_ROLE_GPIO:
        return "VM4 A76-1 GPIO";
    default:
        return "unknown";
    }
}

static void collector_task(void *parameter)
{
    (void)parameter;
    uint64_t counter_frequency;
    uint32_t boot_mask = 0U;
    uint64_t ilc_total = 0U;
    __asm__ volatile("mrs %0, cntfrq_el0" : "=r"(counter_frequency));

    printf("\r\n=== Bao four-FreeRTOS demo ===\r\n");
    printf("[collector] VM1 A55-0 owns UART0; counter=%llu Hz\r\n", (unsigned long long)counter_frequency);

    /* Arm SGIs and deassert peripheral reset before publishing the shmem
     * ready flag. Workers wait on that flag; notifying earlier can inject
     * an SGI while the scheduler is not running. */
    for (uint32_t irq = QUAD_IPC_VIRQ_BASE; irq < QUAD_IPC_VIRQ_BASE + QUAD_WORKER_COUNT; irq++) {
        if (interrupt_register_isr((socfpga_hpu_interrupt_t)irq, ipc_isr, NULL) != ERR_OK) {
            printf("[collector] failed to register SGI %lu\r\n", (unsigned long)irq);
            halt();
        }
        if (interrupt_enable((socfpga_hpu_interrupt_t)irq, interrupt_min_interrupt_priority) != ERR_OK) {
            printf("[collector] failed to enable SGI %lu\r\n", (unsigned long)irq);
            halt();
        }
    }

    uint32_t reset = mmio_read32(RSTMGR_BASE + RSTMGR_PER1MODRST);
    reset &= ~(RSTMGR_L4SYSTIMER0 | RSTMGR_GPIO0 | RSTMGR_GPIO1);
    mmio_write32(RSTMGR_BASE + RSTMGR_PER1MODRST, reset);
    quad_ipc_collector_init();

    for (;;) {
        (void)ulTaskNotifyTake(pdTRUE, pdMS_TO_TICKS(1000U));

        for (uint32_t role = QUAD_ROLE_TIMER; role <= QUAD_ROLE_GPIO; role++) {
            quad_msg_t message;
            while (quad_ipc_receive(role, &message)) {
                uint64_t latency = quad_counter_read() - message.timestamp;
                uint64_t latency_ns = quad_counter_to_ns(latency, counter_frequency);

                switch ((quad_msg_type_t)message.type) {
                case QUAD_MSG_BOOT:
                    printf("[%s] online seq=%lu\r\n", role_name(role), (unsigned long)message.sequence);
                    boot_mask |= 1U << (role - QUAD_ROLE_TIMER);
                    if (boot_mask == ((1U << QUAD_WORKER_COUNT) - 1U)) {
                        printf("[collector] all four FreeRTOS VMs online\r\n");
                    }
                    break;
                case QUAD_MSG_TIMER:
                    printf("[%s] expiry=%lu load_ticks=%lu ipc=%llu ns drop=%lu\r\n", role_name(role),
                           (unsigned long)message.value0, (unsigned long)message.value1, (unsigned long long)latency_ns,
                           (unsigned long)quad_ipc_dropped(role));
                    break;
                case QUAD_MSG_ILC:
                    ilc_total += (uint64_t)message.value0;
                    printf("[%s] n=%lu min=%lu max=%lu avg=%lu ns total=%llu ipc=%llu ns drop=%lu\r\n", role_name(role),
                           (unsigned long)message.value0, (unsigned long)message.value1, (unsigned long)message.value2,
                           (unsigned long)message.value3, (unsigned long long)ilc_total, (unsigned long long)latency_ns,
                           (unsigned long)quad_ipc_dropped(role));
                    break;
                case QUAD_MSG_GPIO:
                    printf("[%s] toggle=%lu led=%lu ipc=%llu ns drop=%lu\r\n", role_name(role),
                           (unsigned long)message.value0, (unsigned long)message.value1, (unsigned long long)latency_ns,
                           (unsigned long)quad_ipc_dropped(role));
                    break;
                default:
                    printf("[%s] unknown message type=%lu\r\n", role_name(role), (unsigned long)message.type);
                    break;
                }
            }
        }
    }
}

int main(void)
{
    interrupt_init_gic();
    console_init(configCONSOLE_UART_ID, "115200-8N1");

    TaskHandle_t task = NULL;
    if (xTaskCreate(collector_task, "collector", TASK_STACK, NULL, TASK_PRIORITY, &task) == pdPASS) {
        g_collector_task = task;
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
