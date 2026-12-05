# =============================================================================
# build_standalone.tcl - PYNQ-Z2 bitstream WITHOUT the processor.
# Use the board's buttons, switches and LEDs only (no SD card, no dashboard).
#   Vivado Tcl Console:  cd <folder>/vivado ; source build_standalone.tcl
#   or:                  vivado -mode batch -source build_standalone.tcl
# Output: build/sac_standalone.bit  (program it from Hardware Manager, JP1 = JTAG)
# =============================================================================
set root [file normalize [file join [file dirname [info script]] ..]]
set out  [file join $root build]
file mkdir $out

create_project sac_standalone [file join $out sac_standalone] -part xc7z020clg400-1 -force
add_files [glob [file join $root rtl *.v]]
add_files -fileset constrs_1 [file join $root constraints pynq_z2_standalone.xdc]
set_property top sac_pynq_top [current_fileset]
update_compile_order -fileset sources_1

launch_runs synth_1 -jobs 4
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} { error "Synthesis failed, see the synth_1 log" }
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} { error "Implementation failed, see the impl_1 log" }

file copy -force [file join $out sac_standalone sac_standalone.runs impl_1 sac_pynq_top.bit] [file join $out sac_standalone.bit]
open_run impl_1
report_utilization -file [file join $out standalone_utilization.txt]
report_timing_summary -file [file join $out standalone_timing.txt]
puts "DONE: [file join $out sac_standalone.bit]"
