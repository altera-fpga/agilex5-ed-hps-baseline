# Four-VM FreeRTOS demo apps

One directory per VM role, plus shared IPC:

| Path | VM | Role |
|------|----|------|
| `collector/` | VM1 (A55-0) | UART0 owner; drains worker rings |
| `timer/` | VM2 (A55-1) | HPS timer2 worker |
| `ilc/` | VM3 (A76-0) | FPGA interval timer / ILC worker |
| `gpio/` | VM4 (A76-1) | HPS GPIO LED worker |
| `ipc/` | all | Ring ABI and Bao doorbell |

`configs/freertos_quad/config.mk` selects each app with a nested `SAMPLE_INST_n`
path (`quad_demo/collector`, …). CMake `project()` uses the leaf name
(`freertos_collector.elf`). To swap one VM, change that instance’s
`SAMPLE_INST_n` to another app under `freertos/apps/` (or a nested path) and
keep `CORE_INST_n` plus Bao `config.c` assignment consistent.
