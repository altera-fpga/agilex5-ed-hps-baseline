/*
 * Copyright (c) 2026 Altera Corporation
 *
 * SPDX-License-Identifier: Apache-2.0
 *
 * Example customer thread. Starts at boot via K_THREAD_DEFINE (delay 0).
 * Replace this with your own application logic, or remove it from
 * app/CMakeLists.txt if unused.
 */

#include <zephyr/kernel.h>
#include <zephyr/sys/printk.h>

#define CUSTOM_TASK_STACK_SIZE 1024
#define CUSTOM_TASK_PRIORITY 5

static void custom_task_thread(void *arg1, void *arg2, void *arg3)
{
    ARG_UNUSED(arg1);
    ARG_UNUSED(arg2);
    ARG_UNUSED(arg3);

    while (1) {
        //printk("Custom task thread is running\n");
        k_sleep(K_SECONDS(5));
    }
}

K_THREAD_DEFINE(custom_task_thread_id, CUSTOM_TASK_STACK_SIZE, custom_task_thread, NULL, NULL, NULL,
                CUSTOM_TASK_PRIORITY, 0, 0);
