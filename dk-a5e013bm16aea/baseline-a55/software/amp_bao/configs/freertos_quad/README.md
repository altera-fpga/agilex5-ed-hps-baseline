# Four FreeRTOS VMs

This configuration runs one single-core FreeRTOS guest on every Agilex 5 HPS
application core under Bao.

- VM1 on A55 core 0 owns UART0 and prints messages received from all workers.
- VM2 on A55 core 1 owns HPS timer2 and timestamps periodic expiries.
- VM3 on A76 core 0 owns the FPGA interval timer and Interrupt Latency Counter
  (ILC), reporting cumulative minimum, average, and maximum latency.
- VM4 on A76 core 1 owns HPS GPIO0 and blinks the two HPS LEDs.

Each worker has a dedicated single-producer/single-consumer ring in a 64 KiB
shared-memory window. The worker writes a fixed-size message, publishes the ring
head with an Arm release barrier, and calls Bao's IPC hypercall. Bao injects a
worker-specific SGI into the collector. The collector drains all rings and is
the only VM that accesses UART0. Shmem layout and the HVC doorbell path are in
[docs/freertos-quad-ipc.md](../../docs/freertos-quad-ipc.md).

Each VM is a separate application under `freertos/apps/quad_demo/`:
`collector`, `timer`, `ilc`, and `gpio`. Ring ABI and Bao doorbell code live in
`freertos/apps/quad_demo/ipc/`. To replace one guest, point that instance's
`SAMPLE_INST_<n>` in `config.mk` at the customer's app (a flat directory or a
nested path such as `quad_demo/timer`) while keeping its `CORE_INST_<n>`,
memory window, and device assignment consistent with `config.c`.

This first version intentionally does not use RPMsg. The existing RPMsg example
uses Linux as the virtio driver and FreeRTOS as the virtio device; a four-
FreeRTOS system would require a new FreeRTOS virtio-driver peer and lifecycle
protocol. The Bao doorbell plus shared-ring design keeps the initial example
small while preserving a clear path to a later OpenAMP transport.

## Build

Run from the `amp_bao` solution directory:

```bash
make CONFIG=freertos_quad freertos
make CONFIG=freertos_quad bao
make CONFIG=freertos_quad FPGA_RBF=/absolute/path/to/core.rbf sdcard
```

`FPGA_RBF` is recommended: the A76 real-time worker accesses the interval timer
and ILC in FPGA fabric. Omit it to iterate on collector, timer, or GPIO guests
without a bitstream; the build warns, U-Boot skips `fpga load`, and Bao still
starts. The ILC worker then has no fabric. The build produces four
independently linked FreeRTOS ELF/bin pairs and embeds all four binary images
into `bao.bin`.

The timer worker programs timer2 with a raw load count of 500,000,000 ticks,
which is about five seconds at the ~100 MHz timer clock measured on the 013B
board. The UART log reports the raw value rather than claiming a wall-clock
period; the actual timer clock is established by the platform clock handoff and
must be measured on the target if an exact period is required.

## Expected UART output

After the Bao banner, the collector prints one online line per worker, followed
by timer expiries, per-window ILC min/max/avg in nanoseconds every ten valid
captures (`n=10 min=… max=… avg=… ns total=…`), and
GPIO state changes. Every worker line also reports Bao IPC notification latency
measured with `CNTVCT_EL0` and the collector's runtime `CNTFRQ_EL0`.

Only the collector maps UART0. It also owns the page-granular global reset
manager and releases timer2/GPIO in one read-modify-write before publishing IPC
readiness. The workers wait for that flag before touching their peripherals,
which avoids cross-VM lost updates on the shared control register.
