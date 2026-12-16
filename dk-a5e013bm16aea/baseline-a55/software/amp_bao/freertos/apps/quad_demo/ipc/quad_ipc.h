/*
 * SPDX-FileCopyrightText: Copyright (C) 2026 Altera Corporation
 * SPDX-License-Identifier: MIT-0
 */

#ifndef QUAD_IPC_H
#define QUAD_IPC_H

#include <stdbool.h>
#include <stdint.h>

#define QUAD_ROLE_COLLECTOR 0U
#define QUAD_ROLE_TIMER 1U
#define QUAD_ROLE_ILC 2U
#define QUAD_ROLE_GPIO 3U
#define QUAD_WORKER_COUNT 3U

#define QUAD_IPC_VIRQ_BASE 2U

typedef enum {
    QUAD_MSG_BOOT = 1,
    QUAD_MSG_TIMER,
    QUAD_MSG_ILC,
    QUAD_MSG_GPIO,
} quad_msg_type_t;

typedef struct {
    uint64_t timestamp;
    uint32_t sequence;
    uint32_t type;
    uint32_t value0;
    uint32_t value1;
    uint32_t value2;
    uint32_t value3;
} quad_msg_t;

void quad_ipc_collector_init(void);
bool quad_ipc_ready(void);
bool quad_ipc_send(uint32_t worker_role, quad_msg_type_t type, uint32_t value0, uint32_t value1, uint32_t value2,
                   uint32_t value3);
bool quad_ipc_receive(uint32_t worker_role, quad_msg_t *message);
uint32_t quad_ipc_dropped(uint32_t worker_role);
uint64_t quad_counter_read(void);
uint64_t quad_counter_to_ns(uint64_t ticks, uint64_t frequency_hz);
void quad_ipc_notify(uint32_t worker_role);

#endif
