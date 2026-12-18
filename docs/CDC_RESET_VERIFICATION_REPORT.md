# RX synchronization and registered peripheral reset

## RTL changes

The reference RTL for this report is commit `3fd144e585555e4eb0dfe3ab0056326f82ce4648`, in this repository's `rtl/` directory. The separate `LAB_APB_UART` directory contains an older project snapshot and is not the source of these results.

- RX uses ordinary Verilog registers, without `async_reg` attributes. `rx_sync1` feeds only the D input of `rx_sync2`; receiver decisions use the second stage.
- `rx_sync2_d` stores the previous clock-cycle value of `rx_sync2`. `rx_sync2_d && !rx_sync2` detects a synchronized falling edge. It is an edge-history register, not an extra state-machine state. `rx_armed` qualifies acceptance of a new Start bit.
- A two-cycle validity pipeline prevents reset-initialized synchronizer values from qualifying idle while external RX remains low.
- `apb_regs.peripheral_rst_n` is a dedicated registered output. Hardware reset asserts it asynchronously; release and soft-reset changes occur on clock edges. It replaces the combinational `presetn & ~soft_rst` reset source. Soft reset remains two clock cycles, and repeated requests during it do not extend the pulse.

The synthesis-graph check confirms FF1 has no functional fanout and the peripheral reset is driven by a dedicated FF Q. Negative controls reject the previous RX and reset implementations. This is a targeted structural check, not a full commercial CDC/RDC or MTBF signoff. External `presetn` release must still meet the system reset timing contract.

## Flat implementation results

Only the flat implementation is evaluated here. Work on the separate five-macro implementation was stopped at the user's request. The Actions artifact name `sky130-macro` refers to the complete Tiny Tapeout tile; the measured design contains zero hard macro instances.

Fresh [RTL CI](https://github.com/TruongLuu10/SPI_APB_UART/actions/runs/50329298035) and [LibreLane / PPA CI](https://github.com/TruongLuu10/SPI_APB_UART/actions/runs/50329297928) both passed on the reference commit. The flow uses SKY130 HD, extracted routed parasitics, and OpenSTA 2.7.0.

| Quantity | Result | Conditions |
| --- | ---: | --- |
| Maximum tested UART baud | 1,562,500 bit/s | 25 MHz pclk, integer divisor 1, 16x tick, 8N1 |
| STA frequency limit, rounded down | 91.16 MHz | Minimum over 3 PVT x 3 RC corners |
| Limiting STA case | SS, 100 C, 1.60 V, max RC | Setup boundary period 10.969365 ns |
| Total power, TT | 0.500856 mW | 25 C, 1.80 V, nominal RC, 25 MHz |
| Total power, SS | 0.399982 mW | 100 C, 1.60 V, nominal RC, 25 MHz |
| Total power, FF | 0.583006 mW | -40 C, 1.95 V, nominal RC, 25 MHz |
| Die area | 17,954.7 um2 | Flat tile boundary |
| Core area | 16,493.3 um2 | Placement core |
| Standard-cell area after routing | 13,701.9 um2 | 1,223 standard cells |
| Mapped cell area after synthesis | 12,512.0 um2 | Yosys synthesis report |
| Minimum hold slack | +0.207395 ns | Minimum over the nine measured cases |
| Worst setup slack at 25 MHz | +29.030748 ns | Minimum over the nine measured cases |
| Final Magic / KLayout DRC | 0 / 0 | Final routed layout |
| LVS / antenna errors | 0 / 0 | Final routed layout |

Power is an estimate using global activity 0.1 and duty 0.5, without VCD/SAIF. These are three distinct PVT model results; SS/FF are evaluated with their Liberty libraries, not extrapolated from TT. They are not FPGA or silicon measurements.

Fmax is obtained by sweeping the clock period against extracted timing across all nine cases, while checking hold and minimum pulse requirements. Constraints are setup/hold uncertainty 0.5/0.1 ns, input/output delay max 4 ns / min 0 ns, propagated clock, and a false path from external reset. The result includes constrained I/O paths and applies to that interface contract. It does not establish maximum baud at that frequency: the UART baud test above was run at 25 MHz.

## Verification evidence

- All ten RTL CI targets passed, including Verilator lint, Yosys synthesis/check, structural checking, the existing unit suites, and two new focused tests.
- `cdc_reset_tb`: 20 checks, zero errors. Covers reset edge behavior, exact soft-reset width, ignored repeated requests, RX held low over reset, and recovery to a valid received frame.
- `uart_max_baud_tb`: 15,371 checks, zero errors; 1,025 TX frames and 1,024 RX frames. Uses an independent TX decoder and RX driver, all 256 byte values, and four RX start phases.

The maximum-baud test drives the UART core through APB. It establishes the tested UART bit rate for 8N1, not continuous end-to-end SPI-to-UART throughput or every UART format at that rate.

The supplied public/encrypted-hidden suite passed **128/128 distinct testcases with seed 1**: 20 public and 108 hidden, using Questa Altera Starter 2025.2. Public tests additionally passed 60/60 runs over seeds 1, 7, and 2026. These repeat runs are not additional distinct testcases. The external suite is unchanged; only aggregate results and input hashes are stored here, not its source.

Routed GLS passed **16/16 functional checks at each of three representative PVT/RC combinations**: TT/nom RC with typical SDF, SS/max RC with maximum SDF, and FF/min RC with minimum SDF. Each corner annotated 2,178 timing checks, with zero reported timing violations. These three GLS cases are separate from the exhaustive nine-case STA sweep.

GLS is not warning-free. The retained final logs show constant-output interconnect annotations replaced by destination-port annotations (`vsim-SDF-16107`) and an SS output-driver annotation warning (`vsim-SDF-3438`): 17/18/17 warnings for TT/SS/FF. Initial optimization also reported unused tie-cell/clock-load outputs (`vopt-2685/2718`); cached optimized loads omit those messages. The runner rejects unexpected warning codes. Review the logs when using different netlists or model versions.

The generated PDK port declarations require Questa compatibility suppression of diagnostic 2892, limited to external models. The unused `lpflow_bleeder_1` timing model has an invalid path to a supply; its own include guard excludes that model after checking it is absent from the design. DUT/netlist errors are not suppressed, used-cell model timing blocks are unchanged, and simulation timing checks are enabled.

No results from the discontinued five-macro run are included.

## Reproduction

From the repository root, in PowerShell with Questa on PATH and the supplied suite available externally:

```powershell
python ci/run_questa_batch.py --suite /path/to/public_hidden_suite --seeds 1
python ci/run_routed_gls.py --run-dir /path/to/fresh_flat_run --pdk-models /path/to/sky130_sim_models --out build/ci/plain_gls
```

The public/hidden runner uses supported `vsim -nocvg` because Questa Starter lacks the functional-covergroup license. Functional checkers and assertions remain enabled. It reloads the design for each test and seed; the source suite is not modified or redistributed. The local supplied hidden suite is distinct from an instructor's remote grading service.

The GLS runner requires `primitives.v` and `sky130_fd_sc_hd.v` in the PDK-model directory. It checks successful SDF annotation, nonzero timing-check count, functional checks, and absence of reported timing violations. Run Questa simulations serially with the single-session Starter license.

For a new flat flow in a WSL/Nix EDA environment:

```bash
python3 ci/run_local_layout.py --pdk-root /path/to/pdk-version --support-root /path/to/tt-support-tools --tag cdc_reset_flat
python3 ci/measure_ppa.py --run-dir build/ci/fresh_layout/runs/cdc_reset_flat --out build/ci/ppa_recheck
```

Use the support-tools revision and LibreLane revision pinned in `.github/workflows/gds.yml`. Do not combine a new netlist with an old SPEF/SDF or reuse historical `layout/final` results as evidence for this RTL.
