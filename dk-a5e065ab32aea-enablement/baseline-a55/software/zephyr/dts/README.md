# Devicetree

`boards/custom_baseline_a55.overlay` is the design overlay: declare FPGA soft
IP for this address map (disabled by default). Applied via snippet
`-S baseline-a55` on top of the upstream board DTS:
`../zephyrproject/zephyr/boards/intel/socfpga/agilex5_socdk/intel_socfpga_agilex5_socdk.dts`.

Set `status = "okay"` in that design overlay when fabric soft IP is needed.

Related Kconfig options belong in `app/prj.conf`.

Bindings for out-of-tree nodes live under `dts/bindings/` (Zephyr layout),
e.g. `dts/bindings/sysid/` for System ID. The out-of-tree module registers
`dts_root: .` and `snippet_root: .` in `zephyr/module.yml`.

## Example: System ID soft IP

DT node in `boards/custom_baseline_a55.overlay`, under the FPGA bridge:

```dts
&fpga0 {
	fpga_sysid0: sysid@20010000 {
		compatible = "altr,sysid-1.0";
		reg = <0x20010000 0x8>;
		status = "disabled";
	};
};
```

To use it: keep `&fpga0` enabled, use `drivers/sysid/` and
`include/app/drivers/altera_sysid.h`, and set `CONFIG_ALTERA_SYSID=y` in
`app/prj.conf`.

See [Edit the design overlay](../README.md#edit-the-design-overlay).
