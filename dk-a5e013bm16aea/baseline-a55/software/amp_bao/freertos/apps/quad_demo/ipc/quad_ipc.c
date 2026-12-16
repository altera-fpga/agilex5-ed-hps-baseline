/*
 * SPDX-FileCopyrightText: Copyright (C) 2026 Altera Corporation
 * SPDX-License-Identifier: MIT-0
 */

#include "quad_ipc.h"

#include <stddef.h>

#ifndef QUAD_SHMEM_BASE
#error "QUAD_SHMEM_BASE must be defined (guest IPA of the Bao IPC window)"
#endif

#define QUAD_IPC_MAGIC 0x51495043U
#define QUAD_IPC_VERSION 1U
#define QUAD_RING_DEPTH 16U
#define QUAD_RING_MASK (QUAD_RING_DEPTH - 1U)
#define BAO_HC_IPC_FID 0x86000001ULL
#define BAO_IPC_ID 0ULL
#define NS_PER_SEC 1000000000ULL

typedef struct {
    volatile uint32_t head;
    volatile uint32_t tail;
    volatile uint32_t dropped;
    volatile uint32_t next_sequence;
    volatile quad_msg_t messages[QUAD_RING_DEPTH];
} quad_ring_t;

typedef struct {
    volatile uint32_t magic;
    volatile uint32_t version;
    volatile uint32_t ready;
    uint32_t reserved;
    quad_ring_t rings[QUAD_WORKER_COUNT];
} quad_shared_t;

_Static_assert((QUAD_RING_DEPTH & QUAD_RING_MASK) == 0U, "ring depth must be a power of two");
_Static_assert(sizeof(quad_msg_t) == 32U, "quad_msg_t ABI must stay packed at 32 bytes");
_Static_assert(sizeof(quad_shared_t) <= 0x10000U, "IPC state exceeds configured shmem");
_Static_assert((QUAD_ROLE_GPIO - QUAD_ROLE_TIMER + 1U) == QUAD_WORKER_COUNT, "worker role span mismatch");

static volatile quad_shared_t *const g_shared = (volatile quad_shared_t *)(uintptr_t)QUAD_SHMEM_BASE;

static inline void release_barrier(void)
{
    __asm__ volatile("dmb ishst" ::: "memory");
}

static inline void acquire_barrier(void)
{
    __asm__ volatile("dmb ishld" ::: "memory");
}

static volatile quad_ring_t *ring_for_role(uint32_t worker_role)
{
    if ((worker_role < QUAD_ROLE_TIMER) || (worker_role > QUAD_ROLE_GPIO)) {
        return NULL;
    }

    return &g_shared->rings[worker_role - QUAD_ROLE_TIMER];
}

static void copy_msg_from_volatile(quad_msg_t *dst, const volatile quad_msg_t *src)
{
    dst->timestamp = src->timestamp;
    dst->sequence = src->sequence;
    dst->type = src->type;
    dst->value0 = src->value0;
    dst->value1 = src->value1;
    dst->value2 = src->value2;
    dst->value3 = src->value3;
}

uint64_t quad_counter_read(void)
{
    uint64_t value;
    __asm__ volatile("mrs %0, cntvct_el0" : "=r"(value));
    return value;
}

uint64_t quad_counter_to_ns(uint64_t ticks, uint64_t frequency_hz)
{
    if (frequency_hz == 0U) {
        return 0U;
    }

    /* Split before multiplying by 1e9 so a multi-second delay cannot wrap uint64. */
    uint64_t seconds = ticks / frequency_hz;
    uint64_t remainder = ticks % frequency_hz;
    return (seconds * NS_PER_SEC) + ((remainder * NS_PER_SEC) / frequency_hz);
}

void quad_ipc_collector_init(void)
{
    g_shared->ready = 0U;
    release_barrier();

    for (uint32_t i = 0U; i < QUAD_WORKER_COUNT; i++) {
        g_shared->rings[i].head = 0U;
        g_shared->rings[i].tail = 0U;
        g_shared->rings[i].dropped = 0U;
        g_shared->rings[i].next_sequence = 0U;
    }

    g_shared->version = QUAD_IPC_VERSION;
    g_shared->magic = QUAD_IPC_MAGIC;
    release_barrier();
    g_shared->ready = 1U;
    release_barrier();
}

bool quad_ipc_ready(void)
{
    if (g_shared->ready == 0U) {
        return false;
    }
    acquire_barrier();
    return (g_shared->magic == QUAD_IPC_MAGIC) && (g_shared->version == QUAD_IPC_VERSION);
}

bool quad_ipc_send(uint32_t worker_role, quad_msg_type_t type, uint32_t value0, uint32_t value1, uint32_t value2,
                   uint32_t value3)
{
    volatile quad_ring_t *ring = ring_for_role(worker_role);
    if ((ring == NULL) || !quad_ipc_ready()) {
        return false;
    }

    uint32_t head = ring->head;
    uint32_t next = (head + 1U) & QUAD_RING_MASK;
    acquire_barrier();
    if (next == ring->tail) {
        ring->dropped++;
        return false;
    }

    volatile quad_msg_t *slot = &ring->messages[head];
    slot->timestamp = quad_counter_read();
    slot->sequence = ring->next_sequence++;
    slot->type = (uint32_t)type;
    slot->value0 = value0;
    slot->value1 = value1;
    slot->value2 = value2;
    slot->value3 = value3;
    release_barrier();
    ring->head = next;
    release_barrier();
    return true;
}

bool quad_ipc_receive(uint32_t worker_role, quad_msg_t *message)
{
    volatile quad_ring_t *ring = ring_for_role(worker_role);
    if ((ring == NULL) || (message == NULL)) {
        return false;
    }

    uint32_t tail = ring->tail;
    acquire_barrier();
    if (tail == ring->head) {
        return false;
    }
    copy_msg_from_volatile(message, &ring->messages[tail]);
    release_barrier();
    ring->tail = (tail + 1U) & QUAD_RING_MASK;
    return true;
}

uint32_t quad_ipc_dropped(uint32_t worker_role)
{
    volatile quad_ring_t *ring = ring_for_role(worker_role);
    if (ring == NULL) {
        return 0U;
    }
    acquire_barrier();
    return ring->dropped;
}

void quad_ipc_notify(uint32_t worker_role)
{
    if ((worker_role < QUAD_ROLE_TIMER) || (worker_role > QUAD_ROLE_GPIO)) {
        return;
    }

    uint64_t event_id = (uint64_t)(worker_role - QUAD_ROLE_TIMER);
    register uint64_t x0 __asm__("x0") = BAO_HC_IPC_FID;
    register uint64_t x1 __asm__("x1") = BAO_IPC_ID;
    register uint64_t x2 __asm__("x2") = event_id;
    /* SMCCC: the conduit may clobber x0–x17. x0–x2 are operands. */
    __asm__ volatile("hvc #0"
                     : "+r"(x0)
                     : "r"(x1), "r"(x2)
                     : "memory", "x3", "x4", "x5", "x6", "x7", "x8", "x9", "x10", "x11", "x12", "x13", "x14", "x15",
                       "x16", "x17");
    (void)x0;
}
