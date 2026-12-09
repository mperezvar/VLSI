# 6. SKY130 logic synthesis with Podman and Yosys

## 6.1 Scope

The flow converts the SoC RTL into a flattened standard-cell netlist for `sky130_fd_sc_hd` using Liberty TT, 25 °C, 1.80 V. It is not a complete LibreLane place-and-route flow: no floorplan, routing, extracted parasitics, SDF or static timing sign-off. The image provides Yosys and ABC; LibreLane itself is not invoked. The Flash/RAM models and `tb_cocotb` are excluded from synthesis.

## 6.2 Prepare container and PDK

From repository root:

```bash
export VLSI_ROOT="$PWD"
export PDK_REV=0fe599b2afb6708d281543108caf8310912f54af
export PDK_VERSION="$HOME/.volare/volare/sky130/versions/$PDK_REV"
export LIB_REL=sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
export IMAGE_SYNTH=ghcr.io/librelane/librelane:2.4.2

podman pull "$IMAGE_SYNTH"
# Verify the already-installed PDK used by this flow:
ls -ld "$PDK_VERSION"
test -r "$PDK_VERSION/$LIB_REL" || { echo 'Missing pinned SKY130 Liberty'; exit 1; }
podman image inspect "$IMAGE_SYNTH" --format '{{.Id}}'
```

If the PDK is missing, install that exact revision using your Volare installation (for example `volare enable --pdk sky130 "$PDK_REV"` in an environment containing Volare and configured for this PDK root). Verify the actual directory and Liberty file afterwards; the supplied environment records the installed PDK, not the command originally used to download it. Do not substitute a different PDK or corner when comparing area. `podman --cgroup-manager=cgroupfs` was used to work around a `crun`/systemd cgroup I/O error in the original system. Use `-v ...:ro` for the PDK and writable repository mount.

## 6.3 Prepare synthesis script

The historical script is `build/post_sintesis_completo/sintetizar_completo.ys`. The recorded Git commit `febe120` tracks a reproducible flow, but the exact tracked script path is not established by the supplied commit log. Find it with `git ls-files '*sintetizar_completo.ys'`. The following script is reproduced verbatim from `post_sintesis.zip`; save it in the historical path if it is not already available.

```bash
mkdir -p build/post_sintesis_completo
```

```tcl
# RTL sources
read_verilog femtoRV/OpenLane/src/femtorv32_quark_un_irq.v
read_verilog femtoRV/OpenLane/src/MappedSPI.v
read_verilog femtoRV/OpenLane/src/perip_uart.v
read_verilog femtoRV/OpenLane/src/uart.v
read_verilog femtoRV/OpenLane/src/perip_i2c.v
read_verilog femtoRV/OpenLane/src/femto.v

# Match the RTL cocotb testbench (25 MHz for I2C).
# UART retains its existing hard-coded parameters in femto.v.
chparam -set CLK_FREQ 25000000 femto

# Select top module
hierarchy -check -top femto

# Keep the bus observation points used by RV32I and I2C tests.
select -assert-count 3 femto/w:mem_address femto/w:mem_wmask femto/w:mem_wdata
setattr -set keep 1 femto/w:mem_address femto/w:mem_wmask femto/w:mem_wdata

# Logic synthesis
synth -top femto -flatten -noabc

# Structural verification
check -assert

# Verify absence of latches
select -assert-none t:$dlatch t:$adlatch t:$dlatchsr t:$_DLATCH_*

# Technology mapping
dfflibmap -liberty /pdk/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib

abc -liberty /pdk/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib

clean

# Final statistics
stat -liberty /pdk/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib

# Generate post-synthesis netlist
write_verilog -noattr -noexpr -nohex -nodec build/post_sintesis_completo/femto_sky130.v
```

### Why these stages are needed

| Stage | Purpose |
|---|---|
| `read_verilog` | Read actual CPU, SPI, UART and I²C RTL (not memory models) |
| `chparam -set CLK_FREQ 25000000 femto` | Match I²C timing to the 25 MHz RTL testbench |
| `hierarchy -check -top femto` | Elaborate and check the chosen top |
| `select -assert-count 3` / `setattr -set keep 1` | Require and retain the three CPU bus observation points |
| `synth -top femto -flatten -noabc` | Synthesize generic logic and flatten hierarchy; defer cell mapping |
| `check -assert` | Fail on structural problems |
| `select -assert-none ...` | Check for specified inferred latch cell types |
| `dfflibmap` | Map flip-flops using the Liberty library |
| `abc` | Map combinational logic to standard cells |
| `clean` / `stat -liberty` | Remove unused logic and report cell statistics and area |
| `write_verilog` | Produce structural Verilog for functional gate simulation |

No `-DBENCH` is passed to `read_verilog`, so the synthesizable design excludes the RTL debug printing block. The `CLK_FREQ` parameter change does not change the UART hard-coded clock parameter (see chapter 3). The script keeps internal observation nets, not physical debug ports.

## 6.4 Execute synthesis

```bash
cd "$VLSI_ROOT"
set -o pipefail
podman --cgroup-manager=cgroupfs run --rm \
    -v "$VLSI_ROOT:/work" \
    -v "$PDK_VERSION:/pdk:ro" \
    -w /work "$IMAGE_SYNTH" \
    yosys -s build/post_sintesis_completo/sintetizar_completo.ys \
          -l build/post_sintesis_completo/yosys.log
```

This is the historical invocation, with the image name in a variable. `--rm` removes the temporary container; the netlist and log remain on the mounted repository. If Podman reports permissions, check mounts and local security configuration; do not run a privileged container as a routine workaround. If a script fails, stop before simulating an older netlist.

## 6.5 Inspect the output

```bash
OUT=build/post_sintesis_completo
ls -lh "$OUT/femto_sky130.v" "$OUT/yosys.log"
grep -E 'Yosys |Found and reported|Chip area|Number of cells:|Warnings:' "$OUT/yosys.log"
grep -inE 'no driver|undriven|ERROR:' "$OUT/yosys.log" || true
grep -nE 'wire.*mem_(address|wmask|wdata)' "$OUT/femto_sky130.v" | head -20
grep -m 5 'sky130_fd_sc_hd__' "$OUT/femto_sky130.v"
sha256sum "$OUT/femto_sky130.v" "$OUT/sintetizar_completo.ys"
```

The final supplied log shows three `Found and reported 0 problems` messages and `Chip area ... 73207.712000`. It still has 26 unique warnings (234 total), mainly unsupported Liberty pin expressions during FF mapping and ABC multi-output/combinational messages; it is not warning-free. The earlier pre-IRQ log shows an undriven `CPU.interrupt_request`. The correction is `.interrupt_request(1'b0)` in `femto.v`. The final script checks structure, but it does not constitute formal equivalence or timing closure. See [results](13_verification_results.md).

**Sources:** `post_sintesis.zip/sintetizar_completo.ys`, `yosys.log`, `yosys_pre_irq.log`, netlist, environment report and interrupt diff.
