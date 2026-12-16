# rgmii_timing.tcl

Equation-based RGMII timing constraints and reporting for the Quartus Timing Analyzer. The library names no board, MAC instance or PHY part: everything design-specific is supplied through one Tcl array per RGMII interface, populated directly from the PHY datasheet and the board. This file is the reference: API, accepted keys, equations, verification and report layout.

The application of this library to AWS EMAC0 on `baseline_a55` (PHY part, datasheet tables, board assumption and measured results) is in `baseline_a55_rgmii_timing.md`.

## Where the I/O delays are written

Start at `::rgmii::detail::constrain_io` in [`rgmii_timing.tcl`](rgmii_timing.tcl). It is the first procedure in that file, under the `I/O DELAYS` banner. That procedure is the `set_input_delay` and `set_output_delay` for every RGMII data and control pin. `rgmii::constrain` calls it after the clocks exist. Pins that share one board interval share one command; a pin with its own flight time gets its own command. The equations those commands use are in [Equations](#equations).

## Altera RGMII guidelines

Altera describes the clock-to-data skew for an HPS EMAC brought out through the GMII-to-RGMII adapter on FPGA HVIOs in [section 12.3.1.5, RGMII Design Guidelines](https://docs.altera.com/r/docs/814346/26.1.1/hard-processor-system-technical-reference-manual-agilex-5-socs/rgmii-design-guidelines) of the *Hard Processor System Technical Reference Manual: Agilex 5 SoCs* (26.1.1). That section analyses 1000 Mb/s only: an 8 ns period, DDR on both edges, and a 4 ns window. At 10 and 100 Mb/s it describes rising-edge single-data-rate signalling, with TX_CLK still driven by the MAC and RX_CLK by the PHY.

The requirement it quotes is the RGMII one: at the receiver, in either direction, the clock lags the data by 1.0 ns to 2.6 ns. The transmitter launches clock and data within ±500 ps at its output pins. Altera recommends targeting 1.5 ns to 2.0 ns of clock delay. It gives three ways to create that skew:

| Method | Manual | This library |
| --- | --- | --- |
| [FPGA programmable I/O delay](https://docs.altera.com/r/docs/814346/26.1.1/hard-processor-system-technical-reference-manual-agilex-5-socs/utilize-fpga-programmable-ioe-delay-feature) | Output delay on TX_CLK and input delay on RX_CLK, set in the Pin Assignment Editor or the QSF, aimed at 1.5 ns to 2.0 ns so the clock sits in the center of the data window. The text quotes about 1.9 ns of output delay and about 7.1 ns of input delay, in about 100 ps steps, and sends speed-grade numbers to the [HPS Programmable I/O Timing Characteristics](https://docs.altera.com/r/docs/813918/current/agilex-5-fpgas-and-socs-device-data-sheet/hps-programmable-i/o-timing-characteristics) in the Agilex 5 data sheet. | Delay chains stay QSF assignments. The report lists the requested and fitted chain on each pin and the measured cell delay. [ADJUST](#adjust-recommended-settings) is the relative data-versus-clock shift from measured slack. Delaying the clock, as the manual does, and delaying that direction's data pins move the shift in opposite directions. The library does not turn taps into nanoseconds, and it does not assume a fixed delay per tap. |
| [PHY RGMII-ID](https://docs.altera.com/r/docs/814346/26.1.1/hard-processor-system-technical-reference-manual-agilex-5-socs/configure-external-phy-rgmii-internal-delay-rgmii-id) | RGMII 2.0 delay at the source. The Agilex 5 HPS EMAC and HPS GMII-to-RGMII Adapter do not insert that delay. | The PHY can. `phy-mode = "rgmii-txid"` turns the PHY TX delay on and leaves RX delay off. Copy the PHY table for the mode the devicetree selects; see [HPS EMAC designs](#hps-emac-designs). |
| [Board trace delay](https://docs.altera.com/r/docs/814346/26.1.1/hard-processor-system-technical-reference-manual-agilex-5-socs/introduce-board-trace-delay) | Extra clock-trace length, with the same 1.5 ns to 2.0 ns target. The PHY's own specification can differ from the generic 1.0 ns to 2.6 ns window; the manual treats trace matching, and SI or TDR checks, as part of this method. | `board.delay_ns` is the flight time of each pin, supplied by the design. The library does not extract traces and does not add a skew target on top of that flight time. |

The 1.0 ns, 2.6 ns and 1.5 ns to 2.0 ns figures are the manual's planning targets for the receiver window and the clock delay. They are not SDC delays and they are not uncertainty keys. Enter the PHY timing for the selected mode in their place (see [PHY timing](#phy-timing)). At 10 and 100 Mb/s the manual leaves the data nibbles as rising-edge checks and does not analyse them; this library still constrains both edges at those speeds, because RX_CTL and TX_CTL change meaning on the falling edge.

### HPS EMAC designs

The Agilex 5 HPS EMAC and HPS GMII-to-RGMII Adapter do not insert RGMII delay. The external PHY can. Select the mode in the devicetree and copy the PHY datasheet table for that mode. Record it in the `Mode:` provenance comment. Do not add pad-skew overrides.

- **`phy-mode = "rgmii"`.** RX and TX internal delay off. RX is edge aligned. TX setup/hold is the PHY table for TX delay disabled. The 1.5 ns to 2.0 ns of clock delay has to come from the FPGA or from extra board clock-trace length.
- **`phy-mode = "rgmii-txid"`.** PHY TX delay on, RX delay off. RX stays edge aligned, so RX clock skew still comes from the FPGA or the board. TX setup/hold is the PHY table for TX delay enabled; do not also add that delay in the FPGA.
- **RX values.** Use `phy.rx.model tco`. When the datasheet has no RX output table for internal delay disabled, use `TskewT` from RGMII v2.0 section 3.3, Table 2: −500 ps min, +500 ps max (`phy.rx.tco_min_ns -0.5`, `phy.rx.tco_max_ns 0.5`).
- **Checking the result.** `rgmii::report` measures the window. Its [ADJUST](#adjust-recommended-settings) intervals are the data-versus-clock shift still needed.

## Directions

| Direction | Signals | Driver | Capture | PHY timing to copy |
| --- | --- | --- | --- | --- |
| RX | RXC, RXD[3:0], RX_CTL | PHY | FPGA | PHY **output** timing (setup/hold, or clock-to-output) |
| TX | TXC, TXD[3:0], TX_CTL | FPGA | PHY | PHY **input** timing (setup/hold) |

## Public API

```tcl
rgmii::constrain parameter_array speed_mbps
rgmii::report    parameter_array ?-speeds speed_list?
```

Sourcing `rgmii_timing.tcl` defines these two procedures and an empty registry. It creates no clocks and applies no constraints by itself.

### `rgmii::constrain parameter_array speed_mbps`

`parameter_array` is the **name** of a Tcl array visible from the caller (global, procedure-local or namespace, qualified or not). Call it once per speed in `constrain_speeds`:

```tcl
foreach s $my_rgmii(constrain_speeds) { rgmii::constrain my_rgmii $s }
```

- Checks every key and value, then every object (each port, `tx.clock_source_pin` and the `tx.hps_clock.*` node, register and master clock must match exactly one object; the launch clock must exist with the speed's period). Any failure is an error **before** any SDC command is emitted.
- Refuses to replace an existing clock of the same name, or to add clocks to an RX/TX clock port that already carries a clock this interface did not create. The one exception is the RX port when `rx.capture_clock` is set; see [RX capture clock](#rx-capture-clock).
- Emits the RX port and virtual clocks, the optional HPS boundary clock (once), the forwarded TX clock, both-edge I/O delays on every pin, the edge exceptions, any additional uncertainty, and two-group logical exclusivity between speed modes.
- Calls [`::rgmii::detail::constrain_io`](rgmii_timing.tcl), the first procedure in `rgmii_timing.tcl`, to write `set_input_delay` and `set_output_delay`. See [Where the I/O delays are written](#where-the-io-delays-are-written).
- Prints the interface header and one equation pair per distinct board interval, as described in [Messages while constraining](#messages-while-constraining). The header is printed before the clocks, and the equation lines after the forwarded TX clock.
- An identical repeat returns the registered result and emits nothing. A different parameter snapshot for the same interface in the same timing context is an error; use a fresh context. A rebuilt netlist without this interface's clocks is detected and treated as fresh. That detection needs no action and is silent unless `::rgmii::debug` is `1`, in which case it is posted as an info message (Quartus has no debug message type).

### Messages while constraining

Each `rgmii::constrain` call prints an interface block, prefixed `Info: RGMII:`. The block starts with a header line and ends with a footer line; the body is three lines. Each distinct data or control board interval then adds one `-max` and one `-min` equation line, naming the pins in that interval. Pins that share an interval share one `set_input_delay` or `set_output_delay` pair. For the 1000 Mb/s interface of this design, with `phy.rx.model tco` and one interval on every data and control pin:

```
Info: RGMII: ---- emac1 1000 Mb/s, period 8.000 ns ----
Info: RGMII:   RX tco -0.500 to 0.500 ns; PCB data 0.000 to 0.020 ns; PCB RXC 0.000 to 0.020 ns
Info: RGMII:   TX tsu -0.900 ns, thold 2.700 ns; PCB data 0.000 to 0.020 ns; PCB TXC 0.000 to 0.020 ns
Info: RGMII:   input_delay -max fpga_rgmii_rxd[0], fpga_rgmii_rxd[1], fpga_rgmii_rxd[2], fpga_rgmii_rxd[3], fpga_rgmii_rx_ctl = tco_max + PCB_data_max - PCB_clk_min = 0.500 + 0.020 - 0.000 = 0.520 ns
Info: RGMII:   input_delay -min fpga_rgmii_rxd[0], fpga_rgmii_rxd[1], fpga_rgmii_rxd[2], fpga_rgmii_rxd[3], fpga_rgmii_rx_ctl = tco_min + PCB_data_min - PCB_clk_max = -0.500 + 0.000 - 0.020 = -0.520 ns
Info: RGMII:   output_delay -max fpga_rgmii_txd[0], fpga_rgmii_txd[1], fpga_rgmii_txd[2], fpga_rgmii_txd[3], fpga_rgmii_tx_ctl = PCB_data_max + tsu - PCB_clk_min = 0.020 + -0.900 - 0.000 = -0.880 ns
Info: RGMII:   output_delay -min fpga_rgmii_txd[0], fpga_rgmii_txd[1], fpga_rgmii_txd[2], fpga_rgmii_txd[3], fpga_rgmii_tx_ctl = PCB_data_min - thold - PCB_clk_max = 0.000 - 2.700 - 0.020 = -2.720 ns
Info: RGMII: --------------------------------------------------------------------------------
```

- The header line names the interface, the speed and the clock period. The next two lines give the PHY values and the board intervals. A pair written `a to b ns` is the minimum and the maximum. `PCB data` is one interval when every data and control pin in that direction shares it, and `per pin` when they do not. Each clock pin uses its own `board.<port>.delay_ns`.
- Each equation line is one `set_input_delay` or `set_output_delay` value, and it names the pins that receive it. A pin with its own flight time gets its own pair of lines. The equations are in [Equations](#equations). With `phy.rx.model setup_hold` the RX lines read `input_delay -max = -tsu + PCB_data_max - PCB_clk_min` and `input_delay -min = thold - half + PCB_data_min - PCB_clk_max`.
- The footer is a line of 80 dashes. It closes the block, so each interface's block sits between a `----` header and a dashed footer.
- A second interface prints its own block under its own `---- <name> <speed> Mb/s, period <T> ns ----` line.

The header is printed before the clocks are created, and the equation lines after the forwarded TX clock.

### `rgmii::report parameter_array ?-speeds speed_list?`

Call from a Timing Analyzer session after the SDC has been read and the netlist updated. `-speeds` defaults to `constrain_speeds`; each speed must be constrained in this context. The report analyses every available operating condition and restores the caller's selection afterwards, even on error. It replaces its own report folder on each call and changes no assignment.

It returns a dict with `verdict`, `worst_slack`, `summary` (including `external_coverage` and `internal_coverage`), `checks` (every external check with its decomposed path and verification result), `internal` (every discovered transfer and check with status `measured`, `excluded` or `unresolved`), `intervals`, `issues`, `fitted`, `requested` and `report_folder`.

## Applying to a design

Follow these steps in order. Use `baseline_a55.sdc` (EMAC0 section) as a complete, working example; the header comment of `rgmii_timing.tcl` has a minimal template.

1. **Collect the inputs.**
   - PHY delay mode: what selects it (strap pins, register defaults, and the Linux devicetree `phy-mode` and pad-skew properties). For an HPS EMAC see [HPS EMAC designs](#hps-emac-designs). `phy-mode = "rgmii-txid"` is PHY TX delay on and RX delay off.
   - PHY timing for that mode: the RGMII output timing (RX) and input timing (TX). Copy the minimum columns from the PHY datasheet; where the datasheet has no table for the mode, use RGMII v2.0 Table 2. See [PHY timing](#phy-timing).
   - Board: per-pin flight time `{min max}`, or a stated planning assumption.
   - RTL: the twelve top-level RGMII port names, and whether anything (for example a PLL) sits between the RXC pin and the register that captures RXD/RX_CTL.

2. **Find the netlist names.** Open the compiled project in the Timing Analyzer, create the timing netlist and read the existing SDC, then:
   - `report_clocks` lists the TX launch clock for each speed (`speed.<s>.tx.launch_clock`), any HPS EMAC clock (`tx.hps_clock.master_clock`), and any PLL clocks.
   - `get_pins -nowarn <pattern>` finds the pin that drives the TXC port (`tx.clock_source_pin`). It must match exactly one pin.
   - For an RX PLL, `get_clock_info -targets` and `-master_clock` on the PLL output confirm which clock is the capture clock and that its master chain reaches the clock on the RXC pin.

3. **Remove the old RGMII constraints.** Delete any existing `create_clock`, `create_generated_clock`, `set_input_delay`, `set_output_delay`, multicycle, false-path and clock-group constraints on the twelve RGMII ports and their clocks. Keep MDIO/MDC constraints; the library does not cover them. Leftover constraints cause `already carries clock` or `already exists` errors, or silently double-constrain paths.

4. **Write the SDC section.** In the design SDC: a provenance comment (see [Recording the source](#recording-the-source)), `source` of `rgmii_timing.tcl` relative to the SDC file, one `array set` with the keys below, and one `rgmii::constrain` call per speed:

   ```tcl
   set rgmii_timing_library [file join [file dirname [info script]] rgmii_timing.tcl]
   source $rgmii_timing_library
   array unset my_rgmii
   array set my_rgmii { ... }
   foreach s $my_rgmii(constrain_speeds) { rgmii::constrain my_rgmii $s }
   ```

   Use a distinct array name and `name` per interface. Constrain only the speeds the clock structure supports; with `rx.capture_clock`, that is the one speed matching the PLL reference.

5. **Check the SDC read order.** Quartus reads IP SDC files and the QSF `SDC_FILE` assignments in a fixed order; the `Info (332104): Reading SDC File:` messages from the Timing Analyzer or Fitter show it.
   - Without `rx.capture_clock`, the library must create the RXC port clock, so any SDC that also creates a clock on that port must not run first.
   - With `rx.capture_clock`, the PLL IP SDC must run **before** the design SDC that calls `rgmii::constrain`. In this design that means the `IP_FILE ip/rgmii_rx_pll.ip` assignment precedes `SDC_FILE baseline_a55.sdc` in the QSF.
   - Re-check the order after adding or moving any `IP_FILE` or `SDC_FILE` assignment.

6. **Re-read the constraints.** SDC-only changes need no recompile. In the Timing Analyzer, start from a fresh timing netlist, read the SDC and update the timing netlist. If `rgmii::constrain` failed after emitting commands, the context is partly constrained; start again from a fresh timing netlist after the fix. Constraint changes that should affect placement need a new fit.

7. **Verify.** Run `rgmii::report <array>` in that Timing Analyzer session (in this design, `report_design_timing`). Check the Interface Summary: external coverage `complete`, no critical issues, the expected clock rows (including "RX capture clock" when set), and the verdict. See [Verification and verdict](#verification-and-verdict).

8. **Close timing.** If checks fail, use the Recommended Settings intervals to choose delay-chain changes in the QSF, refit, and report again. See [ADJUST](#adjust-recommended-settings).

If you change `rgmii_timing.tcl` itself, run `tclsh tests/rgmii_timing_selftest.tcl`; it needs no Quartus.

## Parameter array

### Recording the source

Provenance is not a parameter. Put a comment block beside the array:

```tcl
# PHY:    <vendor part>, <datasheet number and revision>
#   RX:   <table> -- output setup/hold (or clock-to-output) at the PHY pins
#   TX:   <table> -- input setup/hold at the PHY pins
#   State which speeds the tables cover.
# Mode:   <the PHY delay mode the tables assume, and the devicetree phy-mode
#         and pad-skew settings that select it>
# Board:  <extracted flight times, or the planning assumption>
# Margin: <additional uncertainty and its basis, or "none">
```

Any key the library does not read is rejected, so a typo, an obsolete key or a provenance field cannot be silently ignored. Device, tool version, operating corners and fitted settings are queried from Quartus at report time.

### Interface and clocks

| Key | Value | Required |
| --- | --- | --- |
| `name` | identifier (`^[A-Za-z][A-Za-z0-9_]*$`) | yes |
| `report_name` | report folder title | no, default `<name> RGMII` |
| `constrain_speeds` | speeds to constrain in this SDC, each with a launch clock | yes |
| `implementation.edge_relationship` | `same_polarity_ddr` (see [Edge relationship](#edge-relationship)) | yes |
| `rx.clock_port`, `rx.data_ports`, `rx.control_port` | one port / four ports in bit order / one port | yes |
| `rx.capture_clock` | one existing generated clock derived from the clock already on `rx.clock_port` (see [RX capture clock](#rx-capture-clock)) | no |
| `tx.clock_port`, `tx.data_ports`, `tx.control_port` | same shape | yes |
| `tx.clock_source_pin` | the pin driving the TXC port, used as `-source` of the forwarded clock | yes |
| `speed.<s>.tx.launch_clock` | the existing clock that launches TX data at speed `<s>` (`1000`, `100`, `10`) | one per speed the design runs at |
| `tx.hps_clock.name`, `.source_node`, `.target_register`, `.master_clock` | a divide-by-1 boundary clock created once, for a hard MAC whose TX clock is only visible at a register | all four or none |

The speeds that have `speed.<s>.tx.launch_clock` are the design speeds. Speeds not in `constrain_speeds` are still made exclusive with the constrained ones when their launch clock exists.

The library names the clocks it creates `<name>_rx_<s>` (RXC port), `<name>_rx_ref_<s>` (virtual RXC at the PHY) and `<name>_tx_<s>` (forwarded TXC). All are 50% duty at the nominal period: 8 ns at 1000, 40 ns at 100 and 400 ns at 10 Mb/s. When `rx.capture_clock` is set, `<name>_rx_<s>` is not created; the clock already on the RXC port is used instead.

### RX capture clock

By default the library creates `<name>_rx_<s>` on `rx.clock_port` and treats that clock as the one that captures RXD/RX_CTL. Set `rx.capture_clock` when a PLL, or another generated clock, sits between the RX pin and the capturing register.

`rgmii::constrain` then runs after the SDC that creates that clock. For an IOPLL whose reference pin is `rx.clock_port`, that is the PLL IP SDC. The library adopts the clock it finds on the port and does not create a second one:

- the port must already carry exactly one clock,
- that clock's period must be this speed's period and its waveform must be 50% duty,
- `rx.capture_clock` must name one existing generated clock of the same period whose master chain reaches that port clock. The PLL output's direct master is the PLL's internal reference clock; the port clock is further up the chain.

The virtual reference clock, the input delays, and the `same_polarity_ddr` edge exceptions stay with the library. Exceptions, `uncertainty.rx.*`, RX path decomposition, and internal-transfer discovery use the capture clock. The Interface Summary still has an "RX port clock" row for the adopted clock and an "RX capture clock" row for the generated clock. The capture clock's waveform is not required to be 50% duty, since a PLL may phase-shift it.

One clock on the pin has one period, so this mode constrains the speed that matches the PLL reference. When `rx.capture_clock` is not set, the library creates the port clock itself and uses it as the capture clock.

### PHY timing

Copy the minimum guarantees exactly as printed, signed as printed. The values are shared by every pin, both edges and every constrained speed, so the datasheet table must cover all of them.

| Key | Model | Meaning |
| --- | --- | --- |
| `phy.rx.model` | `setup_hold` or `tco` | |
| `phy.rx.setup_ns`, `phy.rx.hold_ns` | `setup_hold` | data valid before / after each RXC edge at the PHY pins |
| `phy.rx.tco_min_ns`, `phy.rx.tco_max_ns` | `tco` | data transition after each RXC edge at the PHY pins; min <= max |
| `phy.tx.model` | `setup_hold` | |
| `phy.tx.setup_ns`, `phy.tx.hold_ns` | `setup_hold` | data required before / after each TXC edge at the PHY pins |

- A missing value is an error. Enter `0` only when the datasheet says 0.
- A field belonging to the other model is an error, so a stale value from a model switch cannot be ignored.
- Do not convert values into SDC delays, subtract half periods or add multicycles; the library derives all of that.
- Setup/hold guarantees describe one PHY delay mode and already include the PHY's programmed internal delay. Do not subtract that delay again. If a different mode is selected, re-read the table for that mode.
- Source rule: use the PHY datasheet table for the selected mode. When the datasheet has no table for that mode (typically RX with the internal delay off, as for an HPS EMAC), the authoritative value is the RGMII specification, RGMII v2.0 section 3.3, Table 2, `TskewT` (data to clock output skew at the transmitter, −500 ps to +500 ps). On RX the PHY is the transmitter, so enter it as `phy.rx.model tco` with `phy.rx.tco_min_ns -0.5` and `phy.rx.tco_max_ns 0.5`. Table 2 does not relax `TskewT` at 10/100 Mb/s, so the same values apply at every speed.

### Board and uncertainty

| Key | Value | Required |
| --- | --- | --- |
| `board.delay_ns` | `{min max}` flight time in ns for every pin that has no override | yes, unless every pin has `board.<port>.delay_ns` |
| `board.<port>.delay_ns` | `{min max}` for one of the twelve ports. A data or control pin uses this as `PCB_data` in its own equation. A clock pin uses it as `PCB_clk`: the RX clock on an input delay, the TX clock on an output delay | no |
| `uncertainty.rx.setup_ns`, `.rx.hold_ns`, `.tx.setup_ns`, `.tx.hold_ns` | non-negative ns, added with `set_clock_uncertainty -add` | no, default 0 |

### Rejected inputs

- Duty-cycle and waveform keys. The PHY limits are referenced to each edge, so the I/O checks do not depend on duty cycle; only half-cycle internal transfers do, and those belong to the design SDC.
- Period keys. The period follows from the speed.
- `implementation.internal_paths`. Internal transfers are discovered by `rgmii::report` (see [Internal transfers](#internal-transfers)); design-specific CDC constraints belong in the design SDC.
- Unknown keys, including provenance fields.

## Equations

`T` = period, `H = T/2`. `PCB_data` is the board flight time of the data or control pins named on that line. `PCB_clk` is the clock pin for that line: the RX clock pin on an input delay, the TX clock pin on an output delay. Each is a `{min max}`. Each delay is attached to reference edge `e`, with `-clock_fall` for the falling edge, and both edges receive the same values.

### Reference planes

- **RX**: input delays are referenced to the virtual clock `<name>_rx_ref_<s>`, RXC at the PHY pins. The physical clock `<name>_rx_<s>` on the FPGA RXC port has the same waveform, so board RXC flight time is an input-delay term and FPGA clock insertion is computed by Quartus.
- **TX**: output delays are referenced to `<name>_tx_<s>`, generated on the TXC port from `tx.clock_source_pin`. Board TXC flight time is an output-delay term and FPGA insertion through the forwarded clock is computed by Quartus.
- Insertion and uncertainty each appear once: no `-source_latency_included`, and additional uncertainty is added on top of the derived value.

### RX-SETUP-HOLD (`phy.rx.model setup_hold`)

```
input_max(e) = -setup + PCB_data_max - PCB_clk_min
input_min(e) =  hold - H + PCB_data_min - PCB_clk_max
```

`input_min` is attached to the edge that launches the next bit, `H` after the edge that captured the previous one, hence the `-H`.

### RX-TCO (`phy.rx.model tco`)

```
input_max(e) = tco_max + PCB_data_max - PCB_clk_min
input_min(e) = tco_min + PCB_data_min - PCB_clk_max
```

The previous bit is captured `H` before the launching edge by the retained opposite-edge hold check, so no `-H` term appears.

### TX-SETUP-HOLD (`phy.tx.model setup_hold`)

```
output_max(e) = PCB_data_max + setup - PCB_clk_min
output_min(e) = PCB_data_min - hold  - PCB_clk_max
```

### Worked examples (1000 Mb/s, zero board skew)

RX with setup = hold = 1.2 ns. One character = 0.4 ns, column 0 = -4 ns:

```
RX at the PHY pins (virtual reference clock), ns

RXC   __________/---------\_________/
data  ====xxx=======xxx=======xxx====
             ^     ^   ^     ^
                  R         F
      -4        0         4         8
             -1.2  1.2 2.8   5.2

Rising capture at 0:
  setup  reference rise 0 -> capture rise 0 (relationship 0)
         latest prior transition = 0 + input_max = -1.2
  hold   reference fall 4 -> capture rise 0 (relationship -4)
         earliest next transition = 4 + input_min = 4 + (1.2 - 4) = 1.2
Falling capture at 4: the same with edges swapped (2.8 and 5.2).
input_max = -1.2 and input_min = -2.8 on both edges.
```

RX edge aligned, internal delay off, with `TskewT` = ±0.5 ns (`tco_min = -0.5`, `tco_max = 0.5`):

```
RX at the PHY pins (virtual reference clock), ns

RXC   __________/---------\_________/
data  xx=======xxx=======xxx=======xxx
               ^ ^       ^ ^
                R         F
      -4        0         4         8
            -0.5 0.5   3.5 4.5

Rising capture at 0:
  setup  reference rise 0 -> capture rise 0 (relationship 0)
         latest transition of the bit = 0 + input_max = +0.5
  hold   reference fall 4 -> capture rise 0 (relationship -4)
         earliest transition of the next bit = 4 + input_min = 3.5
Falling capture at 4: the same with edges swapped (3.5 and 4.5).
input_max = +0.5 and input_min = -0.5 on both edges.
```

Data changes around each RXC edge, so the FPGA must delay the capture clock by about a quarter period (2 ns at 1000 Mb/s) relative to the data, or delay the data the opposite way, before setup and hold can both pass.

TX with setup = hold = 0.8 ns:

```
TX at the PHY pins (forwarded TXC), ns

TXC   __________/---------\_________/
need  ===xxxxx=====xxxxx=====xxxxx===
              ^   ^     ^   ^
                  R         F
      -4        0         4         8
'^' = -0.8, +0.8, 3.2, 4.8: data stable 0.8 ns either side of each edge.
  setup  launch rise 0 -> capture rise 0 (relationship 0): output_max = +0.8
  hold   launch fall 4 -> capture rise 0 (relationship -4): output_min = -0.8
```

At 10/100 Mb/s the same equations apply with the longer `H`; for example, at 100 Mb/s `input_min = 1.2 - 20 = -18.8` ns. RX_CTL and TX_CTL carry different signals on each edge at every speed, so both-edge checks are kept on every pin at every speed.

### Edge relationship

`same_polarity_ddr`: the DDR register half that samples on the rising clock edge receives the bit associated with the rising reference (RX) or launch (TX) edge, and likewise for falling. Applied to RX (virtual reference to port clock) and TX (launch to forwarded clock):

| reference/launch -> capture | setup | hold |
| --- | --- | --- |
| rise -> rise | kept, multicycle 0 | false path |
| fall -> fall | kept, multicycle 0 | false path |
| rise -> fall | false path | kept |
| fall -> rise | false path | kept |

Confirm this against the DDR register and converter RTL. A reversed association shifts every check by half a period and can still report plausible slack. The report verifies the launch edge, capture edge and relationship of every measured path, and that the excluded pairs time nothing.

### ADJUST (Recommended Settings)

`d` is a change of data-path delay relative to the clock path, in ns. `d > 0` means the data arrives later, or the clock earlier. For a measured check, `setup' = setup - d` and `hold' = hold + d`, so every check reaches zero slack when

```
max(-hold_i) <= d <= min(setup_i)
```

The report gives this interval per pin and as the common intersection over all pins of a direction, across both edges, every analysed corner and every reported speed. An empty interval means no single shift closes every check. The interval is arithmetic on measured slack; it is not a tap setting, assumes no linear tap delay, scores no PHY configuration and changes no assignment. Any change needs a new fit and a new report.

### Clock modes

Each constrained speed gets its own RX port clock (`create_clock -add`), RX virtual reference and forwarded TX clock. Alternative modes are made logically exclusive with two-group `set_clock_groups` only, RX and TX separately; a clock pair is never grouped twice. RX and TX are not grouped with each other, and internal clock-domain crossings are never cut by the library.

## Verification and verdict

`rgmii::report` checks the netlist rather than the request:

- **Clocks**: each RX clock has the expected period, 50% waveform and target. The forwarded clock has the expected period, master and target. The RX port carries exactly this interface's port clocks. The HPS boundary clock, if any, has the expected master and register.
- **Paths**: for every pin, capture edge, check and corner, the worst path must exist and must have the expected clocks, launch edge, capture edge and relationship (setup 0, hold `-H`). Its effective external delay must equal the requested value: RX `iext` equals the input delay, and TX `oext` equals the negated output delay.
- **Exceptions**: the eight excluded edge pairs per speed time no paths, the TX clock port has no timed data paths, and no clock other than the speed's launch clock launches into its TX output delays.

### Internal transfers

The parameter array names no internal registers. `rgmii::report` discovers the internal transfers of each reported speed from the timing netlist:

1. `report_clock_transfers -setup` and `-hold` list every clock pair in the design, with RR/FR/RF/FF path counts and Quartus's classification (for example `Intra-Clock (Timed Safe)`, `Asynchronous (Timed Unsafe)`, `Ignored (Not Timed)`).
2. A pair is an internal transfer of the interface when the speed's RX port clock, RX capture clock or TX launch clock is its source or destination, and neither side is the RX virtual reference or the forwarded TX clock (those pairs are the external I/O checks).
3. Each internal pair is measured per corner with `get_timing_paths -from_clock -to_clock -from K -to K`, where `K` is every keeper except ports, so only register-to-register paths are counted. The worst Setup and Hold paths are reported in panels.
4. A pair or edge cut by an existing exception is listed as **excluded**, with the reason from `get_clock_pair_info -false_path` (for example `clock_group_logically_exclusive`) or the number of paths cut by path-level exceptions. A pair that Quartus times but for which no register-to-register path is returned is listed as **unresolved**.

Discovery creates no constraint and changes no exception. It does not assume RX and TX are related: the two directions are separate pairs, and any crossing between them is reported only if Quartus times it. Asynchronous crossings, such as the GMII CRS/COL signals, are reported with whatever constraints the design SDC applies.

Limits of discovery:

- Only transfers that start or end on the RX port clock or the TX launch clock are found. Logic clocked by other clocks between the RGMII registers and the MAC is not covered unless it crosses one of those clocks.
- When the TX launch clock is shared with other logic (as an HPS or PLL clock may be), its intra-clock transfer includes that logic too.
- When several speeds are constrained together, the other speeds' RX clocks share the RX port. Their pairs with this speed's clocks are reported unless the design cuts them, for example with clock groups.
- Excluded and unresolved transfers are not timed and are never evidence of passing.

### Verdict

The Interface Summary reports these results:

| Row | Meaning |
| --- | --- |
| External RGMII coverage | `complete` when every expected I/O check was measured and verified and there are no critical issues |
| Result | the overall verdict below, from the worst measured external and discovered internal slack |
| RX window, TX window | worst setup slack plus worst hold slack across every pin, edge, corner and reported speed, and the common data-delay change `d` that centers the window. A negative margin means no common shift passes both checks. |

Internal-transfer counts (measured, excluded, unresolved) remain in the Timing Summary panel and the returned `summary` dict.

| Verdict | Condition |
| --- | --- |
| `FAIL` | a measured external check or discovered internal transfer has negative slack |
| `FAIL (coverage incomplete)` | as above, and an external check is absent or a critical issue was found |
| `INCOMPLETE` | no negative slack, but an external check is absent or a critical issue was found (any verification mismatch is critical) |
| `PASS (external only)` | external coverage complete and passing, but no internal transfer was measured |
| `PASS (internal coverage partial)` | as `PASS`, but at least one discovered transfer is unresolved |
| `PASS` | external coverage complete, every timed discovered transfer measured, all measured slack >= 0 |

`PASS` covers the RGMII I/O checks and the discovered internal transfers only.

## Report structure

The report folder (`report_name`) contains:

1. **Interface Summary**: the result, external and internal coverage, and limiting margins first, then device, tool, corners, speeds, PHY timing and equation, uncertainty, verified clock and exception settings -- including an "RX capture clock" row, distinct from the "RX port clock" row whenever `rx.capture_clock` is set -- requested and effective I/O delays, and per pin the board delay, fitted location, requested (QSF) and fitted (Fitter Delay Chain Summary) delay chains (`unavailable` when not retrievable). Issues are listed last.
2. **`<s> Mbps` > `<corner>`**: `RX Data`, `RX Control`, `TX Data`, `TX Control`, each with Setup and Hold `report_timing` panels; `Internal Transfers` > `<from clock> -> <to clock>` > Setup and Hold for each discovered, timed transfer; and a subordinate **Path Decomposition** table for every check (slack, launch and latch time, requested and effective external delay, clock insertions, data delay, delay chain, cell Tco and requirement, uncertainty, CPPR, residual, verification).
3. **Timing Summary**: worst slack per speed, corner, category and check, with the limiting pin and edge; every discovered internal transfer with its worst register path, or `EXCLUDED` or `UNRESOLVED` with the reason.
4. **Recommended Settings**: the ADJUST intervals and their common intersection.

## Troubleshooting

Messages are prefixed `rgmii:`. Parameter and object errors stop `rgmii::constrain` before it emits anything. Errors after the object checks are followed by `interface <name> speed <s> failed after N constraint commands; use a fresh timing context after fixing the error`; fix the cause, then re-read the SDC from a fresh timing netlist.

| Message (abbreviated) | Cause | Fix |
| --- | --- | --- |
| `unknown parameter(s): ...` | Typo, obsolete key or provenance field in the array | Use only the keys in [Parameter array](#parameter-array); move provenance into a comment |
| `missing required parameter '...'` / `missing board delay for '...'` | Required key absent | Add it; enter `0` only when the source says 0 |
| `<key>: port/pin/node/register/clock '...' matched N objects; exactly one required` | Name or pattern wrong, or the object does not exist yet | Check the name in the Timing Analyzer; for a clock created by another SDC, fix the read order |
| `speed.<s>.tx.launch_clock '...' has period ...` | Wrong clock for that speed | Pick the clock at the RGMII period for that speed |
| `clock '...' already exists; refusing to replace it` | The SDC was read twice in one context, or another SDC uses the library's clock name | Use a fresh timing netlist; rename the other clock |
| `... already carries clock '...' that this interface did not create` | Another constraint or IP SDC puts a clock on the RXC/TXC port | Remove the old constraint; if a PLL on RXC created it, set `rx.capture_clock` |
| `rx.capture_clock is set, so RX clock port '...' must already carry exactly one clock` | The PLL IP SDC runs after the design SDC, or the pin has several clocks | Fix the read order so the PLL SDC runs first |
| `RX clock port '...' clock '...' has period ...` / `has waveform ...` | The clock on RXC does not match the constrained speed | Constrain the speed that matches the PLL reference; check the PLL reference frequency |
| `rx.capture_clock '...' must be a generated clock derived from RX port clock '...'` | Wrong capture clock, or a PLL fed from another clock | Use the PLL output that clocks the RX capture registers |
| `interface ... was already constrained in this timing context with a different parameter snapshot` | Array changed without resetting the context | Start a fresh timing netlist |
| `interface ... has no constraints in this timing context` / `speed ... is not constrained` (from `rgmii::report`) | Report run before the SDC was read, or for a speed not in `constrain_speeds` | Read the SDC first; add the speed and re-read in a fresh context |
| Report shows `MISSING` clock rows or `ABSENT` checks | Clock names or capture clock not as expected in the netlist, or paths cut | Check the Issues rows; compare `report_clocks` with the Interface Summary |

## Limits

- One edge relationship (`same_polarity_ddr`), one RX setup/hold model, one RX clock-to-output model and one TX setup/hold model. PHY values are shared across pins, edges and speeds. Board flight time is per pin.
- Nominal periods and 50% clocks only. Duty-cycle tolerance is not modelled; it affects half-cycle internal transfers, not the edge-referenced I/O checks.
- Board flight time is a supplied `{min max}`; the library does not extract it.
- Internal coverage is limited to discovered transfers of the interface clocks (see [Internal transfers](#internal-transfers)).
- MDIO/MDC, PHY register and strap programming, and devicetree selection are out of scope.
- The Altera 1.5 ns to 2.0 ns clock-skew target and the approximate I/O-delay ranges are vendor planning figures. See [Altera RGMII guidelines](#altera-rgmii-guidelines). They are not parameters. The ±500 ps transmitter skew is a parameter only as RGMII v2.0 Table 2 `TskewT`, entered through `phy.rx.model tco` when the PHY datasheet has no RX table for internal delay off.
