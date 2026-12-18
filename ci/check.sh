#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/build/ci"
mkdir -p "$out"
top=tt_um_hust_apb_uart
extension=v
mapfile -t files < <(sed 's/\r$//; /^$/d; s|^|rtl/|' rtl/rtl.f)
case "$1" in
  lint)
    # The SPI wrapper leaves debug outputs and internal probes unused.
    verilator --lint-only -Wall -Wno-PINCONNECTEMPTY -Wno-UNUSEDSIGNAL --top-module "$top" "${files[@]}" 2>&1 | tee "$out/lint.log"
    yosys -ql "$out/synthesis.log" -p "read_verilog ${files[*]}; synth -top $top; check -assert; stat"
    python3 ci/check_cdc_reset_structure.py
    exit 0 ;;
  cdc_reset_tb) ok='CDC_RESET_SUMMARY checks=[1-9][0-9]* errors=0'; extension=sv ;;
  uart_max_baud_tb) ok='MAX_BAUD_SUMMARY .*checks=[1-9][0-9]* errors=0 baud=1562500'; extension=sv ;;
  spi2apb_tb) ok='SUMMARY bridge checks=[1-9][0-9]* errors=0 ' ;;
  tt_um_hust_apb_uart_tb) ok='SUMMARY wrapper checks=[1-9][0-9]* errors=0 ' ;;
  apb_uart_spec_matrix_tb) ok='SPEC_MATRIX_SUMMARY .*checks=[1-9][0-9]* errors=0$' ;;
  baud_gen_tb) ok='100% VERIFICATION SUCCESSFUL' ;;
  apb_regs_tb|uart_tx_rx_tb|apb_uart_tb) ok='ALL [1-9][0-9]* .*PASSED PERFECTLY' ;;
  *) echo "Unknown test $1" >&2; exit 2 ;;
esac
tb=$1
shift
if [[ $tb == baud_gen_tb ]]; then cp dv/unit_tb/baudrate.hex "$out/"; fi
iverilog -g2012 -DCI_WAVES -I dv/unit_tb -s "$tb" -o "$out/$tb.vvp" "${files[@]}" "dv/unit_tb/$tb.$extension"
cd "$out"
timeout 600 vvp -N "$tb.vvp" "$@" > "$tb.log" 2>&1 || { tail -40 "$tb.log"; exit 1; }
tail -12 "$tb.log"
grep -Eq "$ok" "$tb.log" || { echo "Missing success summary for $tb" >&2; exit 1; }
