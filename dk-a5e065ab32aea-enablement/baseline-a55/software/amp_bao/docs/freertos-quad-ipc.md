# Four FreeRTOS guests — Bao IPC (`CONFIG=freertos_quad`)

How the four guests exchange messages after you boot the `freertos_quad`
SD image. This configuration has **no Linux**. Inter-VM traffic is
shared memory for the payload and a Bao IPC hypercall for the notify.

## Roles

| VM | Core | App | Role |
|----|------|-----|------|
| VM1 | A55-0 | `quad_demo/collector` | Sole UART0 owner; drains worker rings |
| VM2 | A55-1 | `quad_demo/timer` | HPS timer2 worker |
| VM3 | A76-0 | `quad_demo/ilc` | FPGA interval timer + ILC worker |
| VM4 | A76-1 | `quad_demo/gpio` | HPS GPIO LED worker |
| Hypervisor | — | Bao | Maps 64 KiB shmem at IPA `0xC4000000`; injects collector SGIs |

Bao embeds all four FreeRTOS images in `bao.bin` (`VM_IMAGE` in
`configs/freertos_quad/config.c`). U-Boot loads only `bao.bin`.

Hub-and-spoke: workers never talk to each other. Each worker writes
**its own** single-producer/single-consumer (SPSC) ring. The collector
is the only consumer and the only VM that maps UART0.

Bao IPC is a doorbell (no payload). A multi-producer ring would need
guest atomics in shmem; Bao has no lock service. Three SPSC rings keep
each worker lock-free.

This example does not use OpenAMP/RPMsg. The `linux_freertos` RPMsg
path needs Linux as the virtio driver. See
[linux-freertos-rpmsg.md](linux-freertos-rpmsg.md).

## Bring-up on the board

1. Flash the `freertos_quad` SD image (`bao.bin`, `u-boot.itb`, and `boot.scr`
   on the FAT partition, plus `fpga.rbf` for the complete demo).
2. U-Boot loads `fpga.rbf` when present, runs `bridge enable`, then jumps to
   Bao (`configs/freertos_quad/boot.cmd`). Without the bitstream, Bao still
   starts but the ILC worker has no FPGA fabric.
3. Watch UART0. After the Bao banner the collector prints:

```
=== Bao four-FreeRTOS demo ===
[collector] VM1 A55-0 owns UART0; counter=<CNTFRQ_EL0> Hz
[VM4 A76-1 GPIO] online seq=0
[VM3 A76-0 ILC] online seq=0
[VM2 A55-1 timer2] online seq=0
[collector] all four FreeRTOS VMs online
```

Worker order can vary. Then timer expiries, per-window ILC min/max/avg in
nanoseconds every ten valid captures (`n=10 min=… max=… avg=… ns total=…`),
and GPIO toggles follow. Each worker line includes
doorbell latency (`ipc=… ns`) from `CNTVCT_EL0` (worker stamps just before HVC;
collector samples in the drain path) and a per-ring `drop=` count.

The collector owns the global reset-manager page. It deasserts timer2
and GPIO reset **once**, then publishes the shmem ready flag. Workers
wait on that flag before touching MMIO.

## Shmem layout (IPA `0xC4000000`, 64 KiB)

Mapped into all four VMs at the same IPA (`place_phys=false`; Bao picks
the PA). Layout is `quad_shared_t` in
`freertos/apps/quad_demo/ipc/quad_ipc.c`:

| Field | Contents |
|-------|----------|
| Header | `magic` (`0x51495043`), `version` (1), `ready` (collector publishes 1 last) |
| `rings[0]` | VM2 (timer) → VM1 |
| `rings[1]` | VM3 (ILC) → VM1 |
| `rings[2]` | VM4 (GPIO) → VM1 |

Each ring is SPSC, depth 16, power of two:

- Producer owns `head`; consumer owns `tail`.
- Producer writes the `quad_msg_t` slot, `dmb ishst`, then publishes `head`.
- Consumer observes `head != tail`, `dmb ishld`, copies the slot, then
  advances `tail`.
- If `(head + 1) == tail`, the producer increments `dropped` and skips
  the write (no blocking in the worker).

`quad_msg_t` is 32 bytes with `timestamp` (`CNTVCT_EL0`) first so the
64-bit field is naturally aligned, then `sequence`, `type` (`BOOT` /
`TIMER` / `ILC` / `GPIO`), and four `value*` fields.

Shared mapping is Inner-Shareable / cacheable (Bao IPC shmem). Barriers
above are required.

## Notification path

Workers map the IPC window but set `.interrupt_num = 0` in `config.c`
(send-only). Only the collector receives doorbells.

```
Worker event (timer2 / ILC IRQ / GPIO task)
  → write that worker's SPSC ring
  → HVC FID 0x86000001  (x1 = ipc_id 0, x2 = event_id)
        event 0 = timer, 1 = ILC, 2 = GPIO
  → Bao injects collector SGI 2 / 3 / 4
  → collector ISR wakes the drain task
  → drain copies the ring and prints on UART0
```

`event_id` only selects **which SGI** Bao injects. The collector registers
one ISR for all three and its task always drains timer, then ILC, then
GPIO, so a lost wake does not stall a worker.

To notify a different VM, that VM needs an inbound
`ipc.interrupts[]` entry in `config.c` and a guest ISR. The hypercall
does not change.

## Where to look in the tree

| Topic | Path |
|-------|------|
| Bao VM / shmem / doorbell IRQs | `configs/freertos_quad/config.c` |
| Guest IPAs, apps, cores | `configs/freertos_quad/config.mk` |
| U-Boot FPGA + `go` | `configs/freertos_quad/boot.cmd` |
| Config overview | `configs/freertos_quad/README.md` |
| Ring ABI + HVC | `freertos/apps/quad_demo/ipc/` |
| Collector UART drain | `freertos/apps/quad_demo/collector/` |
| Worker apps | `freertos/apps/quad_demo/{timer,ilc,gpio}/` |
