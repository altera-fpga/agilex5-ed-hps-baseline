# Set the default time format
set_time_format -unit ns -decimal_places 3

# Create shorthand names for clocks
set MAIN_CLOCK [get_clocks {u_tsn_rgmii_hvio_top|u_shell_subsys|u_clocks_and_resets|clks_and_rsts|u_sys_pll|iopll_0_outclk0}]

# Create a virtual clock for the MAIN_CLOCK for use with IO timing
create_clock -name MAIN_CLOCK_virt -period [get_clock_info -period $MAIN_CLOCK]

# Set a loose/small output delay for LED PIOs to complete the I/O constraint requirement.
set_output_delay -source_latency_included -clock [get_clocks MAIN_CLOCK_virt] [expr {0.1 * [get_clock_info -period MAIN_CLOCK_virt]}] [get_ports {fpga_user_leds[*]}]
set_multicycle_path -from $MAIN_CLOCK -to [get_clocks MAIN_CLOCK_virt] -setup -end 3
set_multicycle_path -from $MAIN_CLOCK -to [get_clocks MAIN_CLOCK_virt] -hold -end 2

# Set a loose/small input delay for DIPSW and button PIOs to complete the I/O constraint requirement.
set_input_delay -source_latency_included -clock [get_clocks MAIN_CLOCK_virt] [expr {0.1 * [get_clock_info -period MAIN_CLOCK_virt]}] [get_ports {fpga_user_push_buttons[*]}]
set_input_delay -source_latency_included -clock [get_clocks MAIN_CLOCK_virt] [expr {0.1 * [get_clock_info -period MAIN_CLOCK_virt]}] [get_ports {fpga_user_switches[*]}]

# Set asynchronous clock groups between hps_internal_osc and system main clock.
set_clock_groups -asynchronous -group [get_clocks {hps_internal_osc}] -group $MAIN_CLOCK

# Set multicycle path for warm_reset_handshake signal
set_multicycle_path 2 -setup -from [get_registers {*|u_agilex_hps|intel_agilex_5_soc_inst|sm_hps|sundancemesa_hps_inst~intosc_clk.reg}] -to [get_registers {*|u_agilex_hps|intel_agilex_5_soc_inst|sm_hps|sundancemesa_hps_inst~intosc_clk.reg}]
set_multicycle_path 1 -hold -from [get_registers {*|u_agilex_hps|intel_agilex_5_soc_inst|sm_hps|sundancemesa_hps_inst~intosc_clk.reg}] -to [get_registers {*|u_agilex_hps|intel_agilex_5_soc_inst|sm_hps|sundancemesa_hps_inst~intosc_clk.reg}]

# Use -no_synchronizer for the following intra-clock false paths
set_false_path -no_synchronizer -from [get_registers {*|u_clocks_and_resets|clks_and_rsts|fpga_reset_n_sync|dreg[1]}] -to [get_registers {*u_fabric_subsys|rst_controller|alt_rst_sync_uq1|altera_reset_synchronizer_int_chain[1]}]
set_false_path -no_synchronizer -from [get_registers {*|u_fabric_subsys|rst_controller|r_sync_rst}] -to [get_registers {*u_fabric_subsys|u_niosv_subsys|rst_controller|alt_rst_sync_uq1|altera_reset_synchronizer_int_chain[1]}]
set_false_path -no_synchronizer -from [get_registers {*|u_shell_subsys|u_clocks_and_resets|clks_and_rsts|u_sys_pll|iopll_0|tennm_ph2_iopll~pll_ctrl_reg}] -to [get_registers {*|u_shell_subsys|u_clocks_and_resets|clks_and_rsts|fpga_reset_n_sync|dreg[0]}]
set_false_path -no_synchronizer -from [get_registers {*|u_shell_subsys|u_clocks_and_resets|clks_and_rsts|u_sys_pll|iopll_0|tennm_ph2_iopll~pll_ctrl_reg}] -to [get_registers {*|u_shell_subsys|u_clocks_and_resets|clks_and_rsts|fpga_reset_n_sync|dreg[1]}]

###############################################################################
# EMAC1 RGMII
#
# rgmii_timing.tcl creates the RGMII clocks, I/O delays and edge exceptions
# from the array below. API and equations: RGMII_TIMING_SDC.md. From a Timing
# Analyzer session after this SDC has been read:
#   rgmii::report emac1_rgmii
#
# PHY:    Marvell 88E1512, datasheet MV-S107146-U0 Rev. G, section 4.10.2
#   RX:   Table 174, PHY output skew with register 21_2.5 = 0 (RX delay off):
#         tskew min -0.5 ns, max +0.5 ns at the PHY pins. This is the same
#         pair as RGMII v2.0 section 3.3 Table 2 TskewT.
#   TX:   Table 173, PHY input timing with register 21_2.4 = 1 (TX delay on):
#         tsetup min -0.9 ns, thold min 2.7 ns at the PHY pins.
#   The tables give one set of numbers and do not split 10/100/1000. Only
#   1000 Mb/s is constrained; 10 and 100 are listed so their mux clocks are
#   exclusive with the 1000 Mb/s TX clocks.
# Mode:   RGMII internal delay off on RX, on at the PHY on TX. The Agilex 5
#         HPS EMAC and GMII-to-RGMII adapter do not delay the clock, so the
#         FPGA supplies the RX clock skew. The FPGA output delay chain cannot
#         reach the TX skew, so the PHY adds it. The devicetree overlay sets
#         phy-mode = "rgmii-txid", and the Marvell driver writes page 2
#         register 21 with bit 5 (RX delay) = 0 and bit 4 (TX delay) = 1.
#         There is no PHY register readback.
# RXC:    fpga_rgmii_rx_clk directly clocks both the RX DDIO capture
#         registers (converter rgmii_rx_clk_core) and the remaining RX
#         fabric logic (converter rgmii_rx_clk). The library creates
#         emac1_rx_1000 on that pin; it is the sole RX clock. The converter
#         associates the rising DDIO half with the rising-edge RGMII bit
#         (same_polarity_ddr).
# TXC:    ddr_gpio_inst forwards the HPS EMAC1 TX clock onto fpga_rgmii_tx_clk.
#         Its DDIO dataout pin is tx.clock_source_pin. The HPS boundary
#         clock emac1_phy_txclk_o_hio is the 1000 Mb/s launch clock.
# Board:  one flight-time slot per pin (board.<port>.delay_ns). No per-bit
#         extraction exists yet, so every data pin, the control pins and both
#         clock pins still carry the previous +/-0.02 ns budget. Replace each
#         pair with the extracted flight time when it arrives. RX clock skew
#         comes from INPUT_DELAY_CHAIN on fpga_rgmii_rx_clk in the QSF.
# Margin: none. jtag.sdc, read after this file, derives clock uncertainty.
#         No extra uncertainty is added here.
###############################################################################
set rgmii_timing_library [file join [file dirname [info script]] rgmii_timing.tcl]
source $rgmii_timing_library

array unset emac1_rgmii
array set emac1_rgmii {
    name                             emac1
    report_name                      {EMAC1 RGMII}
    constrain_speeds                 {1000}
    implementation.edge_relationship same_polarity_ddr

    rx.clock_port                    fpga_rgmii_rx_clk
    rx.data_ports                    {fpga_rgmii_rxd[0] fpga_rgmii_rxd[1] fpga_rgmii_rxd[2] fpga_rgmii_rxd[3]}
    rx.control_port                  fpga_rgmii_rx_ctl
    tx.clock_port                    fpga_rgmii_tx_clk
    tx.data_ports                    {fpga_rgmii_txd[0] fpga_rgmii_txd[1] fpga_rgmii_txd[2] fpga_rgmii_txd[3]}
    tx.control_port                  fpga_rgmii_tx_ctl
    tx.clock_source_pin              ddr_gpio_inst|gpio_0|core|i_loop[0].altera_gpio_bit_i|out_path.out_path_fr.fr_out_data_ddio|dataout

    tx.hps_clock.name                emac1_phy_txclk_o_hio
    tx.hps_clock.source_node         u_tsn_rgmii_hvio_top|u_shell_subsys|u_hps_subsys|u_agilex_hps|intel_agilex_5_soc_inst|sm_hps|sundancemesa_hps_inst~int_emac1_clk
    tx.hps_clock.target_register     u_tsn_rgmii_hvio_top|u_shell_subsys|u_hps_subsys|u_agilex_hps|intel_agilex_5_soc_inst|sm_hps|sundancemesa_hps_inst~int_emac1_clk.reg
    tx.hps_clock.master_clock        int_emac1_clk
    speed.1000.tx.launch_clock       emac1_phy_txclk_o_hio
    speed.100.tx.launch_clock        25M_2MUX1_0
    speed.10.tx.launch_clock         2_5M_2MUX1_0

    phy.rx.model                     tco
    phy.rx.tco_min_ns                -0.5
    phy.rx.tco_max_ns                0.5
    phy.tx.model                     setup_hold
    phy.tx.setup_ns                  -0.9
    phy.tx.hold_ns                   2.7

    board.fpga_rgmii_rxd[0].delay_ns {0.0 0.02}
    board.fpga_rgmii_rxd[1].delay_ns {0.0 0.02}
    board.fpga_rgmii_rxd[2].delay_ns {0.0 0.02}
    board.fpga_rgmii_rxd[3].delay_ns {0.0 0.02}
    board.fpga_rgmii_rx_ctl.delay_ns {0.0 0.02}
    board.fpga_rgmii_txd[0].delay_ns {0.0 0.02}
    board.fpga_rgmii_txd[1].delay_ns {0.0 0.02}
    board.fpga_rgmii_txd[2].delay_ns {0.0 0.02}
    board.fpga_rgmii_txd[3].delay_ns {0.0 0.02}
    board.fpga_rgmii_tx_ctl.delay_ns {0.0 0.02}
    board.fpga_rgmii_tx_clk.delay_ns {0.0 0.02}
    board.fpga_rgmii_rx_clk.delay_ns {0.0 0.02}
}

foreach emac1_speed $emac1_rgmii(constrain_speeds) {
    rgmii::constrain emac1_rgmii $emac1_speed
}

# The 10 and 100 Mb/s converter clocks are exclusive with the 1000 Mb/s TX
# clocks through the library. They are also exclusive with each other.
set_clock_groups -logically_exclusive \
    -group [get_clocks 2_5M_2MUX1_0] \
    -group [get_clocks 25M_2MUX1_0]

# Those mux clocks are not the PHY RX clock. Keep them asynchronous to the
# pin clock, which times both the capture and fabric RX logic.
set_clock_groups -asynchronous \
    -group [get_clocks {2_5M_2MUX1_0 25M_2MUX1_0}] \
    -group [get_clocks emac1_rx_1000]

# MDIO/MDC stays outside the RGMII library.
set_max_skew -to [get_ports "*emac1_md*"] 5
set_input_delay  -clock [get_clocks emac1_mdc_clk] -source_latency_included -max 20 [get_ports fpga_emac1_mdio]
set_input_delay  -clock [get_clocks emac1_mdc_clk] -source_latency_included -min 0  [get_ports fpga_emac1_mdio]

proc report_design_timing {} {
    rgmii::report emac1_rgmii
}