# rgmii_timing.tcl -- equation-based RGMII timing constraints and one
# reporting entry point for the Quartus Timing Analyzer. This library is
# standalone: it names no board, MAC instance or PHY part. Everything
# design-specific is supplied through one Tcl array per RGMII interface.
#
# Public interface (the only two exported procedures):
#
#   rgmii::constrain parameter_array speed_mbps
#   rgmii::report    parameter_array ?-speeds speed_list?
#
# Directions, used in every parameter key, panel and equation below:
#
#   RX   PHY -> FPGA   RXC, RXD[3:0], RX_CTL   the PHY drives, the FPGA captures
#   TX   FPGA -> PHY   TXC, TXD[3:0], TX_CTL   the FPGA drives, the PHY captures
#
# Sourcing this file only defines procedures and an empty registry. It does
# not create clocks, apply constraints, run reports or change assignments.
# Everything under ::rgmii::detail is internal. Units are ns throughout.
#
# Full documentation -- every accepted key, the equations in more depth and
# the report layout -- is in RGMII_TIMING_SDC.md next to this file.
#
# The set_input_delay and set_output_delay commands are the first procedure
# in this file: ::rgmii::detail::constrain_io, under the I/O DELAYS banner.
#
# ###########################################################################
# ##  I/O DELAYS -- ::rgmii::detail::constrain_io
# ##
# ##  Read this procedure first. It writes every RGMII set_input_delay and
# ##  set_output_delay. rgmii::constrain calls it after the clocks exist.
# ##  Pins that share one board interval share one command. A pin with its
# ##  own flight time gets its own command. Equations: RGMII_TIMING_SDC.md.
# ###########################################################################

namespace eval ::rgmii::detail {}

proc ::rgmii::detail::constrain_io {m} {
    set rx_ports [concat [dict get $m rx_ports data] [list [dict get $m rx_ports control]]]
    set tx_ports [concat [dict get $m tx_ports data] [list [dict get $m tx_ports control]]]
    set rxc_b [dict get $m board [dict get $m rx_ports clock] bounds]
    set txc_b [dict get $m board [dict get $m tx_ports clock] bounds]
    lassign $rxc_b rxc_min rxc_max
    lassign $txc_b txc_min txc_max
    set rx_ref [dict get $m rx reference_clock_name]
    set tx_fwd [dict get $m tx forward_clock]

    foreach group [bounds_groups $m $rx_ports] {
        lassign $group data_b ports
        lassign $data_b data_min data_max
        set pins [join $ports ", "]
        if {[dict get $m phy rx model] eq "tco"} {
            set tco_min [dict get $m phy rx values tco_min_ns]
            set tco_max [dict get $m phy rx values tco_max_ns]
            set r [eq_rx_tco $tco_min $tco_max $data_b $rxc_b]
            msg info [format "  input_delay -max %s = tco_max + PCB_data_max - PCB_clk_min = %.3f + %.3f - %.3f = %.3f ns" \
                $pins $tco_max $data_max $rxc_min [dict get $r max]]
            msg info [format "  input_delay -min %s = tco_min + PCB_data_min - PCB_clk_max = %.3f + %.3f - %.3f = %.3f ns" \
                $pins $tco_min $data_min $rxc_max [dict get $r min]]
        } else {
            set tsu [dict get $m phy rx values setup_ns]
            set thold [dict get $m phy rx values hold_ns]
            set half [dict get $m half]
            set r [eq_rx_setup_hold $tsu $thold $half $data_b $rxc_b]
            msg info [format "  input_delay -max %s = -tsu + PCB_data_max - PCB_clk_min = %.3f + %.3f - %.3f = %.3f ns" \
                $pins [expr {-$tsu}] $data_max $rxc_min [dict get $r max]]
            msg info [format "  input_delay -min %s = thold - half + PCB_data_min - PCB_clk_max = %.3f - %.3f + %.3f - %.3f = %.3f ns" \
                $pins $thold $half $data_min $rxc_max [dict get $r min]]
        }
        set input_max [dict get $r max]
        set input_min [dict get $r min]
        set_input_delay -clock [get_clocks $rx_ref] -source_latency_included  -max $input_max -add_delay [get_ports $ports]
        set_input_delay -clock [get_clocks $rx_ref] -source_latency_included  -min $input_min -add_delay [get_ports $ports]
        set_input_delay -clock [get_clocks $rx_ref] -source_latency_included  -clock_fall -max $input_max -add_delay [get_ports $ports]
        set_input_delay -clock [get_clocks $rx_ref] -source_latency_included  -clock_fall -min $input_min -add_delay [get_ports $ports]
    }

    set tsu   [dict get $m phy tx values setup_ns]
    set thold [dict get $m phy tx values hold_ns]
    foreach group [bounds_groups $m $tx_ports] {
        lassign $group data_b ports
        lassign $data_b data_min data_max
        set pins [join $ports ", "]
        set r [eq_tx_setup_hold $tsu $thold $data_b $txc_b]
        msg info [format "  output_delay -max %s = PCB_data_max + tsu - PCB_clk_min = %.3f + %.3f - %.3f = %.3f ns" \
            $pins $data_max $tsu $txc_min [dict get $r max]]
        msg info [format "  output_delay -min %s = PCB_data_min - thold - PCB_clk_max = %.3f - %.3f - %.3f = %.3f ns" \
            $pins $data_min $thold $txc_max [dict get $r min]]
        set output_max [dict get $r max]
        set output_min [dict get $r min]
        set_output_delay -clock [get_clocks $tx_fwd] -max $output_max -add_delay [get_ports $ports]
        set_output_delay -clock [get_clocks $tx_fwd] -min $output_min -add_delay [get_ports $ports]
        set_output_delay -clock [get_clocks $tx_fwd] -clock_fall -max $output_max -add_delay [get_ports $ports]
        set_output_delay -clock [get_clocks $tx_fwd] -clock_fall -min $output_min -add_delay [get_ports $ports]
    }
    # Footer: closes this interface's block in the log.
    msg info [string repeat "-" 80]
}

# ---------------------------------------------------------------------------
# Example: the parameter array for one interface
# ---------------------------------------------------------------------------
#
# Keep the provenance as a comment beside the array, not in it. The library
# rejects keys it does not use, so a mistyped or obsolete key is an error.
#
#   # PHY:    <vendor part>, <datasheet number and revision>
#   #   RX:   <table> -- clock-to-output (or setup/hold) at the PHY outputs.
#   #         If the datasheet has no table for the selected mode, use
#   #         RGMII v2.0 section 3.3, Table 2, TskewT (-500 ps min,
#   #         +500 ps max) as phy.rx.model tco.
#   #   TX:   <table> -- setup/hold at the PHY inputs
#   #   The tables must cover every speed you constrain.
#   # Mode:   <PHY delay mode the values assume>. The Agilex 5 HPS EMAC and
#   #         HPS GMII-to-RGMII Adapter do not insert RGMII delay. The PHY
#   #         can: phy-mode = "rgmii-txid" enables the PHY TX delay and leaves
#   #         RX delay off. Copy the datasheet table for that mode. The
#   #         devicetree must select it and must not override pad skew; any
#   #         other mode invalidates the values.
#   # Board:  <extracted flight times, or the planning assumption used>
#   # Margin: <additional uncertainty and its basis, or "none">
#   array set my_rgmii {
#       name                             my_mac0
#       constrain_speeds                 {1000}
#       implementation.edge_relationship same_polarity_ddr
#
#       rx.clock_port                    rgmii_rxc
#       rx.data_ports                    {rgmii_rxd[0] rgmii_rxd[1] rgmii_rxd[2] rgmii_rxd[3]}
#       rx.control_port                  rgmii_rx_ctl
#       # rx.capture_clock               u_rx_pll|iopll_0_outclk0  -- optional. Call
#       #   rgmii::constrain after the PLL SDC. The RX port must already carry that
#       #   PLL's reference clock (one clock, this speed's period, 50% duty); the
#       #   library adopts it and does not create <name>_rx_<speed>. The capture
#       #   clock must be a generated clock whose master chain reaches that port
#       #   clock. Exceptions, uncertainty.rx.*, and report checks target it.
#       tx.clock_port                    rgmii_txc
#       tx.data_ports                    {rgmii_txd[0] rgmii_txd[1] rgmii_txd[2] rgmii_txd[3]}
#       tx.control_port                  rgmii_tx_ctl
#       tx.clock_source_pin              {u_txc_ddio|dataout}
#       speed.1000.tx.launch_clock       tx_clk_125
#
#       phy.rx.model                     tco
#       phy.rx.tco_min_ns                -0.5
#       phy.rx.tco_max_ns                0.5
#       phy.tx.model                     setup_hold
#       phy.tx.setup_ns                  1.0
#       phy.tx.hold_ns                   0.8
#
#       board.delay_ns                   {0.45 0.55}
#   }
#   foreach s $my_rgmii(constrain_speeds) { rgmii::constrain my_rgmii $s }
#
# Copy the PHY values exactly as printed: the minimum setup and hold
# guarantees or the min/max clock-to-output (never the typical column),
# signed as printed. Do not convert
# them into SDC delays, subtract half periods or add multicycles; the
# library derives all of that. A missing value is an error; enter 0 only
# when the datasheet says 0.
#
# The values describe ONE PHY delay configuration. A direct setup/hold
# guarantee already includes the PHY's programmed internal delay, so that
# delay is never entered or subtracted again. If the devicetree, a strap or
# a driver selects a different mode, re-read the datasheet table for that
# mode before trusting any result.
#
# ---------------------------------------------------------------------------
# Reference planes
# ---------------------------------------------------------------------------
#
#   RX  set_input_delay is referenced to a virtual clock <name>_rx_ref_<s>
#       that is RXC at the PHY output pin. The physical clock <name>_rx_<s>
#       is created on the FPGA RXC port with the same waveform, so board RXC
#       flight time is an input-delay term and FPGA clock insertion from
#       the RXC port to the capture register is computed by Quartus.
#
#   TX  set_output_delay is referenced to <name>_tx_<s>, generated on the
#       FPGA TXC port from tx.clock_source_pin. Board TXC flight time is an
#       output-delay term; FPGA insertion from the launch clock to the TXC
#       port is computed by Quartus through the generated clock.
#
#   Source latency, clock insertion and uncertainty each appear once: no
#   -source_latency_included, insertion is propagated by Quartus, and any
#   uncertainty.<dir>.<check>_ns is added on top with -add.
#
#   Clocks are 50% duty at the nominal RGMII period (8, 40, 400 ns). The
#   PHY limits are referenced to each edge, so the I/O checks do not depend
#   on the duty cycle; duty and waveform parameters are rejected.
#
# ---------------------------------------------------------------------------
# Named equations
# ---------------------------------------------------------------------------
#
# T = period, H = T/2. PCB_data is the board flight time of the data or
# control pins named on that line. PCB_clk is the clock pin for that line:
# the RX clock pin on an input delay, the TX clock pin on an output delay.
# Each is a {min max}. The delay is attached to the reference edge e named in the
# SDC command (-clock_fall for e = fall); both edges get the same values.
#
#   RX-SETUP-HOLD   (phy.rx.model setup_hold; PHY guarantees data valid
#                    setup before and hold after every RXC edge)
#     input_max(e) = -setup + PCB_data_max - PCB_clk_min
#     input_min(e) =  hold - H + PCB_data_min - PCB_clk_max
#
#     input_min is attached to the edge that launches the NEXT bit, H
#     after the edge that captured the previous one, hence the -H.
#
#   RX-TCO          (phy.rx.model tco; PHY gives the data transition time
#                    after each RXC edge at its pins, edge-aligned)
#     input_max(e) = tco_max + PCB_data_max - PCB_clk_min
#     input_min(e) = tco_min + PCB_data_min - PCB_clk_max
#
#     The previous bit is captured H before the launching edge by the
#     retained opposite-edge hold check, so no -H term appears.
#
#   TX-SETUP-HOLD   (phy.tx.model setup_hold; PHY requires data stable
#                    setup before and hold after every TXC edge)
#     output_max(e) = PCB_data_max + setup - PCB_clk_min
#     output_min(e) = PCB_data_min - hold  - PCB_clk_max
#
#   ADJUST          (rgmii::report Recommended Settings)
#     d = change of data-path delay relative to the clock path, in ns.
#     d > 0 means data later or clock earlier. For each measured check,
#     setup' = setup - d and hold' = hold + d, so zero slack needs
#       max(-hold_i) <= d <= min(setup_i).
#
# Worked RX example, 1000 Mb/s, setup = hold = 1.2 ns, zero board skew.
# One character = 0.4 ns, column 0 = -4 ns.
#
#   RX at the PHY pins (virtual reference clock), ns
#
#   RXC   __________/---------\_________/
#   data  ====xxx=======xxx=======xxx====
#                ^     ^   ^     ^
#                     R         F
#         -4        0         4         8
#                -1.2  1.2 2.8   5.2
#
#   '=' data stable, 'x' data may change. R = rising capture, F = falling
#   capture; both capture registers are clocked by the RXC port clock.
#
#   Rising capture at 0:
#     setup  reference rise 0 -> capture rise 0 (relationship 0)
#            latest prior transition = 0 + input_max = -1.2
#     hold   reference fall 4 -> capture rise 0 (relationship -4)
#            earliest next transition = 4 + input_min = 4 + (1.2 - 4) = 1.2
#   Falling capture at 4: the same with edges swapped (2.8 and 5.2).
#   So input_max = -1.2 and input_min = -2.8 on both edges.
#
# Worked TX example, 1000 Mb/s, setup = hold = 0.8 ns, zero board skew:
#
#   TX at the PHY pins (forwarded TXC), ns
#
#   TXC   __________/---------\_________/
#   need  ===xxxxx=====xxxxx=====xxxxx===
#                 ^   ^     ^   ^
#                     R         F
#         -4        0         4         8
#   '^' = -0.8, +0.8, 3.2, 4.8: data stable 0.8 ns either side of each edge.
#     setup  launch rise 0 -> capture rise 0 (relationship 0): output_max = +0.8
#     hold   launch fall 4 -> capture rise 0 (relationship -4): output_min = -0.8
#
# 10/100 Mb/s: the PHY repeats each data nibble on both edges, but RX_CTL
# and TX_CTL carry different signals on each edge (DV, and DV xor ER), so
# every pin is checked on both edges at every speed. No relaxation.
#
# ---------------------------------------------------------------------------
# Edge relationship (implementation.edge_relationship same_polarity_ddr)
# ---------------------------------------------------------------------------
#
# The DDR register half that samples on the rising clock edge receives the
# bit the PHY (RX) or the launch clock (TX) associated with the rising
# reference edge, and likewise falling-to-falling:
#
#   reference/launch -> capture   setup                 hold
#   rise -> rise                  kept, multicycle 0    false path
#   fall -> fall                  kept, multicycle 0    false path
#   rise -> fall                  false path            kept
#   fall -> rise                  false path            kept
#
# Check this against your DDR register and converter RTL before trusting a
# result: getting it backward shifts every check by half a period and can
# still produce plausible-looking slack. rgmii::report verifies that each
# measured path has the expected launch edge, capture edge and relationship,
# and that the false-path pairs time no paths.
#
# ---------------------------------------------------------------------------
# Clock modes
# ---------------------------------------------------------------------------
#
# Each constrained speed gets its own RX port clock (create_clock -add), RX
# virtual reference and TX forwarded clock. When tx.hps_clock.* is given,
# the HPS boundary clock is created once and reused. Alternative speed modes
# are made logically exclusive with two-group set_clock_groups only, RX and
# TX separately, including the launch clocks of speeds that exist in the
# design but are not constrained in this context. RX and TX are not grouped
# with each other; internal clock-domain crossings belong to the design.
#
# ---------------------------------------------------------------------------
# Internal transfers (rgmii::report only)
# ---------------------------------------------------------------------------
#
# rgmii::report reads report_clock_transfers and keeps every clock pair in
# which the RX port clock or the TX launch clock of a reported speed launches
# or captures, except pairs involving the RX virtual reference or the
# forwarded TX clock (those are the I/O checks). Each pair is measured per
# corner with -from/-to restricted to non-port keepers, so only register
# paths are counted. Pairs cut by existing exceptions are listed as excluded
# (with get_clock_pair_info -false_path), and pairs Quartus times without a
# register path are listed as unresolved. Discovery adds no constraint and
# does not assume RX and TX are related. It cannot see transfers that do not
# touch those clocks, so internal coverage is never reported as complete.
#
# ---------------------------------------------------------------------------

namespace eval ::rgmii {
    namespace export constrain report
    variable library_version 2.0.0
    # Per-interface state: snapshot, constrained speeds, emitted groups.
    variable registry
    if {![info exists registry]} { set registry [dict create] }
    # Parameter-array name -> interface, for report calls made after a
    # procedure-scoped SDC evaluation has returned.
    variable array_index
    if {![info exists array_index]} { set array_index [dict create] }
    # Off by default. Set ::rgmii::debug to 1 to show messages that need no
    # action, such as a rebuilt netlist being treated as a fresh context.
    variable debug
    if {![info exists debug]} { set debug 0 }
}

namespace eval ::rgmii::detail {
    variable periods [dict create 1000 8.0 100 40.0 10 400.0]
    variable edge_relationships {same_polarity_ddr}
    variable model_fields [dict create \
        rx.setup_hold {setup_ns hold_ns} \
        rx.tco        {tco_min_ns tco_max_ns} \
        tx.setup_hold {setup_ns hold_ns}]
    variable fixed_keys {
        name report_name constrain_speeds
        implementation.edge_relationship
        rx.clock_port rx.data_ports rx.control_port rx.capture_clock
        tx.clock_port tx.data_ports tx.control_port tx.clock_source_pin
        tx.hps_clock.name tx.hps_clock.source_node tx.hps_clock.target_register tx.hps_clock.master_clock
        phy.rx.model phy.rx.setup_ns phy.rx.hold_ns phy.rx.tco_min_ns phy.rx.tco_max_ns
        phy.tx.model phy.tx.setup_ns phy.tx.hold_ns
        board.delay_ns
        uncertainty.rx.setup_ns uncertainty.rx.hold_ns uncertainty.tx.setup_ns uncertainty.tx.hold_ns
    }
    variable eps 1e-6
}

# ===========================================================================
# Messages and small utilities
# ===========================================================================

proc ::rgmii::detail::msg {type text} {
    if {$type eq "debug"} {
        if {![string is true -strict [set ::rgmii::debug]]} { return }
        # post_message accepts info, extra_info, warning, critical_warning
        # and error. There is no debug type.
        set type info
    }
    if {[llength [info commands ::post_message]]} {
        if {[catch {post_message -type $type "RGMII: $text"}]} {
            puts "RGMII $type: $text"
        }
    } else {
        puts "RGMII $type: $text"
    }
}

proc ::rgmii::detail::fail {text} {
    return -code error "rgmii: $text"
}

proc ::rgmii::detail::fmt {v {digits 3}} {
    if {$v eq "" || ![string is double -strict $v]} { return $v }
    return [format "%.${digits}f" $v]
}

proc ::rgmii::detail::q {s} {
    # Quote one word for building SDC command text that is evaluated later.
    return [list $s]
}

proc ::rgmii::detail::min_of {values} {
    set m ""
    foreach v $values { if {$v ne "" && ($m eq "" || $v < $m)} { set m $v } }
    return $m
}

proc ::rgmii::detail::max_of {values} {
    set m ""
    foreach v $values { if {$v ne "" && ($m eq "" || $v > $m)} { set m $v } }
    return $m
}

proc ::rgmii::detail::other_edge {e} { expr {$e eq "rise" ? "fall" : "rise"} }

proc ::rgmii::detail::issue {severity area text} {
    return [dict create severity $severity area $area text $text]
}

# ===========================================================================
# Parameter array capture (caller scope) and access
# ===========================================================================

# Resolve an array name in the scope `level` frames above this procedure.
# Supports global arrays, procedure locals and namespace variables (with or
# without a fully-qualified name). Returns "" when no array is visible.
proc ::rgmii::detail::capture_array {name level} {
    incr level
    upvar $level $name arr
    if {[array exists arr]} {
        return [dict create {*}[array get arr]]
    }
    set qualified ""
    catch {set qualified [uplevel $level [list namespace which -variable $name]]}
    if {$qualified ne "" && [array exists $qualified]} {
        return [dict create {*}[array get $qualified]]
    }
    if {[string match ::* $name] && [array exists $name]} {
        return [dict create {*}[array get $name]]
    }
    return ""
}

proc ::rgmii::detail::canonical {p} {
    set out {}
    foreach k [lsort [dict keys $p]] { lappend out $k [dict get $p $k] }
    return $out
}

proc ::rgmii::detail::req {p key} {
    if {![dict exists $p $key]} { fail "missing required parameter '$key'" }
    return [dict get $p $key]
}

proc ::rgmii::detail::opt {p key {default ""}} {
    if {[dict exists $p $key]} { return [dict get $p $key] }
    return $default
}

proc ::rgmii::detail::check_num {key v {constraint ""}} {
    if {![string is double -strict $v]} { fail "parameter '$key' must be a number in ns, got '$v'" }
    if {$constraint eq "nonneg" && $v < 0} { fail "parameter '$key' must be non-negative, got $v" }
    return $v
}

proc ::rgmii::detail::req_num {p key {constraint ""}} {
    return [check_num $key [req $p $key] $constraint]
}

proc ::rgmii::detail::check_bounds {key v {constraint ""}} {
    if {[llength $v] != 2} { fail "parameter '$key' must be a {min max} pair, got '$v'" }
    lassign $v lo hi
    check_num $key $lo $constraint
    check_num $key $hi $constraint
    if {$lo > $hi} { fail "parameter '$key' has min $lo greater than max $hi" }
    return [list $lo $hi]
}

# Every key must be one the library reads; anything else is rejected so
# that a typo, an obsolete key or provenance text cannot be silently ignored.
proc ::rgmii::detail::check_keys {p} {
    variable fixed_keys
    set ports {}
    foreach k {rx.clock_port rx.data_ports rx.control_port tx.clock_port tx.data_ports tx.control_port} {
        if {[dict exists $p $k]} { lappend ports {*}[dict get $p $k] }
    }
    set unknown {}
    foreach key [lsort [dict keys $p]] {
        if {[lsearch -exact $fixed_keys $key] >= 0} { continue }
        if {[regexp {^speed\.(10|100|1000)\.tx\.launch_clock$} $key]} { continue }
        if {[regexp {^board\.(.+)\.delay_ns$} $key -> port] && [lsearch -exact $ports $port] >= 0} { continue }
        if {[regexp -nocase {duty|waveform} $key]} {
            fail "parameter '$key' is not supported: the clocks this library creates are 50% duty at the nominal period, and the PHY setup/hold limits are referenced to each edge, so the RGMII I/O checks do not depend on duty cycle. Constrain any duty-cycle effect on half-cycle internal transfers in the design SDC"
        }
        if {$key eq "implementation.internal_paths"} {
            fail "parameter '$key' is not used: rgmii::report discovers the internal transfers of the interface clocks from the timing netlist. Keep design-specific CDC constraints in the design SDC"
        }
        if {[regexp -nocase {period} $key]} {
            fail "parameter '$key' is not supported: the period is fixed by the RGMII speed (1000: 8 ns, 100: 40 ns, 10: 400 ns)"
        }
        lappend unknown $key
    }
    if {[llength $unknown]} {
        fail "unknown parameter(s): [join $unknown {, }]. Record the PHY part, datasheet tables, PHY delay mode, board basis and margin basis as a comment beside the array; see RGMII_TIMING_SDC.md for the accepted keys"
    }
}

# ===========================================================================
# Pure equations (no Quartus calls; inputs passed explicitly)
# ===========================================================================

# RX-SETUP-HOLD
proc ::rgmii::detail::eq_rx_setup_hold {setup hold half data_b clk_b} {
    lassign $data_b dmin dmax
    lassign $clk_b cmin cmax
    return [dict create max [expr {-$setup + $dmax - $cmin}] min [expr {$hold - $half + $dmin - $cmax}]]
}

# RX-TCO
proc ::rgmii::detail::eq_rx_tco {tco_min tco_max data_b clk_b} {
    lassign $data_b dmin dmax
    lassign $clk_b cmin cmax
    return [dict create max [expr {$tco_max + $dmax - $cmin}] min [expr {$tco_min + $dmin - $cmax}]]
}

# TX-SETUP-HOLD
proc ::rgmii::detail::eq_tx_setup_hold {setup hold data_b clk_b} {
    lassign $data_b dmin dmax
    lassign $clk_b cmin cmax
    return [dict create max [expr {$dmax + $setup - $cmin}] min [expr {$dmin - $hold - $cmax}]]
}

# ADJUST: feasible change d of data delay relative to clock delay.
# Each check is {check setup|hold slack <ns or ""> id <text>}.
proc ::rgmii::detail::eq_adjust_interval {checks} {
    set lo "" ; set lo_id ""
    set hi "" ; set hi_id ""
    set complete [expr {[llength $checks] > 0}]
    set kinds {}
    foreach c $checks {
        set sl [dict get $c slack]
        if {$sl eq ""} { set complete 0; continue }
        lappend kinds [dict get $c check]
        if {[dict get $c check] eq "setup"} {
            if {$hi eq "" || $sl < $hi} { set hi $sl; set hi_id [dict get $c id] }
        } else {
            set b [expr {-$sl}]
            if {$lo eq "" || $b > $lo} { set lo $b; set lo_id [dict get $c id] }
        }
    }
    if {[lsearch -exact $kinds setup] < 0 || [lsearch -exact $kinds hold] < 0} { set complete 0 }
    set empty [expr {$lo ne "" && $hi ne "" && $lo > $hi}]
    return [dict create min $lo max $hi empty $empty complete $complete limiting_min $lo_id limiting_max $hi_id]
}

# ===========================================================================
# Model construction and validation (pure)
# ===========================================================================

proc ::rgmii::detail::check_ports {p dir} {
    set ck [req $p "$dir.clock_port"]
    set data [req $p "$dir.data_ports"]
    set ctl [req $p "$dir.control_port"]
    if {[llength $ck] != 1} { fail "$dir.clock_port must name exactly one port" }
    if {[llength $data] != 4} { fail "$dir.data_ports must list four ports in bit order, got [llength $data]" }
    if {[llength $ctl] != 1} { fail "$dir.control_port must name exactly one port" }
    return [dict create clock [lindex $ck 0] data $data control [lindex $ctl 0]]
}

proc ::rgmii::detail::all_ports {m dir} {
    return [concat [list [dict get $m ${dir}_ports clock]] [dict get $m ${dir}_ports data] [list [dict get $m ${dir}_ports control]]]
}

proc ::rgmii::detail::one_word {p key} {
    set v [req $p $key]
    if {[llength $v] != 1 || $v eq ""} { fail "parameter '$key' must be one name or pattern, got '$v'" }
    return [lindex $v 0]
}

# Build the complete, validated per-speed model from a parameter snapshot.
proc ::rgmii::detail::build_model {p s} {
    variable periods
    variable edge_relationships
    variable model_fields

    check_keys $p
    set m [dict create speed $s]
    set name [req $p name]
    if {![regexp {^[A-Za-z][A-Za-z0-9_]*$} $name]} {
        fail "name '$name' must be an identifier (letter followed by letters, digits or _)"
    }
    dict set m name $name
    dict set m report_name [opt $p report_name "$name RGMII"]

    # Speeds: the design runs at every speed that has a TX launch clock.
    set design_speeds {}
    foreach x {1000 100 10} {
        if {[dict exists $p speed.$x.tx.launch_clock]} { lappend design_speeds $x }
    }
    if {![llength $design_speeds]} {
        fail "no speed.<speed>.tx.launch_clock given; supply one for each speed the interface runs at (1000, 100, 10)"
    }
    set cs [req $p constrain_speeds]
    if {![llength $cs]} { fail "constrain_speeds must list at least one speed" }
    foreach x $cs {
        if {[lsearch -exact $design_speeds $x] < 0} {
            fail "constrain_speeds entry '$x' has no speed.$x.tx.launch_clock (design speeds: $design_speeds)"
        }
    }
    if {[lsearch -exact $design_speeds $s] < 0} {
        fail "speed '$s' is not one of the design speeds {$design_speeds} for interface $name"
    }
    dict set m speeds $design_speeds
    dict set m constrain_speeds $cs
    set T [dict get $periods $s]
    dict set m period $T
    dict set m half [expr {$T / 2.0}]

    set er [req $p implementation.edge_relationship]
    if {[lsearch -exact $edge_relationships $er] < 0} {
        fail "implementation.edge_relationship '$er' is not supported (supported: $edge_relationships)"
    }
    dict set m edge_relationship $er

    # Ports
    dict set m rx_ports [check_ports $p rx]
    dict set m tx_ports [check_ports $p tx]
    set every [concat [all_ports $m rx] [all_ports $m tx]]
    if {[llength [lsort -unique $every]] != [llength $every]} {
        fail "RX and TX ports must be twelve distinct ports, got {$every}"
    }
    foreach port $every {
        if {[regexp -nocase {mdio|mdc} $port]} {
            fail "port '$port' looks like a management (MDIO/MDC) port; constrain MDIO separately"
        }
    }

    # PHY timing, shared by every pin, both edges and every speed.
    foreach dir {rx tx} {
        set model [req $p phy.$dir.model]
        set models {}
        foreach k [dict keys $model_fields $dir.*] { lappend models [lindex [split $k .] 1] }
        if {[lsearch -exact $models $model] < 0} {
            fail "phy.$dir.model '$model' is not supported (supported: $models)"
        }
        set fields [dict get $model_fields $dir.$model]
        foreach k [dict keys $model_fields $dir.*] {
            foreach f [dict get $model_fields $k] {
                if {[lsearch -exact $fields $f] < 0 && [dict exists $p phy.$dir.$f]} {
                    fail "phy.$dir.$f does not apply to phy.$dir.model $model (that model reads: [join [lmap x $fields {expr {"phy.$dir.$x"}}] {, }])"
                }
            }
        }
        set vals [dict create]
        foreach f $fields { dict set vals $f [req_num $p phy.$dir.$f] }
        dict set m phy $dir [dict create model $model values $vals]
    }
    if {[dict get $m phy rx model] eq "tco"} {
        if {[dict get $m phy rx values tco_min_ns] > [dict get $m phy rx values tco_max_ns]} {
            fail "phy.rx.tco_min_ns is greater than phy.rx.tco_max_ns"
        }
    }

    # Board flight time per pin: a shared default and per-pin overrides.
    set default ""
    if {[dict exists $p board.delay_ns]} { set default [check_bounds board.delay_ns [dict get $p board.delay_ns] nonneg] }
    set board [dict create]
    foreach port $every {
        set k "board.$port.delay_ns"
        if {[dict exists $p $k]} {
            dict set board $port [dict create bounds [check_bounds $k [dict get $p $k] nonneg] key $k]
        } elseif {$default ne ""} {
            dict set board $port [dict create bounds $default key board.delay_ns]
        } else {
            fail "missing board delay for '$port': supply board.delay_ns (all pins) or $k"
        }
    }
    dict set m board $board

    # Additional uncertainty, added on top of what Quartus derives.
    foreach dir {rx tx} {
        foreach chk {setup hold} {
            dict set m uncertainty $dir $chk [check_num uncertainty.$dir.${chk}_ns [opt $p uncertainty.$dir.${chk}_ns 0.0] nonneg]
        }
    }

    # TX clocks
    set hk {name source_node target_register master_clock}
    set have [lmap k $hk {dict exists $p tx.hps_clock.$k}]
    set hps {}
    if {[lsearch -exact $have 1] >= 0} {
        if {[lsearch -exact $have 0] >= 0} {
            fail "tx.hps_clock.* must be given completely ([join [lmap k $hk {expr {"tx.hps_clock.$k"}}] {, }]) or not at all"
        }
        foreach k $hk { dict set hps $k [one_word $p tx.hps_clock.$k] }
    }
    dict set m hps $hps
    dict set m tx clock_source_pin [one_word $p tx.clock_source_pin]
    dict set m tx launch_clock [one_word $p speed.$s.tx.launch_clock]
    set alts [dict create]
    foreach x $design_speeds {
        if {$x != $s} { dict set alts $x [one_word $p speed.$x.tx.launch_clock] }
    }
    dict set m tx alternate_launch $alts

    dict set m rx clock_name "${name}_rx_$s"
    dict set m rx reference_clock_name "${name}_rx_ref_$s"
    set rxcap_pat [opt $p rx.capture_clock ""]
    if {$rxcap_pat ne "" && [llength $rxcap_pat] != 1} {
        fail "rx.capture_clock must be one clock name or pattern, got '$rxcap_pat'"
    }
    dict set m rx capture_clock_pattern $rxcap_pat
    dict set m tx forward_clock "${name}_tx_$s"
    if {$hps ne ""} {
        foreach x {1000 100 10} {
            if {[dict get $hps name] in [list ${name}_rx_$x ${name}_rx_ref_$x ${name}_tx_$x]} {
                fail "tx.hps_clock.name '[dict get $hps name]' collides with a clock name this library creates"
            }
        }
    }

    # I/O delays, both edges of every pin.
    set H [dict get $m half]
    set rxclk_b [dict get $board [dict get $m rx_ports clock] bounds]
    set txclk_b [dict get $board [dict get $m tx_ports clock] bounds]
    set rxv [dict get $m phy rx values]
    set txv [dict get $m phy tx values]
    set iod {}
    foreach {dir class ports} [list rx data [dict get $m rx_ports data] rx control [list [dict get $m rx_ports control]] \
                                    tx data [dict get $m tx_ports data] tx control [list [dict get $m tx_ports control]]] {
        foreach port $ports {
            set db [dict get $board $port bounds]
            foreach e {rise fall} {
                if {$dir eq "tx"} {
                    set r [eq_tx_setup_hold [dict get $txv setup_ns] [dict get $txv hold_ns] $db $txclk_b]
                    dict set r equation TX-SETUP-HOLD
                    dict set r reference_clock [dict get $m tx forward_clock]
                } elseif {[dict get $m phy rx model] eq "setup_hold"} {
                    set r [eq_rx_setup_hold [dict get $rxv setup_ns] [dict get $rxv hold_ns] $H $db $rxclk_b]
                    dict set r equation RX-SETUP-HOLD
                    dict set r reference_clock [dict get $m rx reference_clock_name]
                } else {
                    set r [eq_rx_tco [dict get $rxv tco_min_ns] [dict get $rxv tco_max_ns] $db $rxclk_b]
                    dict set r equation RX-TCO
                    dict set r reference_clock [dict get $m rx reference_clock_name]
                }
                dict set r direction $dir
                dict set r class $class
                dict set r port $port
                dict set r edge $e
                lappend iod $r
            }
        }
    }
    dict set m io_delays $iod

    return $m
}

# The I/O delay record for one pin and reference edge.
proc ::rgmii::detail::io_delay {m dir port edge} {
    foreach d [dict get $m io_delays] {
        if {[dict get $d direction] eq $dir && [dict get $d port] eq $port && [dict get $d edge] eq $edge} { return $d }
    }
    return {}
}

# What rgmii::constrain requested for one check, in the terms a Quartus
# path reports: launch/capture edge, relationship and external delay.
proc ::rgmii::detail::expected_check {m dir port cap chk {rx_capture ""}} {
    set launch [expr {$chk eq "setup" ? $cap : [other_edge $cap]}]
    # RX delays hang on the launching reference edge, TX delays on the
    # capturing forwarded-clock edge.
    set d [io_delay $m $dir $port [expr {$dir eq "rx" ? $launch : $cap}]]
    set v [dict get $d [expr {$chk eq "setup" ? "max" : "min"}]]
    if {$dir eq "rx"} {
        set from [dict get $m rx reference_clock_name]
        # The real capturing clock when rx.capture_clock names a generated
        # clock downstream of the RX port clock (e.g. a PLL output); the
        # port clock itself otherwise.
        set to [expr {$rx_capture ne "" ? $rx_capture : [dict get $m rx clock_name]}]
        set ext $v
    } else {
        set from [dict get $m tx launch_clock]
        set to [dict get $m tx forward_clock]
        set ext [expr {-$v}]
    }
    return [dict create launch_edge $launch capture_edge $cap from_clock $from to_clock $to \
        relationship [expr {$chk eq "setup" ? 0.0 : -[dict get $m half]}] external $ext sdc_value $v]
}

# Compare one measured path with what was requested. Returns the problems.
proc ::rgmii::detail::verify_path {exp pth dir} {
    variable eps
    set out {}
    foreach f {from_clock to_clock} {
        if {[dict get $pth $f] ne [dict get $exp $f]} {
            lappend out "$f [dict get $pth $f], expected [dict get $exp $f]"
        }
    }
    foreach f {launch_edge capture_edge} {
        if {[dict get $pth $f] ne [dict get $exp $f]} {
            lappend out "[string map {_ { }} $f] [dict get $pth $f], expected [dict get $exp $f] (edge exception not in effect)"
        }
    }
    set rel [expr {[dict get $pth latch_time] - [dict get $pth launch_time]}]
    if {abs($rel - [dict get $exp relationship]) > $eps} {
        lappend out "relationship [fmt $rel] ns, expected [fmt [dict get $exp relationship]] ns (multicycle/false-path exceptions not in effect)"
    }
    set term [expr {$dir eq "rx" ? "external_input" : "external_output"}]
    set ext [dict get $pth terms $term]
    if {abs($ext - [dict get $exp external]) > 0.0015} {
        lappend out "effective external delay [fmt $ext 4] ns, expected [fmt [dict get $exp external] 4] ns"
    }
    return $out
}

# Internal transfer discovery from report_clock_transfers rows.
#
# Each row is {from to RR FR RF FF classification ...}; a pair can appear
# in several rows, one per classification. A transfer is internal when one
# side is an interface clock that captures or launches at a register (the RX
# port clock, the TX launch clock) and neither side is a clock that only
# references I/O delays (the RX virtual reference, the forwarded TX clock).
# Returns one record per clock pair with, per check, the path counts Quartus
# times, the counts it ignores and the edge cells it cuts.
proc ::rgmii::detail::discover_transfers {rows_by_check own io_only} {
    set out [dict create]
    dict for {chk rows} $rows_by_check {
        foreach r $rows {
            lassign $r from to rr fr rf ff cls
            if {[lsearch -exact $own $from] < 0 && [lsearch -exact $own $to] < 0} { continue }
            if {[lsearch -exact $io_only $from] >= 0 || [lsearch -exact $io_only $to] >= 0} { continue }
            set k [list $from $to]
            if {![dict exists $out $k]} {
                dict set out $k [dict create from $from to $to \
                    kind [expr {$from eq $to ? "intra-clock" : "inter-clock"}] \
                    setup [dict create timed 0 ignored 0 cut {} classes {}] \
                    hold [dict create timed 0 ignored 0 cut {} classes {}]]
            }
            set c [dict get $out $k $chk]
            set ignored [string match -nocase "Ignored*" $cls]
            foreach edge {RR FR RF FF} v [list $rr $fr $rf $ff] {
                set v [string trim $v]
                if {[string is integer -strict $v]} {
                    dict incr c [expr {$ignored ? "ignored" : "timed"}] $v
                } elseif {[string match -nocase "*false path*" $v] && [lsearch -exact [dict get $c cut] $edge] < 0} {
                    dict lappend c cut $edge
                }
            }
            if {$cls ne "" && [lsearch -exact [dict get $c classes] $cls] < 0} { dict lappend c classes $cls }
            dict set out $k $chk $c
        }
    }
    set list {}
    set labels {}
    dict for {k t} $out {
        set lbl "[lindex [split [dict get $t from] |] end] -> [lindex [split [dict get $t to] |] end]"
        set base $lbl
        set n 1
        while {[lsearch -exact $labels $lbl] >= 0} { incr n; set lbl "$base ($n)" }
        lappend labels $lbl
        dict set t label $lbl
        foreach chk {setup hold} {
            set c [dict get $t $chk]
            dict set c status [expr {[dict get $c timed] > 0 ? "timed" : ([dict get $c ignored] > 0 || [llength [dict get $c cut]] ? "excluded" : "none")}]
            dict set t $chk $c
        }
        lappend list $t
    }
    return $list
}

# Overall verdict and coverage. External checks are the expected RGMII
# I/O set; internal records are the discovered transfers, each with status
# measured, excluded (cut by an existing exception) or unresolved (Quartus
# counts timed paths but no register-to-register path was returned).
# Any measured negative slack is a FAIL. Missing external checks or a
# critical issue prevent PASS. Internal coverage is never claimed complete:
# only transfers of the interface clocks are discovered.
proc ::rgmii::detail::summarize {checks internal issues} {
    set n_expected [llength $checks]
    set n_measured 0
    set worst_ext ""
    foreach c $checks {
        if {[dict get $c status] eq "measured"} {
            incr n_measured
            set worst_ext [min_of [list $worst_ext [dict get $c path slack]]]
        }
    }
    set worst_int ""
    set int_count [dict create measured 0 excluded 0 unresolved 0]
    set transfers {}
    foreach r $internal {
        dict incr int_count [dict get $r status]
        if {[lsearch -exact $transfers [dict get $r transfer]] < 0} { lappend transfers [dict get $r transfer] }
        if {[dict get $r status] eq "measured"} {
            set worst_int [min_of [list $worst_int [dict get $r path slack]]]
        }
    }
    set n_crit 0
    foreach i $issues { if {[dict get $i severity] eq "critical"} { incr n_crit } }
    set n_absent [expr {$n_expected - $n_measured}]
    set ext_complete [expr {$n_expected > 0 && $n_absent == 0 && $n_crit == 0}]
    set worst [min_of [list $worst_ext $worst_int]]
    set i_meas [dict get $int_count measured]
    set i_excl [dict get $int_count excluded]
    set i_unres [dict get $int_count unresolved]
    if {$worst ne "" && $worst < 0} {
        set verdict [expr {$ext_complete ? "FAIL" : "FAIL (coverage incomplete)"}]
    } elseif {!$ext_complete} {
        set verdict INCOMPLETE
    } elseif {$i_meas == 0} {
        set verdict "PASS (external only)"
    } elseif {$i_unres > 0} {
        set verdict "PASS (internal coverage partial)"
    } else {
        set verdict PASS
    }
    set ext_text "[expr {$ext_complete ? {complete} : {incomplete}}]: $n_measured/$n_expected RGMII I/O checks measured and verified; $n_crit critical issues"
    if {![llength $transfers]} {
        set int_text "none discovered: no internal transfer of the interface clocks was found, so internal timing is not covered"
    } else {
        set int_text "discovered only, completeness not established: [llength $transfers] clock transfers; $i_meas checks measured, $i_excl excluded by existing exceptions (not timed, not evidence of passing), $i_unres unresolved (timed by Quartus but no register path returned)"
    }
    return [dict create verdict $verdict complete $ext_complete external_complete $ext_complete worst $worst \
        worst_external $worst_ext worst_internal $worst_int expected $n_expected measured $n_measured absent $n_absent \
        critical $n_crit internal_transfers [llength $transfers] internal_measured $i_meas internal_excluded $i_excl \
        internal_unresolved $i_unres external_coverage $ext_text internal_coverage $int_text]
}

# ===========================================================================
# Quartus object resolution
# ===========================================================================

proc ::rgmii::detail::find {kind pattern key} {
    switch -- $kind {
        port     { set c [get_ports -nowarn $pattern] }
        pin      { set c [get_pins -nowarn $pattern] }
        node     { set c [get_nodes -nowarn $pattern] }
        register { set c [get_registers -nowarn $pattern] }
        keeper   { set c [get_keepers -nowarn $pattern] }
        clock    { set c [get_clocks -nowarn $pattern] }
    }
    set n [get_collection_size $c]
    if {$n != 1} { fail "$key: $kind '$pattern' matched $n objects; exactly one required" }
    set names {}
    foreach_in_collection o $c {
        lappend names [expr {$kind eq "clock" ? [get_clock_info -name $o] : [get_object_info -name $o]}]
    }
    return [lindex $names 0]
}

proc ::rgmii::detail::clock_exists {name} {
    expr {[get_collection_size [get_clocks -nowarn $name]] > 0}
}

proc ::rgmii::detail::clock_targets {name} {
    set out {}
    foreach_in_collection c [get_clocks -nowarn $name] {
        foreach_in_collection t [get_clock_info -targets $c] { lappend out [get_object_info -name $t] }
    }
    return $out
}

proc ::rgmii::detail::clocks_on_target {target_name} {
    set out {}
    foreach_in_collection c [all_clocks] {
        foreach_in_collection t [get_clock_info -targets $c] {
            if {[get_object_info -name $t] eq $target_name} {
                lappend out [get_clock_info -name $c]
                break
            }
        }
    }
    return $out
}

# name, then each master, stopping at a base clock or a cycle.
proc ::rgmii::detail::master_chain {name} {
    set chain {}
    set seen {}
    set n $name
    while {$n ne ""} {
        if {[lsearch -exact $seen $n] >= 0} { break }
        lappend seen $n
        lappend chain $n
        set d [clock_desc $n]
        if {$d eq "" || [dict get $d master] eq ""} { break }
        set n [dict get $d master]
    }
    return $chain
}

proc ::rgmii::detail::clock_desc {name} {
    set c [get_clocks -nowarn $name]
    if {[get_collection_size $c] == 0} { return {} }
    set d [dict create name $name count [get_collection_size $c]]
    foreach_in_collection k $c {
        dict set d period [get_clock_info -period $k]
        dict set d waveform [get_clock_info -waveform $k]
        dict set d type [get_clock_info -type $k]
        dict set d master [expr {[dict get $d type] eq "generated" ? [get_clock_info -master_clock $k] : ""}]
    }
    dict set d targets [clock_targets $name]
    return $d
}

# ===========================================================================
# Constraint emission
# ===========================================================================

proc ::rgmii::detail::emit {logvar cmd} {
    upvar 1 $logvar log
    lappend log $cmd
    uplevel #0 $cmd
}

proc ::rgmii::detail::pair_key {a b} {
    return [join [lsort [list $a $b]] "\x1f"]
}

# Two-group logical exclusivity, emitting only pairs not yet covered.
proc ::rgmii::detail::exclude_groups {iface groupA groupB logvar} {
    upvar 1 $logvar log
    variable ::rgmii::registry
    set A {}
    foreach c $groupA { if {[clock_exists $c]} { lappend A $c } }
    set B {}
    foreach c $groupB { if {[clock_exists $c]} { lappend B $c } }
    if {![llength $A] || ![llength $B]} { return {} }
    set covered [dict get $registry $iface pairs]
    set newB {}
    foreach b $B {
        foreach a $A {
            if {$a ne $b && ![dict exists $covered [pair_key $a $b]]} { lappend newB $b; break }
        }
    }
    set newA {}
    foreach a $A {
        foreach b $newB {
            if {$a ne $b && ![dict exists $covered [pair_key $a $b]]} { lappend newA $a; break }
        }
    }
    if {![llength $newA] || ![llength $newB]} { return {} }
    emit log "set_clock_groups -logically_exclusive -group \[get_clocks [q $newA]\] -group \[get_clocks [q $newB]\]"
    foreach a $newA { foreach b $newB { dict set covered [pair_key $a $b] 1 } }
    dict set registry $iface pairs $covered
    return [list $newA $newB]
}

proc ::rgmii::detail::registry_entry {iface} {
    variable ::rgmii::registry
    if {![dict exists $registry $iface]} {
        dict set registry $iface [dict create snapshot "" speeds [dict create] hps "" pairs [dict create] \
            rx_modes [dict create] tx_modes [dict create] arrays {}]
    }
    return [dict get $registry $iface]
}

# A new timing context (reset_design, fresh netlist) removes our clocks but
# not this registry. Drop stale entries so constraints are re-applied.
proc ::rgmii::detail::refresh_registry {iface} {
    variable ::rgmii::registry
    if {![dict exists $registry $iface]} { return }
    set stale 0
    dict for {s res} [dict get $registry $iface speeds] {
        if {![clock_exists [dict get $res clocks rx_physical]]} { set stale 1 }
    }
    if {$stale} {
        msg debug "interface $iface: registered clocks are absent; treating this as a fresh timing context"
        dict unset registry $iface
    }
}

# Same-polarity DDR edge exceptions between a reference/launch clock and
# the clock that captures it (see the edge matrix in the header).
proc ::rgmii::detail::edge_exceptions {from to logvar} {
    upvar 1 $logvar log
    set f "\[get_clocks [q $from]\]"
    set t "\[get_clocks [q $to]\]"
    emit log "set_multicycle_path -setup -end -rise_from $f -rise_to $t 0"
    emit log "set_multicycle_path -setup -end -fall_from $f -fall_to $t 0"
    emit log "set_false_path -setup -rise_from $f -fall_to $t"
    emit log "set_false_path -setup -fall_from $f -rise_to $t"
    emit log "set_false_path -hold -rise_from $f -rise_to $t"
    emit log "set_false_path -hold -fall_from $f -fall_to $t"
}

# Pins that share one {min max} board interval. Each group gets its own
# set_input_delay or set_output_delay pair, so a per-bit extraction is applied
# to that bit and identical bits stay on one command.
proc ::rgmii::detail::bounds_groups {m ports} {
    set order {}
    set members [dict create]
    foreach port $ports {
        set b [dict get $m board $port bounds]
        if {![dict exists $members $b]} {
            lappend order $b
            dict set members $b [list]
        }
        dict lappend members $b $port
    }
    set groups {}
    foreach b $order {
        lappend groups [list $b [dict get $members $b]]
    }
    return $groups
}

# "0.000 to 0.020 ns" when every pin shares one interval, otherwise "per pin".
proc ::rgmii::detail::pcb_text {m ports} {
    set groups [bounds_groups $m $ports]
    if {[llength $groups] != 1} {
        return "per pin"
    }
    lassign [lindex [lindex $groups 0] 0] bmin bmax
    return [format "%.3f to %.3f ns" $bmin $bmax]
}

# First thing constrain prints for an interface. A second interface prints
# its own block under its own name.
proc ::rgmii::detail::interface_header {m} {
    set name [dict get $m name]
    set speed [dict get $m speed]
    set rx_ports [concat [dict get $m rx_ports data] [list [dict get $m rx_ports control]]]
    set tx_ports [concat [dict get $m tx_ports data] [list [dict get $m tx_ports control]]]
    lassign [dict get $m board [dict get $m rx_ports clock] bounds] rxc_min rxc_max
    lassign [dict get $m board [dict get $m tx_ports clock] bounds] txc_min txc_max
    msg info [format "---- $name $speed Mb/s, period %.3f ns ----" [dict get $m period]]
    if {[dict get $m phy rx model] eq "tco"} {
        set tco_min [dict get $m phy rx values tco_min_ns]
        set tco_max [dict get $m phy rx values tco_max_ns]
        msg info [format "  RX tco %.3f to %.3f ns; PCB data %s; PCB RXC %.3f to %.3f ns" \
            $tco_min $tco_max [pcb_text $m $rx_ports] $rxc_min $rxc_max]
    } else {
        set tsu [dict get $m phy rx values setup_ns]
        set thold [dict get $m phy rx values hold_ns]
        msg info [format "  RX tsu %.3f ns, thold %.3f ns; PCB data %s; PCB RXC %.3f to %.3f ns" \
            $tsu $thold [pcb_text $m $rx_ports] $rxc_min $rxc_max]
    }
    set tsu [dict get $m phy tx values setup_ns]
    set thold [dict get $m phy tx values hold_ns]
    msg info [format "  TX tsu %.3f ns, thold %.3f ns; PCB data %s; PCB TXC %.3f to %.3f ns" \
        $tsu $thold [pcb_text $m $tx_ports] $txc_min $txc_max]
}

proc ::rgmii::detail::apply_speed {m logvar} {
    upvar 1 $logvar log
    variable ::rgmii::registry
    variable eps
    set iface [dict get $m name]
    set s [dict get $m speed]
    set T [dict get $m period]
    set issues {}

    # --- object checks before any constraint is emitted -----------------------
    foreach port [concat [all_ports $m rx] [all_ports $m tx]] { find port $port "RGMII port" }
    set src_pin [find pin [dict get $m tx clock_source_pin] tx.clock_source_pin]
    set rxport [dict get $m rx_ports clock]
    set txport [dict get $m tx_ports clock]
    set rxclk [dict get $m rx clock_name]
    set rxref [dict get $m rx reference_clock_name]
    set fwd [dict get $m tx forward_clock]
    # rx.capture_clock means the PLL (or other) SDC has already run and owns
    # the RX pin. Adopt that one clock; do not create <name>_rx_<speed>.
    set rxcap_pat [dict get $m rx capture_clock_pattern]
    set adopt_rx 0
    if {$rxcap_pat ne ""} {
        set on_port [clocks_on_target $rxport]
        if {[llength $on_port] != 1} {
            fail "rx.capture_clock is set, so RX clock port '$rxport' must already carry exactly one clock, created before rgmii::constrain; found [llength $on_port]: {$on_port}"
        }
        set rxclk [lindex $on_port 0]
        set pd [clock_desc $rxclk]
        if {abs([dict get $pd period] - $T) > $eps} {
            fail "RX clock port '$rxport' clock '$rxclk' has period [dict get $pd period] ns; RGMII $s Mb/s needs $T ns"
        }
        lassign [dict get $pd waveform] wa wb
        set half [dict get $m half]
        if {abs($wa - 0.0) > $eps || abs($wb - $half) > $eps} {
            fail "RX clock port '$rxport' clock '$rxclk' has waveform {[dict get $pd waveform]}; RGMII $s Mb/s expects {0.0 $half}"
        }
        set adopt_rx 1
    }
    set ours {}
    dict for {x res} [dict get [registry_entry $iface] speeds] {
        lappend ours [dict get $res clocks rx_physical] [dict get $res clocks rx_reference] [dict get $res clocks tx_forward]
    }
    foreach n [list $rxclk $rxref $fwd] {
        if {$adopt_rx && $n eq $rxclk} { continue }
        if {[clock_exists $n]} { fail "clock '$n' already exists; refusing to replace it (use a fresh timing context)" }
    }
    foreach {port label} [list $rxport "RX clock port" $txport "TX clock port"] {
        if {$adopt_rx && $port eq $rxport} { continue }
        foreach c [clocks_on_target $port] {
            if {[lsearch -exact $ours $c] < 0} {
                fail "$label '$port' already carries clock '$c' that this interface did not create; remove the overlapping SDC constraint on this port before calling rgmii::constrain"
            }
        }
    }
    set hps [dict get $m hps]
    set hps_bind {}
    if {$hps ne ""} {
        set hps_bind [dict create name [dict get $hps name] \
            source_node [find node [dict get $hps source_node] tx.hps_clock.source_node] \
            target_register [find register [dict get $hps target_register] tx.hps_clock.target_register] \
            master_clock [find clock [dict get $hps master_clock] tx.hps_clock.master_clock]]
    }
    set launch [dict get $m tx launch_clock]
    set launch_is_hps [expr {$hps ne "" && $launch eq [dict get $hps name]}]
    if {!$launch_is_hps} { set launch [find clock $launch speed.$s.tx.launch_clock] }
    # The HPS boundary clock is a divide-by-1 copy of its master.
    set lp [get_clock_info -period [get_clocks [expr {$launch_is_hps ? [dict get $hps_bind master_clock] : $launch}]]]
    if {abs($lp - $T) > $eps} {
        fail "speed.$s.tx.launch_clock '$launch' has period $lp ns; RGMII $s Mb/s needs $T ns"
    }

    # --- RX clocks and exceptions ----------------------------------------------
    interface_header $m
    set W [list 0.0 [dict get $m half]]
    if {!$adopt_rx} {
        emit log "create_clock -name [q $rxclk] -period $T -waveform [q $W] -add \[get_ports [q $rxport]\]"
    }
    emit log "create_clock -name [q $rxref] -period $T -waveform [q $W]"

    # The capture clock is created by the PLL SDC before this call. Its
    # direct master is often an intermediate refclk inside the PLL; the
    # port clock has to appear somewhere on that master chain.
    set rxcap $rxclk
    if {$rxcap_pat ne ""} {
        set rxcap [find clock $rxcap_pat rx.capture_clock]
        set cd [clock_desc $rxcap]
        if {abs([dict get $cd period] - $T) > $eps} {
            fail "rx.capture_clock '$rxcap' has period [dict get $cd period] ns; RGMII $s Mb/s needs $T ns"
        }
        set chain [master_chain $rxcap]
        if {[dict get $cd type] ne "generated" || [lsearch -exact [lrange $chain 1 end] $rxclk] < 0} {
            fail "rx.capture_clock '$rxcap' must be a generated clock derived from RX port clock '$rxclk'; master chain is {$chain}"
        }
    }
    edge_exceptions $rxref $rxcap log
    foreach chk {setup hold} {
        set u [dict get $m uncertainty rx $chk]
        if {$u > 0} { emit log "set_clock_uncertainty -add -$chk -from \[get_clocks [q $rxref]\] -to \[get_clocks [q $rxcap]\] $u" }
    }

    # --- HPS boundary clock (created once per interface) ---------------------------
    if {$hps ne ""} {
        set hn [dict get $hps name]
        set reg_hps [dict get [registry_entry $iface] hps]
        if {$reg_hps ne ""} {
            foreach k {source_node target_register master_clock} {
                if {[dict get $reg_hps $k] ne [dict get $hps_bind $k]} {
                    fail "HPS boundary clock '$hn' was already created with a different $k"
                }
            }
            dict set hps_bind created_by [dict get $reg_hps created_by]
        } elseif {[clock_exists $hn]} {
            set desc [clock_desc $hn]
            if {[dict get $desc master] ne [dict get $hps_bind master_clock] || [dict get $desc targets] ne [list [dict get $hps_bind target_register]]} {
                fail "existing clock '$hn' (master [dict get $desc master], targets [dict get $desc targets]) conflicts with tx.hps_clock.*"
            }
            dict set hps_bind created_by "existing definition, matches tx.hps_clock.*"
            lappend issues [issue info hps_clock "HPS boundary clock '$hn' existed before rgmii::constrain and matches tx.hps_clock.*; reused"]
        } else {
            set add [expr {[llength [clocks_on_target [dict get $hps_bind target_register]]] ? " -add" : ""}]
            emit log "create_generated_clock -name [q $hn] -source \[get_nodes [q [dict get $hps source_node]]\] -master_clock \[get_clocks [q [dict get $hps master_clock]]\] -divide_by 1$add \[get_registers [q [dict get $hps target_register]]\]"
            dict set hps_bind created_by rgmii_timing.tcl
        }
        dict set registry $iface hps $hps_bind
    }

    # --- TX forwarded clock and exceptions --------------------------------------
    emit log "create_generated_clock -name [q $fwd] -source \[get_pins [q $src_pin]\] -master_clock \[get_clocks [q $launch]\] -divide_by 1 -add \[get_ports [q $txport]\]"
    constrain_io $m
    edge_exceptions $launch $fwd log
    foreach chk {setup hold} {
        set u [dict get $m uncertainty tx $chk]
        if {$u > 0} { emit log "set_clock_uncertainty -add -$chk -from \[get_clocks [q $launch]\] -to \[get_clocks [q $fwd]\] $u" }
    }

    # --- mode exclusivity ----------------------------------------------------------
    dict set registry $iface rx_modes $s [list $rxclk $rxref]
    dict set registry $iface tx_modes $s [list $launch $fwd]
    set excl {}
    dict for {x clocks} [dict get $registry $iface rx_modes] {
        if {$x == $s} { continue }
        set r [exclude_groups $iface $clocks [list $rxclk $rxref] log]
        if {[llength $r]} { lappend excl [dict create direction rx speeds [list $x $s] groups $r] }
    }
    dict for {x alt} [dict get $m tx alternate_launch] {
        if {[dict exists $registry $iface tx_modes $x]} {
            set other [dict get $registry $iface tx_modes $x]
        } elseif {[clock_exists $alt]} {
            set other [list $alt]
        } else {
            lappend issues [issue info tx_modes "speed $x launch clock '$alt' does not exist in this context; no exclusivity needed for it"]
            continue
        }
        set r [exclude_groups $iface $other [list $launch $fwd] log]
        if {[llength $r]} { lappend excl [dict create direction tx speeds [list $x $s] groups $r] }
    }

    return [dict create interface $iface speed $s \
        clocks [dict create rx_physical $rxclk rx_capture $rxcap rx_reference $rxref tx_launch $launch tx_forward $fwd \
                    hps [expr {$hps ne "" ? [dict get $hps name] : ""}]] \
        bindings [dict create tx_clock_source_pin $src_pin hps $hps_bind] \
        exclusions $excl issues $issues]
}

# ===========================================================================
# Public: rgmii::constrain
# ===========================================================================

proc ::rgmii::constrain {parameter_array speed_mbps} {
    variable registry
    variable array_index
    set p [detail::capture_array $parameter_array 1]
    if {$p eq ""} {
        detail::fail "parameter array '$parameter_array' is not visible from the caller's scope"
    }
    set m [detail::build_model $p $speed_mbps]
    set iface [dict get $m name]
    set snap [detail::canonical $p]
    detail::refresh_registry $iface
    set e [detail::registry_entry $iface]
    if {[dict get $e snapshot] ne "" && [dict get $e snapshot] ne $snap} {
        detail::fail "interface $iface was already constrained in this timing context with a different parameter snapshot; start a fresh timing context (reset_design / new Timing Analyzer session) instead of mixing definitions"
    }
    if {[dict exists $e speeds $speed_mbps]} {
        detail::msg info "interface $iface speed $speed_mbps already constrained with an identical snapshot; returning the registered result"
        return [dict get $e speeds $speed_mbps]
    }
    dict set registry $iface snapshot $snap
    set log {}
    if {[catch {detail::apply_speed $m log} res opts]} {
        if {![dict size [dict get $registry $iface speeds]]} { dict unset registry $iface }
        if {[llength $log]} {
            detail::msg critical_warning "interface $iface speed $speed_mbps failed after [llength $log] constraint commands; use a fresh timing context after fixing the error"
        }
        return -options $opts $res
    }
    dict set res commands $log
    dict set res snapshot $p
    dict set registry $iface speeds $speed_mbps $res
    if {[lsearch -exact [dict get $registry $iface arrays] $parameter_array] < 0} {
        dict lappend registry $iface arrays $parameter_array
    }
    dict set array_index $parameter_array $iface
    return $res
}

# ===========================================================================
# Reporting helpers (used only by rgmii::report)
# ===========================================================================

proc ::rgmii::detail::ensure_report_packages {} {
    set state [dict create loaded_by_library 0]
    if {![llength [info commands ::create_report_panel]]} {
        if {[catch {package require ::quartus::report} err]} {
            fail "::quartus::report is not available in this executable: $err"
        }
    }
    if {[catch {get_report_panel_names} err]} {
        if {[catch {load_report} err2]} {
            fail "report database not available (load_report failed: $err2)"
        }
        dict set state loaded_by_library 1
    }
    return $state
}

proc ::rgmii::detail::panel_id {name} {
    set id -1
    catch {set id [get_report_panel_id $name]}
    return $id
}

proc ::rgmii::detail::delete_owned {root} {
    set deleted {}
    foreach n [get_report_panel_names] {
        set parts [split [string map [list "||" "\x1f"] $n] "\x1f"]
        set i [lsearch -exact $parts $root]
        if {$i == 0 || $i == 1} {
            set top [join [lrange $parts 0 $i] "||"]
            if {[lsearch -exact $deleted $top] < 0} { lappend deleted $top }
        }
    }
    foreach top $deleted {
        set id [panel_id $top]
        if {$id != -1} { catch {delete_report_panel -id $id} }
    }
    return $deleted
}

proc ::rgmii::detail::table {fullname header rows} {
    set id [create_report_panel -table $fullname]
    set n [llength $header]
    add_row_to_table -id $id $header
    set i 0
    foreach r $rows {
        if {[llength $r] != $n} {
            fail "report panel {$fullname} row $i has [llength $r] columns; the header has $n: {$r}"
        }
        add_row_to_table -id $id $r
        incr i
    }
    return $id
}

proc ::rgmii::detail::folder {fullname} {
    if {[panel_id $fullname] == -1} { create_report_panel -folder $fullname }
}

proc ::rgmii::detail::edge_of_time {clk_name t} {
    variable eps
    set c [get_clocks -nowarn $clk_name]
    if {[get_collection_size $c] == 0 || $t eq ""} { return unknown }
    foreach_in_collection k $c { set T [get_clock_info -period $k]; set w [get_clock_info -waveform $k] }
    lassign $w r f
    set x [expr {fmod($t - $r, $T)}]
    if {$x < 0} { set x [expr {$x + $T}] }
    if {abs($x) < $eps || abs($x - $T) < $eps} { return rise }
    if {abs($x - ($f - $r)) < $eps} { return fall }
    return other
}

proc ::rgmii::detail::point_node_name {pt} {
    set nn ""
    catch {set nn [get_node_info -name [get_point_info $pt -node]]}
    return $nn
}

# Decompose one path into named terms and reconstruct its slack.
proc ::rgmii::detail::parse_path {path check} {
    set r [dict create check $check]
    foreach f {slack launch_time latch_time} {
        set v ""
        catch {set v [get_path_info $path -$f]}
        dict set r $f $v
    }
    set fc [get_path_info $path -from_clock]
    set tc [get_path_info $path -to_clock]
    dict set r from_clock [expr {$fc eq "" ? "" : [get_clock_info -name $fc]}]
    dict set r to_clock [expr {$tc eq "" ? "" : [get_clock_info -name $tc]}]
    dict set r to_inverted [get_path_info $path -to_clock_is_inverted]
    set fn [get_path_info $path -from]
    set tn [get_path_info $path -to]
    dict set r from [expr {$fn eq "" ? "" : [get_node_info -name $fn]}]
    dict set r to [expr {$tn eq "" ? "" : [get_node_info -name $tn]}]
    set terms [dict create launch 0.0 launch_clock 0.0 external_input 0.0 cell_tco 0.0 data 0.0 delay_chain 0.0 \
                   latch 0.0 capture_clock 0.0 external_output 0.0 uncertainty 0.0 cell_requirement 0.0 advanced 0.0 other 0.0]
    set state clock
    set arr 0.0
    foreach_in_collection pt [get_path_info $path -arrival_points] {
        set t [get_point_info $pt -type]
        set inc [get_point_info $pt -incremental_delay]
        if {$inc eq ""} { set inc 0.0 }
        set arr [expr {$arr + $inc}]
        switch -- $t {
            launch { dict set terms launch [expr {[dict get $terms launch] + $inc}] }
            iext   { dict set terms external_input [expr {[dict get $terms external_input] + $inc}]; set state data }
            utco   { dict set terms cell_tco [expr {[dict get $terms cell_tco] + $inc}]; set state data }
            default {
                if {$state eq "clock"} {
                    dict set terms launch_clock [expr {[dict get $terms launch_clock] + $inc}]
                } else {
                    dict set terms data [expr {[dict get $terms data] + $inc}]
                    if {[regexp -nocase {delay_?chain|~dly|dly_chain} [point_node_name $pt]]} {
                        dict set terms delay_chain [expr {[dict get $terms delay_chain] + $inc}]
                    }
                }
            }
        }
    }
    set req 0.0
    foreach_in_collection pt [get_path_info $path -required_points] {
        set t [get_point_info $pt -type]
        set inc [get_point_info $pt -incremental_delay]
        if {$inc eq ""} { set inc 0.0 }
        set req [expr {$req + $inc}]
        switch -- $t {
            latch      { dict set terms latch [expr {[dict get $terms latch] + $inc}] }
            oext       { dict set terms external_output [expr {[dict get $terms external_output] + $inc}] }
            unc        { dict set terms uncertainty [expr {[dict get $terms uncertainty] + $inc}] }
            utsu - uth { dict set terms cell_requirement [expr {[dict get $terms cell_requirement] + $inc}] }
            advanced   { dict set terms advanced [expr {[dict get $terms advanced] + $inc}] }
            borrow     { dict set terms other [expr {[dict get $terms other] + $inc}] }
            default    { dict set terms capture_clock [expr {[dict get $terms capture_clock] + $inc}] }
        }
    }
    dict set r terms $terms
    set rec [expr {$check eq "hold" ? $arr - $req : $req - $arr}]
    set sl [dict get $r slack]
    dict set r residual [expr {[string is double -strict $sl] ? $sl - $rec : ""}]
    dict set r launch_edge [edge_of_time [dict get $r from_clock] [dict get $r launch_time]]
    dict set r capture_edge [edge_of_time [dict get $r to_clock] [dict get $r latch_time]]
    return $r
}

proc ::rgmii::detail::worst_path {args} {
    set best ""
    foreach_in_collection pth [get_timing_paths {*}$args -npaths 1 -detail full_path -show_routing] { set best $pth }
    return $best
}

proc ::rgmii::detail::path_count {args} {
    set n 0
    catch {set n [get_collection_size [get_timing_paths {*}$args -npaths 1]]}
    return $n
}

# Fitted settings from the Fitter report panels; "unavailable" when the
# panels are absent or do not name the pin.
proc ::rgmii::detail::fitted_pin_info {ports} {
    set info [dict create]
    set sources [dict create location unavailable delay_chain unavailable]
    set panels [get_report_panel_names]
    foreach pattern {{*Input Pins} {*Output Pins} {*Bidir Pins}} {
        foreach pn [lsearch -all -inline -glob $panels "Fitter||$pattern"] {
            set id [panel_id $pn]
            if {$id == -1} { continue }
            set hdr [get_report_panel_row -id $id -row 0]
            set ci_name [lsearch -exact $hdr Name]
            set ci_pin [lsearch -exact $hdr {Pin #}]
            if {$ci_name < 0 || $ci_pin < 0} { continue }
            set nrows [get_number_of_rows -id $id]
            for {set i 1} {$i < $nrows} {incr i} {
                set row [get_report_panel_row -id $id -row $i]
                set n [string trim [lindex $row $ci_name]]
                if {[lsearch -exact $ports $n] >= 0} {
                    dict set info $n location [string trim [lindex $row $ci_pin]]
                    dict set sources location $pn
                }
            }
        }
    }
    foreach pn [lsearch -all -inline -glob $panels "Fitter||*Delay Chain Summary"] {
        set id [panel_id $pn]
        if {$id == -1} { continue }
        set hdr [get_report_panel_row -id $id -row 0]
        set ci_name [lsearch -exact $hdr Name]
        if {$ci_name < 0} { continue }
        set nrows [get_number_of_rows -id $id]
        for {set i 1} {$i < $nrows} {incr i} {
            set row [get_report_panel_row -id $id -row $i]
            set n [string trim [lindex $row $ci_name]]
            if {[lsearch -exact $ports $n] >= 0} {
                set chains {}
                for {set c 0} {$c < [llength $hdr]} {incr c} {
                    set h [string trim [lindex $hdr $c]]
                    if {$c != $ci_name && [string match -nocase *delay* $h]} { lappend chains "$h=[string trim [lindex $row $c]]" }
                }
                dict set info $n delay_chain [join $chains {; }]
                dict set sources delay_chain $pn
            }
        }
    }
    return [dict create pins $info sources $sources]
}

proc ::rgmii::detail::qsf_match {pattern name} {
    return [string match [string map {\[ \\\[ \] \\\]} $pattern] $name]
}

# Requested delay-chain settings: active QSF instance assignments.
proc ::rgmii::detail::requested_delay_chains {ports} {
    set out [dict create]
    if {![llength [info commands ::get_all_instance_assignments]]} {
        return [dict create status unavailable reason "::quartus::project assignment API not loaded" requests {}]
    }
    foreach an {INPUT_DELAY_CHAIN OUTPUT_DELAY_CHAIN OE_DELAY_CHAIN IO_12_LANE_INPUT_DATA_DELAY_CHAIN IO_12_LANE_INPUT_STROBE_DELAY_CHAIN PAD_TO_CORE_DELAY} {
        if {[catch {get_all_instance_assignments -name $an} asg]} { continue }
        foreach_in_collection a $asg {
            lassign $a sect src dst tag val
            foreach port $ports {
                if {[qsf_match $dst $port]} { dict lappend out $port "$an=$val" }
            }
        }
    }
    return [dict create status queried reason "active QSF instance assignments" requests $out]
}

proc ::rgmii::detail::project_value {name} {
    set v ""
    if {[llength [info commands ::get_global_assignment]]} {
        catch {set v [get_global_assignment -name $name]}
    }
    return [expr {$v eq "" ? "unavailable" : $v}]
}

# Measure every pin, capture edge and check for one category at the
# current operating condition, and verify each path against the request.
proc ::rgmii::detail::collect_io {m dir class ports corner {rx_capture ""}} {
    set rows {}
    foreach port $ports {
        foreach cap {rise fall} {
            foreach chk {setup hold} {
                set exp [expected_check $m $dir $port $cap $chk $rx_capture]
                set filt [list -$chk -from_clock [dict get $exp from_clock] -${cap}_to_clock [dict get $exp to_clock]]
                if {$dir eq "rx"} { lappend filt -from [get_ports $port] } else { lappend filt -to [get_ports $port] }
                set r [dict create speed [dict get $m speed] corner $corner direction $dir class $class \
                           pin $port capture $cap check $chk expected $exp problems {}]
                set pth [worst_path {*}$filt]
                if {$pth eq ""} {
                    dict set r status absent
                } else {
                    dict set r status measured
                    set pp [parse_path $pth $chk]
                    dict set r path $pp
                    dict set r problems [verify_path $exp $pp $dir]
                }
                lappend rows $r
            }
        }
    }
    return $rows
}

proc ::rgmii::detail::check_id {r} {
    return "[dict get $r speed]M [dict get $r corner] [dict get $r pin] [dict get $r capture]"
}

# Clock definitions as they exist in the netlist, compared with the request.
proc ::rgmii::detail::verify_clocks {m res} {
    variable eps
    set issues {}
    set rows {}
    set s [dict get $m speed]
    set T [dict get $m period]
    set W [list 0.0 [dict get $m half]]
    set launch [dict get $res clocks tx_launch]
    set rxphys [dict get $res clocks rx_physical]
    set rxcap [dict get $res clocks rx_capture]
    foreach {role n targets master} [list \
            "RX port clock" $rxphys [list [dict get $m rx_ports clock]] "" \
            "RX capture clock" $rxcap {} "" \
            "RX reference (virtual)" [dict get $res clocks rx_reference] {} "" \
            "TX launch clock" $launch "" "" \
            "TX forwarded clock" [dict get $res clocks tx_forward] [list [dict get $m tx_ports clock]] $launch] {
        set d [clock_desc $n]
        if {$d eq ""} {
            lappend issues [issue critical clocks "$s Mb/s $role '$n' is missing"]
            lappend rows [list "$s Mbps $role" $n MISSING]
            continue
        }
        set bad {}
        if {[dict get $d count] != 1} { lappend bad "matches [dict get $d count] clocks" }
        if {abs([dict get $d period] - $T) > $eps} { lappend bad "period [dict get $d period], expected $T" }
        # The library creates the RX port/reference clocks at a fixed 50%
        # waveform; the RX capture clock may be any generated clock (e.g. a
        # PLL may add phase), so its waveform is not constrained here. The
        # TX waveforms come from the design's launch clock and are checked
        # through path relationships.
        if {[string match "RX*" $role] && $role ne "RX capture clock"} {
            lassign [dict get $d waveform] a b
            if {abs($a - [lindex $W 0]) > $eps || abs($b - [lindex $W 1]) > $eps} { lappend bad "waveform {[dict get $d waveform]}, expected {$W}" }
        }
        if {$targets ne "" || $role eq "RX reference (virtual)"} {
            if {[dict get $d targets] ne $targets} { lappend bad "targets {[dict get $d targets]}, expected {$targets}" }
        }
        if {$master ne "" && [dict get $d master] ne $master} { lappend bad "master [dict get $d master], expected $master" }
        # The PLL output's direct master is the PLL's internal refclk. The
        # port clock is further up that chain.
        if {$role eq "RX capture clock" && $n ne $rxphys} {
            set chain [master_chain $n]
            if {[dict get $d type] ne "generated" || [lsearch -exact [lrange $chain 1 end] $rxphys] < 0} {
                lappend bad "master chain {$chain} does not reach RX port clock $rxphys"
            }
        }
        foreach b $bad { lappend issues [issue critical clocks "$s Mb/s $role '$n': $b"] }
        set desc "period [fmt [dict get $d period]] ns, waveform {[dict get $d waveform]}"
        if {[dict get $d master] ne ""} { append desc ", master [dict get $d master]" }
        if {[llength [dict get $d targets]]} { append desc ", on [join [dict get $d targets] { }]" }
        lappend rows [list "$s Mbps $role" $n "[expr {[llength $bad] ? [join $bad {; }] : {verified}}]: $desc"]
    }
    return [dict create issues $issues rows $rows]
}

# The false-path edge pairs must time no paths.
proc ::rgmii::detail::verify_exclusions {m res} {
    set issues {}
    set rx_in [get_ports [concat [dict get $m rx_ports data] [list [dict get $m rx_ports control]]]]
    set tx_out [get_ports [concat [dict get $m tx_ports data] [list [dict get $m tx_ports control]]]]
    set found {}
    foreach {dir from to sel} [list rx [dict get $res clocks rx_reference] [dict get $res clocks rx_capture] [list -from $rx_in] \
                                    tx [dict get $res clocks tx_launch] [dict get $res clocks tx_forward] [list -to $tx_out]] {
        foreach {chk a b} {setup rise fall setup fall rise hold rise rise hold fall fall} {
            set n [path_count -$chk -${a}_from_clock [get_clocks $from] -${b}_to_clock [get_clocks $to] {*}$sel]
            if {$n} {
                lappend found "[string toupper $dir] $chk $a->$b"
                lappend issues [issue critical exceptions "[dict get $m speed] Mb/s [string toupper $dir] $chk $a->$b from $from to $to is timed; the same_polarity_ddr false path is not in effect"]
            }
        }
    }
    return [dict create issues $issues found $found]
}

# Escape a clock name for use as an exact get_clocks pattern.
proc ::rgmii::detail::exact {name} {
    return [string map {\\ \\\\ * \\* ? \\? [ \\[ ] \\]} $name]
}

# Rows of the setup and hold clock-transfer tables for the whole design.
# The panels are created under the report folder and deleted once read.
proc ::rgmii::detail::transfer_rows {prefix root} {
    set rows [dict create setup {} hold {}]
    foreach chk {setup hold} {
        set name "$root||Clock Transfers (discovery $chk)"
        report_clock_transfers -$chk -panel_name $name
        foreach n [get_report_panel_names] {
            if {[string first "$prefix$name||" $n] != 0} { continue }
            set id [panel_id $n]
            if {$id == -1} { continue }
            set hdr [get_report_panel_row -id $id -row 0]
            set cols {}
            foreach h {{From Clock} {To Clock} {RR Paths} {FR Paths} {RF Paths} {FF Paths} {Clock Pair Classification}} {
                lappend cols [lsearch -exact [lmap x $hdr {string trim $x}] $h]
            }
            if {[lsearch -exact $cols -1] >= 0} { fail "unexpected clock transfer table header: $hdr" }
            set nr [get_number_of_rows -id $id]
            for {set i 1} {$i < $nr} {incr i} {
                set r [get_report_panel_row -id $id -row $i]
                dict lappend rows $chk [lmap c $cols {string trim [lindex $r $c]}]
            }
        }
        set id [panel_id "$prefix$name"]
        if {$id != -1} { catch {delete_report_panel -id $id} }
    }
    return $rows
}

# ===========================================================================
# Public: rgmii::report
# ===========================================================================

proc ::rgmii::report {parameter_array args} {
    variable registry
    variable array_index
    set req_speeds ""
    while {[llength $args]} {
        switch -- [lindex $args 0] {
            -speeds { set req_speeds [lindex $args 1]; set args [lrange $args 2 end] }
            default { detail::fail "unknown option '[lindex $args 0]'; usage: rgmii::report parameter_array ?-speeds speed_list?" }
        }
    }
    set p [detail::capture_array $parameter_array 1]
    set snapshot_origin caller
    if {$p eq ""} {
        if {![dict exists $array_index $parameter_array]} {
            detail::fail "parameter array '$parameter_array' is not visible and was never registered by rgmii::constrain"
        }
        set iface [dict get $array_index $parameter_array]
        detail::refresh_registry $iface
        if {![dict exists $registry $iface]} { detail::fail "interface $iface is no longer constrained in this context" }
        set p [dict get [lindex [dict values [dict get $registry $iface speeds]] 0] snapshot]
        set snapshot_origin registered
    }
    set iface [detail::req $p name]
    detail::refresh_registry $iface
    if {![dict exists $registry $iface]} {
        detail::fail "interface $iface has no constraints in this timing context; call rgmii::constrain $parameter_array <speed> from the design SDC first"
    }
    set entry [dict get $registry $iface]
    set constrained [lsort -integer [dict keys [dict get $entry speeds]]]
    if {$req_speeds eq ""} { set req_speeds [detail::req $p constrain_speeds] }
    foreach s $req_speeds {
        if {[lsearch -exact $constrained $s] < 0} {
            detail::fail "speed $s is not constrained for $iface in this context (constrained: $constrained). Add it to constrain_speeds and call rgmii::constrain $parameter_array $s from the design SDC in a fresh timing context"
        }
    }
    set req_speeds [lsort -integer -decreasing $req_speeds]
    set issues {}
    if {[detail::canonical $p] ne [dict get $entry snapshot]} {
        lappend issues [detail::issue critical snapshot "supplied parameter array differs from the snapshot used by rgmii::constrain; the report uses the registered snapshot"]
        set p [dict get [lindex [dict values [dict get $entry speeds]] 0] snapshot]
    }
    set models [dict create]
    foreach s $req_speeds { dict set models $s [detail::build_model $p $s] }

    set state [detail::ensure_report_packages]
    set orig_oc [get_operating_conditions]
    set rc [catch {detail::report_body $models $req_speeds $entry $issues $snapshot_origin} result opts]
    # Restore the caller's operating conditions on success or failure.
    if {[catch {set_operating_conditions $orig_oc; update_timing_netlist} rerr]} {
        detail::msg warning "failed to restore operating conditions '$orig_oc': $rerr"
    }
    if {$rc} { return -options $opts $result }
    dict set result restored_operating_conditions [get_operating_conditions]
    dict set result report_state $state
    return $result
}

proc ::rgmii::detail::report_body {models speeds entry issues snapshot_origin} {
    global quartus
    set m0 [dict get $models [lindex $speeds 0]]
    set ifc [dict get $m0 name]
    set root [dict get $m0 report_name]
    set rxport [dict get $m0 rx_ports clock]
    set txport [dict get $m0 tx_ports clock]
    set every [concat [all_ports $m0 rx] [all_ports $m0 tx]]

    # --- corner-independent effective configuration ---------------------------------
    set cfg {}
    foreach s $speeds {
        set m [dict get $models $s]
        set res [dict get $entry speeds $s]
        set vc [verify_clocks $m $res]
        lappend issues {*}[dict get $vc issues] {*}[dict get $res issues]
        lappend cfg {*}[dict get $vc rows]
        set ve [verify_exclusions $m $res]
        lappend issues {*}[dict get $ve issues]
        lappend cfg [list "$s Mbps edge exceptions" "same_polarity_ddr false-path pairs" \
            [expr {[llength [dict get $ve found]] ? "TIMED: [join [dict get $ve found] {, }]" : "verified: none of the 8 excluded edge pairs time a path"}]]
    }
    set want_rx {}
    dict for {s res} [dict get $entry speeds] { lappend want_rx [dict get $res clocks rx_physical] }
    set have_rx [clocks_on_target $rxport]
    set rx_ok [expr {[lsort $have_rx] eq [lsort $want_rx]}]
    if {!$rx_ok} { lappend issues [issue critical clocks "RX port $rxport carries clocks {$have_rx}; expected exactly {$want_rx}"] }
    lappend cfg [list "RX port clocks" $rxport "[expr {$rx_ok ? {verified} : {MISMATCH}}]: [join $have_rx {, }]"]
    set hps [dict get $entry hps]
    if {$hps ne ""} {
        set n [dict get $hps name]
        set d [clock_desc $n]
        set ok [expr {$d ne "" && [dict get $d count] == 1 && [dict get $d master] eq [dict get $hps master_clock] && [dict get $d targets] eq [list [dict get $hps target_register]]}]
        if {!$ok} { lappend issues [issue critical clocks "HPS boundary clock '$n' is missing, duplicated or differs from tx.hps_clock.*"] }
        lappend cfg [list "HPS boundary clock" $n "[expr {$ok ? {verified} : {MISMATCH}}]: master [dict get $hps master_clock], on [dict get $hps target_register] ([dict get $hps created_by])"]
    }
    set n_txclk [path_count -setup -to [get_ports $txport]]
    if {$n_txclk} { lappend issues [issue critical exceptions "data paths are timed to the TX clock port $txport; it should carry only the forwarded clock"] }
    lappend cfg [list "Timed data paths to TX clock port" $txport [expr {$n_txclk ? "UNEXPECTED" : "none (clock-only output)"}]]
    set fitted [fitted_pin_info $every]
    set requested [requested_delay_chains $every]

    # --- owned report folder ------------------------------------------------------------
    set deleted [delete_owned $root]
    set oc_list [get_available_operating_conditions]
    set prefix ""
    set probe_name "$root||Interface Summary (panel probe)"
    set probe_rxcap [dict get $entry speeds [lindex $speeds 0] clocks rx_capture]
    catch {report_timing -setup -from_clock [dict get $m0 rx reference_clock_name] -to_clock $probe_rxcap -npaths 1 -detail summary -panel_name $probe_name}
    foreach n [get_report_panel_names] {
        set i [string first "||$probe_name" $n]
        if {$i > 0} { set prefix "[string range $n 0 [expr {$i - 1}]]||"; break }
        if {[string first $probe_name $n] == 0} { break }
    }
    set probe_id [panel_id "$prefix$probe_name"]
    if {$probe_id != -1} { catch {delete_report_panel -id $probe_id} }
    set R "$prefix$root"
    folder $R
    # Created first so it leads the folder; rows are added once known.
    set sid [create_report_panel -table "$R||Interface Summary"]
    add_row_to_table -id $sid {Property Value Detail}

    # --- internal transfer discovery (corner independent) --------------------------------
    set xrows [dict create setup {} hold {}]
    if {[catch {transfer_rows $prefix $root} xrows]} {
        lappend issues [issue critical internal_discovery "report_clock_transfers could not be read ($xrows); internal transfers are not covered"]
        set xrows [dict create setup {} hold {}]
    }
    set io_only {}
    dict for {x res} [dict get $entry speeds] {
        lappend io_only [dict get $res clocks rx_reference] [dict get $res clocks tx_forward]
    }
    set keepers [remove_from_collection [get_keepers *] [get_ports *]]
    set transfers [dict create]
    set internal {}
    foreach s $speeds {
        set res [dict get $entry speeds $s]
        # "Own" covers both the RX port clock and, when rx.capture_clock
        # names something downstream (e.g. a PLL output), the clock that
        # actually captures the data -- that is the real register domain
        # continuing into the design.
        set own [lsort -unique [list [dict get $res clocks rx_physical] [dict get $res clocks rx_capture] [dict get $res clocks tx_launch]]]
        set xf [discover_transfers $xrows $own $io_only]
        dict set transfers $s $xf
        foreach t $xf {
            foreach chk {setup hold} {
                set c [dict get $t $chk]
                if {[dict get $c status] ne "excluded"} { continue }
                set why {}
                if {[llength [dict get $c cut]]} {
                    set fp ""
                    catch {set fp [get_clock_pair_info -from [get_clocks [exact [dict get $t from]]] -to [get_clocks [exact [dict get $t to]]] -false_path -$chk]}
                    lappend why "[join [dict get $c cut] /] edges cut[expr {$fp ne "" && $fp ne "timed" ? " ($fp)" : ""}]"
                }
                if {[dict get $c ignored] > 0} { lappend why "[dict get $c ignored] paths not timed (path-level exception)" }
                lappend internal [dict create speed $s corner all transfer [dict get $t label] from [dict get $t from] to [dict get $t to] \
                    kind [dict get $t kind] check $chk status excluded reason [join $why {; }] classes [dict get $c classes]]
            }
        }
    }

    # --- selected speed -> operating corner -> path panels -------------------------------
    set checks {}
    foreach s $speeds {
        set m [dict get $models $s]
        set res [dict get $entry speeds $s]
        set rxclk [dict get $res clocks rx_physical]
        set rxcap [dict get $res clocks rx_capture]
        set rxref [dict get $res clocks rx_reference]
        set launch [dict get $res clocks tx_launch]
        set fwd [dict get $res clocks tx_forward]
        folder "$R||$s Mbps"
        foreach oc $oc_list {
            set_operating_conditions $oc
            update_timing_netlist
            set cd [get_operating_conditions_info -display_name $oc]
            set F "$root||$s Mbps||$cd"
            folder "$R||$s Mbps||$cd"
            set here {}
            foreach {cat dir class ports lclk cclk} [list \
                    {RX Data} rx data [dict get $m rx_ports data] $rxref $rxcap \
                    {RX Control} rx control [list [dict get $m rx_ports control]] $rxref $rxcap \
                    {TX Data} tx data [dict get $m tx_ports data] $launch $fwd \
                    {TX Control} tx control [list [dict get $m tx_ports control]] $launch $fwd] {
                folder "$R||$s Mbps||$cd||$cat"
                foreach chk {setup hold} {
                    set filt [list -$chk -from_clock $lclk -to_clock $cclk]
                    if {$dir eq "rx"} { lappend filt -from [get_ports $ports] } else { lappend filt -to [get_ports $ports] }
                    if {[catch {report_timing {*}$filt -npaths 10 -detail full_path -show_routing -panel_name "$F||$cat||[string totitle $chk]"} err]} {
                        lappend issues [issue critical panels "report_timing for $s Mbps $cd $cat $chk failed: $err"]
                    }
                }
                lappend here {*}[collect_io $m $dir $class $ports $cd $rxcap]
            }
            # Only this speed's launch clock may launch into its TX output delays.
            set seen {}
            foreach_in_collection pth [get_timing_paths -setup -to_clock $fwd -to [get_ports [concat [dict get $m tx_ports data] [list [dict get $m tx_ports control]]]] -npaths 50] {
                set fc [get_path_info $pth -from_clock]
                if {$fc ne ""} { lappend seen [get_clock_info -name $fc] }
            }
            foreach c [lsort -unique $seen] {
                if {$c ne $launch} {
                    lappend issues [issue critical tx_modes "$s Mb/s $cd: clock $c launches into TX output delays referenced to $fwd (expected only $launch)"]
                }
            }
            set timed {}
            foreach t [dict get $transfers $s] {
                foreach chk {setup hold} { if {[dict get $t $chk status] eq "timed"} { lappend timed [list $t $chk] } }
            }
            if {[llength $timed]} { folder "$R||$s Mbps||$cd||Internal Transfers" }
            foreach tc $timed {
                lassign $tc t chk
                set lbl [dict get $t label]
                folder "$R||$s Mbps||$cd||Internal Transfers||$lbl"
                set filt [list -$chk -from_clock [get_clocks [exact [dict get $t from]]] -to_clock [get_clocks [exact [dict get $t to]]] -from $keepers -to $keepers]
                if {[catch {report_timing {*}$filt -npaths 10 -detail full_path -show_routing -panel_name "$F||Internal Transfers||$lbl||[string totitle $chk]"} err]} {
                    lappend issues [issue warning panels "report_timing for internal transfer '$lbl' $chk failed: $err"]
                }
                set pth ""
                catch {set pth [worst_path {*}$filt]}
                set r [dict create speed $s corner $cd transfer $lbl from [dict get $t from] to [dict get $t to] kind [dict get $t kind] \
                    check $chk classes [dict get $t $chk classes] reason ""]
                if {$pth eq ""} {
                    dict set r status unresolved
                    dict set r reason "Quartus reports [dict get $t $chk timed] timed paths, but none is register to register"
                    lappend issues [issue warning internal_coverage "$s Mb/s $cd internal transfer '$lbl' $chk: [dict get $r reason]"]
                } else {
                    dict set r status measured
                    dict set r path [parse_path $pth $chk]
                    if {[llength [dict get $t $chk cut]]} { dict set r reason "[join [dict get $t $chk cut] /] edges cut by an existing exception" }
                }
                lappend internal $r
            }
            # Subordinate decomposition of every measured check at this corner.
            set drows {}
            foreach c $here {
                set row [list "[string toupper [dict get $c direction]] [string totitle [dict get $c class]]" [dict get $c pin] [dict get $c capture] [string totitle [dict get $c check]]]
                if {[dict get $c status] ne "measured"} {
                    lappend drows [concat $row [list ABSENT - - - - - - - - - - - - -]]
                    continue
                }
                set pth [dict get $c path]
                set t [dict get $pth terms]
                set ext [expr {[dict get $c direction] eq "rx" ? [dict get $t external_input] : [dict get $t external_output]}]
                lappend drows [concat $row [list [fmt [dict get $pth slack]] \
                    "[fmt [dict get $pth launch_time]] -> [fmt [dict get $pth latch_time]]" \
                    "[fmt $ext 4] (requested [fmt [dict get $c expected external] 4])" \
                    [fmt [dict get $t launch_clock]] [fmt [dict get $t capture_clock]] [fmt [dict get $t data]] \
                    [fmt [dict get $t delay_chain]] [fmt [dict get $t cell_tco]] [fmt [dict get $t cell_requirement]] \
                    [fmt [dict get $t uncertainty]] [fmt [dict get $t advanced]] [fmt [dict get $pth residual] 4] \
                    [expr {[llength [dict get $c problems]] ? [join [dict get $c problems] {; }] : "as requested"}] [dict get $pth to]]]
            }
            table "$R||$s Mbps||$cd||Path Decomposition" {Category Pin {Capture Edge} Check Slack {Launch -> Latch} {External Delay} {Launch Clock Insertion} {Capture Clock Insertion} {Data Delay} {Delay Chain} {Cell Tco} {Cell Requirement} Uncertainty {Advanced (CPPR)} Residual Verification Endpoint} $drows
            lappend checks {*}$here
        }
    }

    # --- coverage and verification issues --------------------------------------------------
    foreach c $checks {
        if {[dict get $c status] eq "absent"} {
            lappend issues [issue critical coverage "absent [dict get $c check] path: [check_id $c] ([dict get $c direction] [dict get $c class])"]
            continue
        }
        foreach pr [dict get $c problems] {
            lappend issues [issue critical verification "[check_id $c] [dict get $c check]: $pr"]
        }
        set rz [dict get $c path residual]
        if {$rz ne "" && abs($rz) > 0.0015} {
            lappend issues [issue warning reconstruction "[check_id $c] [dict get $c check]: slack reconstruction residual [fmt $rz 4] ns"]
        }
    }

    # --- Timing Summary: limiting margin per speed, corner, category, check ----------------
    set groups [dict create]
    foreach c $checks {
        set k [list [dict get $c speed] [dict get $c corner] "[string toupper [dict get $c direction]] [string totitle [dict get $c class]]" [dict get $c check]]
        dict lappend groups $k $c
    }
    set srows {}
    set limiting [dict create]
    dict for {k cs} $groups {
        lassign $k s cd cat chk
        set worst "" ; set at "" ; set nm 0
        foreach c $cs {
            if {[dict get $c status] ne "measured"} { continue }
            incr nm
            set sl [dict get $c path slack]
            if {$worst eq "" || $sl < $worst} { set worst $sl; set at "[dict get $c pin] [dict get $c capture]" }
        }
        set st [expr {$nm < [llength $cs] ? "INCOMPLETE" : ($worst < 0 ? "FAIL" : "PASS")}]
        lappend srows [list "$s Mbps" $cd $cat [string totitle $chk] [fmt $worst] $at "$nm/[llength $cs]" $st]
        set lk "[lindex $cat 0] $chk"
        if {$worst ne "" && (![dict exists $limiting $lk] || $worst < [lindex [dict get $limiting $lk] 0])} {
            dict set limiting $lk [list $worst "$s Mbps, $cd, $at"]
        }
    }
    foreach r $internal {
        set cat "Internal: [dict get $r transfer]"
        set sp "[dict get $r speed] Mbps"
        set ck [string totitle [dict get $r check]]
        switch -- [dict get $r status] {
            excluded {
                lappend srows [list $sp "all corners" $cat $ck - "[dict get $r from] -> [dict get $r to]" "not timed" "EXCLUDED: [dict get $r reason]"]
            }
            unresolved {
                lappend srows [list $sp [dict get $r corner] $cat $ck - "[dict get $r from] -> [dict get $r to]" "0 register paths" "UNRESOLVED: [dict get $r reason]"]
            }
            measured {
                set sl [dict get $r path slack]
                set st [expr {$sl < 0 ? "FAIL" : "PASS"}]
                if {[dict get $r reason] ne ""} { append st " ([dict get $r reason])" }
                lappend srows [list $sp [dict get $r corner] $cat $ck [fmt $sl] \
                    "[dict get $r path from] -> [dict get $r path to]" "worst register path ([dict get $r kind])" $st]
                set lk "Internal [dict get $r check]"
                if {![dict exists $limiting $lk] || $sl < [lindex [dict get $limiting $lk] 0]} {
                    dict set limiting $lk [list $sl "$sp, [dict get $r corner], [dict get $r transfer]"]
                }
            }
        }
    }
    table "$R||Timing Summary" {Speed Corner Category Check {Worst Slack} {Limiting Pin/Edge} Measured Status} $srows

    # --- Recommended Settings: ADJUST intervals ----------------------------------------------
    set rec {}
    lappend rec [list "Convention" "" "d = change of data-path delay relative to the clock path (ns); d > 0 means data later or clock earlier. setup' = setup - d, hold' = hold + d. Zero slack needs max(-hold) <= d <= min(setup)." "" "" ""]
    set intervals [dict create]
    foreach dir {rx tx} {
        set dc {}
        foreach c $checks { if {[dict get $c direction] eq $dir} { lappend dc $c } }
        set pins {}
        foreach c $dc { if {[lsearch -exact $pins [dict get $c pin]] < 0} { lappend pins [dict get $c pin] } }
        foreach pin [concat $pins [list *]] {
            set bounds {}
            foreach c $dc {
                if {$pin ne "*" && [dict get $c pin] ne $pin} { continue }
                lappend bounds [dict create check [dict get $c check] id "[check_id $c] [dict get $c check]" \
                    slack [expr {[dict get $c status] eq "measured" ? [dict get $c path slack] : ""}]]
            }
            set iv [eq_adjust_interval $bounds]
            set scope [expr {$pin eq "*" ? "common: all [string toupper $dir] pins (clock or common skew change)" : "pin $pin (per-pin data delay)"}]
            dict set intervals $dir [expr {$pin eq "*" ? "common" : $pin}] $iv
            set st [expr {![dict get $iv complete] ? "INCOMPLETE: not every check measured" : ([dict get $iv empty] ? "EMPTY: no single adjustment closes every check" : "feasible")}]
            lappend rec [list [string toupper $dir] $scope "[fmt [dict get $iv min]] .. [fmt [dict get $iv max]]" $st \
                [dict get $iv limiting_min] [dict get $iv limiting_max]]
        }
    }
    lappend rec [list "Note" "" "Intervals are arithmetic bounds on the measured slacks across both edges, every analysed corner and the reported speeds. They are not settings: no tap delay is assumed linear, no PHY configuration is scored, and no assignment is changed. Any change needs a new fit and a new report." "" "" ""]
    table "$R||Recommended Settings" {Direction Scope {Feasible d (ns)} Status {Limits Min (hold)} {Limits Max (setup)}} $rec

    # --- Interface Summary: result first, then effective configuration ----------------------
    set sum [summarize $checks $internal $issues]
    set rows {}
    lappend rows [list Result [dict get $sum verdict] "worst measured slack [fmt [dict get $sum worst]] ns (external [fmt [dict get $sum worst_external]], discovered internal [fmt [dict get $sum worst_internal]])"]
    lappend rows [list "External RGMII coverage" [expr {[dict get $sum external_complete] ? "complete" : "INCOMPLETE"}] [dict get $sum external_coverage]]
    foreach lk {{RX setup} {RX hold} {TX setup} {TX hold} {Internal setup} {Internal hold}} {
        if {[dict exists $limiting $lk]} {
            lassign [dict get $limiting $lk] v at
            lappend rows [list "Limiting $lk" "[fmt $v] ns" $at]
        }
    }
    # Window margin = worst setup slack + worst hold slack over every pin,
    # edge, corner and reported speed. The center shift is the d that equalises them.
    foreach dir {rx tx} {
        set iv [dict get $intervals $dir common]
        set label "[string toupper $dir] window"
        if {![dict get $iv complete]} {
            lappend rows [list $label INCOMPLETE "not every [string toupper $dir] check measured"]
            continue
        }
        set setup_w [dict get $iv max]
        set hold_w [expr {-[dict get $iv min]}]
        set margin [expr {$setup_w + $hold_w}]
        set center [expr {([dict get $iv min] + [dict get $iv max]) / 2.0}]
        lappend rows [list $label "[fmt $margin] ns margin" \
            "worst setup [fmt $setup_w] + worst hold [fmt $hold_w] ns; centered at d = [fmt $center] ns, leaving [fmt [expr {$margin / 2.0}]] ns each side[expr {$margin < 0 ? {; window closed: no common shift passes both} : {}}]"]
    }
    lappend rows [list Interface $ifc "rgmii_timing.tcl $::rgmii::library_version; parameters from $snapshot_origin scope"]
    lappend rows [list Device [project_value DEVICE] "family [project_value FAMILY]"]
    set ver unavailable
    catch {set ver $quartus(version)}
    lappend rows [list Quartus $ver "database written by [project_value LAST_QUARTUS_VERSION]"]
    lappend rows [list "Operating corners" [join [lmap oc $oc_list {get_operating_conditions_info -display_name $oc}] "; "] "all available corners analysed; the caller's corner is restored afterwards"]
    lappend rows [list Speeds "reported {$speeds}" "design {[dict get $m0 speeds]}; constrained in this context {[lsort -integer -decreasing [dict keys [dict get $entry speeds]]]}"]
    lappend rows [list "Edge relationship" [dict get $m0 edge_relationship] "setup rise->rise and fall->fall (multicycle 0); hold rise->fall and fall->rise"]
    foreach dir {rx tx} {
        set ph [dict get $m0 phy $dir]
        set vals [join [lmap {k v} [dict get $ph values] {expr {"phy.$dir.$k $v"}}] ", "]
        set d0 [io_delay $m0 $dir [lindex [dict get $m0 ${dir}_ports data] 0] rise]
        lappend rows [list "[string toupper $dir] PHY timing" "[dict get $ph model]: $vals" "[dict get $d0 equation]; every pin, both edges, every speed"]
    }
    lappend rows [list "Additional uncertainty" "RX setup/hold [dict get $m0 uncertainty rx setup]/[dict get $m0 uncertainty rx hold] ns; TX setup/hold [dict get $m0 uncertainty tx setup]/[dict get $m0 uncertainty tx hold] ns" "added with set_clock_uncertainty -add on top of the Quartus-derived uncertainty"]
    foreach r $cfg { lappend rows $r }
    foreach s $speeds {
        set m [dict get $models $s]
        foreach dir {rx tx} {
            set n 0 ; set bad 0
            foreach c $checks {
                if {[dict get $c speed] == $s && [dict get $c direction] eq $dir && [dict get $c status] eq "measured"} {
                    incr n
                    if {[llength [dict get $c problems]]} { incr bad }
                }
            }
            set vals [lsort -unique [lmap d [dict get $m io_delays] {expr {[dict get $d direction] eq $dir ? "[fmt [dict get $d max] 4]/[fmt [dict get $d min] 4]" : ""}}]]
            lappend rows [list "$s Mbps [string toupper $dir] I/O delays" "max/min [join [lsearch -all -inline -not -exact $vals {}] {, }] ns" \
                [expr {$bad ? "MISMATCH on $bad of $n measured paths (see issues)" : "effective delay, edges and relationship verified on $n measured paths"}]]
        }
    }
    foreach port $every {
        set b [dict get $m0 board $port]
        set loc [expr {[dict exists $fitted pins $port location] ? [dict get $fitted pins $port location] : "unavailable"}]
        set fch [expr {[dict exists $fitted pins $port delay_chain] ? [dict get $fitted pins $port delay_chain] : "unavailable"}]
        if {[dict get $requested status] ne "queried"} {
            set rq "unavailable ([dict get $requested reason])"
        } elseif {[dict exists $requested requests $port]} {
            set rq [join [dict get $requested requests $port] {; }]
        } else {
            set rq "none"
        }
        lappend rows [list "Pin $port" "board [fmt [lindex [dict get $b bounds] 0] 4]..[fmt [lindex [dict get $b bounds] 1] 4] ns ([dict get $b key])" "location $loc; requested delay chain: $rq; fitted delay chain: $fch"]
    }
    lappend rows [list "Management (MDIO/MDC)" "not constrained or checked by this library" ""]
    foreach i $issues {
        lappend rows [list "Issue ([dict get $i severity])" [dict get $i area] [dict get $i text]]
    }
    foreach r $rows { add_row_to_table -id $sid $r }

    return [dict create interface $ifc speeds $speeds report_folder $R panel_prefix $prefix \
        operating_conditions $oc_list issues $issues checks $checks internal $internal intervals $intervals \
        fitted $fitted requested $requested summary $sum verdict [dict get $sum verdict] worst_slack [dict get $sum worst] \
        deleted_panels $deleted]
}
