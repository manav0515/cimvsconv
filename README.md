# cimvsconv
RTL design, verification and Synopsys Design Compiler synthesis comparison of a 16x16 ternary Compute-in-Memory (CIM) array against a conventional separate-memory, shared-MAC architecture. Verilog, VCS, SAED32.

# Ternary Compute-in-Memory vs Conventional Architecture

RTL design, verification and synthesis comparison of a parallel **ternary Compute-in-Memory (CIM)** array against a **conventional architecture** (separate weight memory + FSM controller + one shared MAC), both computing the same 16×16 ternary matrix-vector product.

Minor project, Department of Electronics and Communication Engineering, School of Technology, Pandit Deendayal Energy University (PDEU), Gandhinagar, AY 2026-2027.

## What this project does

Both designs compute

```
Y[c] = sum over r = 0..15 of W[c][r] * A[r],   c = 0..15
```

with the same ternary encoding, weight matrix, activation vectors, reset behaviour, library and clock constraint.

| Code | Value |
|------|-------|
| `00` | 0 |
| `01` | +1 |
| `10` | -1 |
| `11` | invalid, treated as 0 (weights and activations) |

Each result is a signed 6-bit value (range -16 to +16). The 16 results are packed into a 96-bit bus: `out_flat[6*c +: 6] = Y[c]`.

### Architectures

| | CIM (`imc_top`) | Conventional (`conv_top`) |
|---|---|---|
| Weight storage | 256 x 2-bit flops, 16 distributed arrays | 256 x 2-bit flops, one array + 256:1 read mux |
| MAC units | 256 multipliers + 16 adder trees | 1 shared MAC |
| Parallelism | 256 products per clock | 1 product per clock |
| Latency | 2 clocks | 257 clocks |
| Clocks per vector (streaming) | 1 | 259 |
| Weight read | all 512 bits in parallel | one 2-bit word per clock |

The CIM design is weight-stationary: weights never move during computation. The conventional design reads one weight per clock, selects the matching activation, multiplies and accumulates, repeats for 16 weights per column, then for all 16 columns.

## Repository structure

```
.
├── rtl/
│   ├── cim/                    # existing CIM design (unchanged)
│   │   ├── imc_top.v
│   │   ├── compute_column.v
│   │   ├── weight_memory.v
│   │   └── mult_unit.v
│   └── conventional/           # new baseline design
│       ├── conv_top.v
│       ├── conv_weight_memory.v
│       ├── conv_controller.v
│       ├── conv_mac.v
│       └── conv_out_reg.v
├── tb/
│   ├── tb_imc.v                # CIM testbench
│   └── tb_conv.v               # conventional testbench (self-checking)
├── syn/
│   ├── dc_imc.tcl              # Design Compiler script, CIM
│   └── dc_conv.tcl             # Design Compiler script, conventional
├── reports/                    # Design Compiler reports (area, timing, power, QoR)
├── docs/                       # project report, presentation, figures
└── README.md
```

## Conventional design: modules

| Module | Role |
|---|---|
| `conv_top` | Top level: activation buffer, 16:1 activation mux, wiring |
| `conv_weight_memory` | 256 x 2-bit flop array, write address `{col_sel, w_addr}`, one synchronous read port |
| `conv_controller` | FSM (`IDLE`, `RUN`, `DRAIN`, `DONE`), 8-bit address counter, stage-2 pipeline register |
| `conv_mac` | Shared ternary multiplier + 6-bit signed accumulator |
| `conv_out_reg` | 16 x 6-bit output storage with column write enable |

### Interface

Same as the CIM design (`clk`, `rst_n`, `we`, `w_addr[3:0]`, `w_data[1:0]`, `col_sel[3:0]`, `act_flat[31:0]`, `out_flat[95:0]`), plus:

- `start` (input): launches one computation
- `busy`, `done` (outputs): `done` is high for one cycle when `out_flat` is valid

Behaviour that differs from the CIM design (documented, CIM source is not modified):

- `act_flat` is latched once at `start` and held for all 256 steps (CIM samples it every clock).
- Writes and `start` are ignored while `busy`.
- `out_flat` fills one column at a time and is valid when `done` is high.
- Latency is 257 clocks from the start edge to a valid result; back-to-back interval is 259 clocks.

## Verification

`tb_conv.v` is self-checking. It compares all 16 outputs of every vector with an independent reference model that counts the +1 and -1 products separately (it does not reuse the RTL sign rule). It also checks latency, `busy`/`done`, write protection while busy, and asynchronous reset in the middle of a computation.

Test cases: all-zero weights, all +1, all -1, alternating +1/-1, random weights, random activations at 0/25/50/75/90 % sparsity, invalid code `11`, weight reload and reset during operation. A mutation build (`+define+INJECT_BUG`) flips the sign rule and must print `FAIL`.

### Run the simulations (Synopsys VCS)

```bash
# Conventional design
vcs -full64 -timescale=1ns/1ps \
    rtl/conventional/*.v tb/tb_conv.v -o simv_conv
./simv_conv | tee conv_func.log

# CIM design (tb_imc.v uses SystemVerilog constructs)
vcs -full64 -sverilog -timescale=1ns/1ps \
    rtl/cim/*.v tb/tb_imc.v -o simv_imc
./simv_imc | tee imc_func.log

grep TB_RESULT conv_func.log imc_func.log

# Mutation check (must print FAIL)
vcs -full64 -timescale=1ns/1ps +define+INJECT_BUG \
    rtl/conventional/*.v tb/tb_conv.v -o simv_conv_bug
./simv_conv_bug | grep TB_RESULT
```

### Switching activity (SAIF) for power

Use the same clock period as synthesis so the SAIF matches the constraint:

```bash
vcs -full64 -timescale=1ns/1ps +define+CLK_PERIOD=3.5 \
    rtl/conventional/*.v tb/tb_conv.v -o simv_conv
vcs -full64 -sverilog -timescale=1ns/1ps +define+CLK_PERIOD=3.5 \
    rtl/cim/*.v tb/tb_imc.v -o simv_imc

for SP in 0 25 50 75 90; do
  ./simv_conv +POWER +SP=$SP +SAIF=conv_sp$SP.saif
  ./simv_imc  +POWER +SP=$SP +SAIF=imc_sp$SP.saif
done
```

## Synthesis (Synopsys Design Compiler)

Both designs use the same script apart from the design name, file list and SAIF instance path. Edit `LIB_DIR` / `LIB_FILE` / `search_path` in the scripts for your machine.

```bash
mkdir -p reports
CLK=3.5 SP=50 dc_shell -f syn/dc_conv.tcl | tee dc_conv.log
CLK=3.5 SP=50 dc_shell -f syn/dc_imc.tcl  | tee dc_imc.log
```

| Setting | Value |
|---|---|
| Tool | Synopsys Design Compiler W-2024.09, `compile_ultra` |
| Library | SAED 32 nm RVT, `saed32rvt_tt0p78vn40c` |
| Clock | 3.5 ns, uncertainty 0.05 ns |
| I/O | input/output delay 0.2 ns, load 0.02 |
| Power | `report_power` with SAIF back-annotation (PrimeTime PX not used) |

Extract the results:

```bash
grep -H "Total cell area" reports/*_area.rpt
grep -H -E "slack|data arrival" reports/*_timing.rpt | head
grep -H -E "Total Dynamic Power|Cell Leakage Power" reports/*_power.rpt
```

## Results (3.5 ns, SAED32 RVT, tt0p78vn40c)

| Metric | CIM | Conventional |
|---|---|---|
| Total cell area (um^2) | 10,988.93 | 8,630.48 |
| Combinational area (um^2) | 6,432.13 | 3,884.08 |
| Sequential area (um^2) | 4,556.80 | 4,746.39 |
| Number of cells | 3,026 | 2,457 |
| Critical path (ns) | 2.54 | 2.45 |
| Slack at 3.5 ns (ns) | +0.81 | +0.89 |
| Latency (clocks) | 2 | 257 |
| Throughput (million vectors/s) | 285.7 | 1.10 |

## Architectures

| CIM (imc_top) | Conventional (conv_top) |
|---|---|
| ![CIM architecture](docs/figures/Figure_02_CIM_top_architecture_imc_top.png) | ![Conventional architecture](docs/figures/Figure_06_Conventional_architecture_conv_top.png) |

### Conventional controller (FSM and timeline)

![Controller FSM and timeline](docs/figures/Figure_08_Controller_FSM_and_timeline.png)

## Functional simulation

### CIM design
![CIM waveform](docs/figures/Figure_10_Waveform_IMC_architecture.png)

### Conventional design
![Conventional waveform](docs/figures/Figure_11_Waveform_conventional_architecture.png)

## Results

### Area
![Area comparison](docs/figures/Figure_09_Area_comparison.png)

### Latency and throughput
![Latency and throughput](docs/figures/Figure_12_Latency_and_throughput_comparison.png)

## Schematics (Verdi / gate level)

| CIM (imc_top) | Conventional (conv_top) |
|---|---|
| ![imc_top gate-level](docs/figures/Figure_03_Gate_level_schematic_imc_top.png) | ![conv_top RTL](docs/figures/Figure_07_RTL_schematic_conv_top.png) |

More figures (methodology flow, compute_column structure, power and energy) are in [`docs/figures`](docs/figures).

Summary:

- The conventional design is about 21 % smaller in cell area; the saving is almost entirely combinational (one MAC instead of 256 multipliers and 16 adder trees).
- Both designs meet timing at 3.5 ns with a similar critical path, so frequency does not differ meaningfully.
- CIM gives 259x higher throughput (2 clocks vs 257 clocks per vector).
- Energy per vector favours CIM even though its power is higher, because it finishes the same work much faster.

### Power and energy (preliminary)

| Component (uW) | CIM | Conventional |
|---|---|---|
| Switching | 94.82 | 12.92 |
| Internal | 1430 | 737.86 |
| Leakage | 20.1 | 14.7 |
| Total | 1540 | 765.4 |

Estimated energy per vector: about 5.4 pJ (CIM) vs about 694 pJ (conventional).

**Caveat:** these power numbers are preliminary. The CIM SAIF was recorded with a 2 ns simulation clock while synthesis used 3.5 ns, and the conventional report warns of unannotated primary inputs. Regenerate both SAIF files with `+define+CLK_PERIOD=3.5`, verify the annotation in the Design Compiler log and rerun before relying on the exact figures. The qualitative conclusion (CIM lower energy per vector) holds even if CIM power were 40 % lower.

## Limitations

- Weights are flip-flops in both designs; no SRAM macro or analog CIM cell is modelled.
- Power is a pre-layout Design Compiler estimate with a wire-load model, not signoff power.
- One corner and one clock period; maximum frequency is estimated from slack, not from a clock sweep.
- No place-and-route, clock tree or routing parasitics.

## Future work

- Final SAIF-based power and energy numbers; clock sweep for real Fmax.
- Intermediate designs (for example one MAC per column) to map the area-throughput-energy trade-off.
- SRAM-based weight storage, physical implementation, sparsity-based clock/operand gating.

## References

1. M. Horowitz, "Computing's energy problem (and what we can do about it)," ISSCC, 2014.
2. A. Sebastian et al., "Memory devices and applications for in-memory computing," Nature Nanotechnology, 15, 529-544, 2020.
3. F. Li et al., "Ternary Weight Networks," arXiv:1605.04711, 2016.
4. S. Jain, S. K. Gupta, A. Raghunathan, "TiM-DNN: Ternary in-memory accelerator for deep neural networks," IEEE TVLSI, 2020.

## Authors

- Manav P. Prajapati (23BEC189)
- Achyut Bhanderi (23BEC143)

Guide: Dr. Ankur Changela, Asst. Professor, Department of Electronics and Communication Engineering, PDEU.
