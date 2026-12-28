#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
command -v iverilog >/dev/null || { echo 'Icarus Verilog is not installed'; exit 1; }
mkdir -p sim_results
# Elaborate the complete DE2 top-level with strict Verilog-2001 syntax.
iverilog -g2001 -I rtl -s airink_de2 -o sim_results/airink_de2.vvp rtl/*.v
iverilog -g2001 -I rtl -s tb_airink -o sim_results/tb_airink.vvp rtl/rv32_muldiv.v rtl/rv32im_core.v rtl/airink_soc.v tests/tb_airink.v
vvp sim_results/tb_airink.vvp | tee sim_results/tb_airink.log

grep -qx PASS sim_results/tb_airink.log
! grep -q "^FAIL" sim_results/tb_airink.log
