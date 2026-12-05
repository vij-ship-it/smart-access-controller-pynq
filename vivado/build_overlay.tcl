# =============================================================================
# build_overlay.tcl - PYNQ-Z2 bitstream for the PC dashboard.
# Block design: Zynq PS (Linux + Python) --AXI GP0--> sac_overlay_top (module
# reference) --> buttons, switches, LEDs. FCLK_CLK0 = 100 MHz.
#   Vivado Tcl Console:  cd <folder>/vivado ; source build_overlay.tcl
#   or:                  vivado -mode batch -source build_overlay.tcl
# Output: board/sac.bit and board/sac.hwh  (copy both to the PYNQ-Z2)
# =============================================================================
set root [file normalize [file join [file dirname [info script]] ..]]
set out  [file join $root build]
file mkdir $out

create_project sac_overlay [file join $out sac_overlay] -part xc7z020clg400-1 -force
add_files [glob [file join $root rtl *.v]]
add_files -fileset constrs_1 [file join $root constraints pynq_z2_overlay.xdc]
update_compile_order -fileset sources_1

# ---------------- block design ----------------
create_bd_design sac
set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7 ps7]
set_property -dict [list \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100} \
    CONFIG.PCW_USE_M_AXI_GP0 {1} \
    CONFIG.PCW_EN_CLK0_PORT {1} \
    CONFIG.PCW_EN_RST0_PORT {1}] $ps
apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 \
    -config {make_external "FIXED_IO, DDR" apply_board_preset "0" Master "Disable" Slave "Disable"} $ps

create_bd_cell -type module -reference sac_overlay_top sac_0

apply_bd_automation -rule xilinx.com:bd_rule:axi4 \
    -config {Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/ps7/M_AXI_GP0} Slave {/sac_0/S_AXI} ddr_seg {Auto} intc_ip {New AXI Interconnect} master_apm {0}} \
    [get_bd_intf_pins sac_0/S_AXI]

# board pins
create_bd_port -dir I -from 3 -to 0 btn
create_bd_port -dir I -from 1 -to 0 sw
create_bd_port -dir O -from 3 -to 0 led
connect_bd_net [get_bd_ports btn] [get_bd_pins sac_0/btn]
connect_bd_net [get_bd_ports sw]  [get_bd_pins sac_0/sw]
connect_bd_net [get_bd_ports led] [get_bd_pins sac_0/led]
foreach p {led4_r led4_g led4_b led5_r led5_g led5_b} {
    create_bd_port -dir O $p
    connect_bd_net [get_bd_ports $p] [get_bd_pins sac_0/$p]
}

# fixed address 0x43C0_0000 (sac_server.py looks it up in the .hwh anyway)
assign_bd_address
set seg [get_bd_addr_segs -of_objects [get_bd_addr_spaces ps7/Data] -filter {NAME =~ "*sac_0*"}]
if {[llength $seg] == 1} {
    set_property range  4K         $seg
    set_property offset 0x43C00000 $seg
}

validate_bd_design
save_bd_design

set wrapper [make_wrapper -files [get_files sac.bd] -top]
add_files -norecurse $wrapper
set_property top sac_wrapper [current_fileset]
update_compile_order -fileset sources_1

# ---------------- build ----------------
launch_runs synth_1 -jobs 4
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} { error "Synthesis failed, see the synth_1 log" }
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} { error "Implementation failed, see the impl_1 log" }

# ---------------- outputs for PYNQ: sac.bit + sac.hwh ----------------
set bit [lindex [glob [file join $out sac_overlay sac_overlay.runs impl_1 *.bit]] 0]
set hwh [lindex [glob -nocomplain \
    [file join $out sac_overlay sac_overlay.gen sources_1 bd sac hw_handoff sac.hwh] \
    [file join $out sac_overlay sac_overlay.srcs sources_1 bd sac hw_handoff sac.hwh]] 0]
file copy -force $bit [file join $root board sac.bit]
file copy -force $hwh [file join $root board sac.hwh]
open_run impl_1
report_utilization -file [file join $out overlay_utilization.txt]
report_timing_summary -file [file join $out overlay_timing.txt]
puts "DONE: board/sac.bit and board/sac.hwh are ready to copy to the PYNQ-Z2"
