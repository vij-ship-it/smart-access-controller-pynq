#!/bin/sh
# Compile and run every testbench with Icarus Verilog.
# Usage: sh run_all.sh      (needs iverilog + vvp; view .vcd files in GTKWave)
set -e
mkdir -p sim
for tb in tb/tb_*.v; do
    name=$(basename "$tb" .v)
    iverilog -g2005 -o sim/$name rtl/*.v "$tb"
    (cd sim && vvp -n $name | grep -v "VCD info" | grep -v '\$finish')
done
