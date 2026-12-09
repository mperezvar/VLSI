# 5. Reproducible RTL simulation

## 5.1 Recorded toolchain

| Tool | Recorded version |
|---|---|
| OS | Debian GNU/Linux 13 (trixie), 13.8, x86_64 |
| Python | 3.13.5 in environment report; simulator log reports 3.13.8 |
| Cocotb | 2.1.0 |
| Icarus Verilog / vvp | 12.0 stable |
| RISC-V GCC | 14.2.0+19 (`riscv64-unknown-elf-gcc`) |
| Clang | 19.1.7 |
| GTKWave | 3.3.121 |
| Podman | 5.4.2 |
| LibreLane image | `ghcr.io/librelane/librelane:2.4.2`, recorded ID `a9e1d353733a` |
| Yosys (in image) | 0.46, `e97731b9dda91fa5fa53ed87df7c34163ba59a41` |
| SKY130 PDK | `0fe599b2afb6708d281543108caf8310912f54af` |

Python package list: `cocotb==2.1.0`, `find_libpython==0.5.1`, `iniconfig==2.3.1`, `packaging==26.4`, `pluggy==1.7.0`, `Pygments==2.21.0`, `pytest==9.2.0`. Exact patch versions may differ across machines; record the interpreter actually selected by `cocotb-config` and the simulation startup log.

## 5.2 Get the sources and environment

```bash
sudo apt update
sudo apt install -y git make python3 python3-venv iverilog gtkwave \
    gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf clang lld llvm podman

# Use an existing checkout instead of cloning again, if available.
git clone -b spi-nuevo https://github.com/mperezvar/VLSI.git VLSI_Optimizado
cd VLSI_Optimizado
export VLSI_ROOT="$PWD"
git rev-parse HEAD
git status --short

cd cocotb
python3 -m venv .venv
source .venv/bin/activate
python -m pip install cocotb==2.1.0
cocotb-config --version
iverilog -V
riscv64-unknown-elf-gcc -print-multi-lib
```

Package installation is a proposed Debian setup command, not a captured installation log. If the pinned Cocotb release is not on the configured package index, use the same wheel/source distribution as the original environment; do not silently change APIs or simulator versions. Check `rv32i/ilp32` in GCC multilib output. The application and monitor files were not yet tracked in the recorded snapshot; copy the validated files into their paths before using the application commands.

## 5.3 Testbench structure

`cocotb/tb_cocotb.v` (`timescale 1ns/1ps`) instantiates `femto #(.CLK_FREQ(25000000)) uut`, `spiflash flash0`, `spiram flashram0`, and the resolved I²C bus with slave enables. Python tests generate a 40 ns clock, assert reset low for five rising edges, then release around a falling edge (I²C and UART wait 1 ns after it). RXD idle high, slave sink enables default low. Cocotb controls input pins via VPI and observes the design.

The observation point is:

```verilog
wire resultado_valido = uut.wr && (uut.mem_address == 32'h00400008);
wire [31:0] resultado = uut.mem_wdata;
```

The Makefile uses Icarus, `TOPLEVEL=tb_cocotb`, `TOPLEVEL_LANG=verilog`; includes the six SoC RTL files and two memory models; flags `-DBENCH -DSIM`; firmware is selected with `IMAGE` → `+firmware=...`. `BENCH` prints any UART-region write via `$write("%c", mem_wdata[7:0])`, including control values, so the log can contain NULs. This is not physical TXD decoding; use `grep -a` for logs. RTL VCD is always `cocotb_femto.vcd`, full hierarchy, and is overwritten by each run. `VCD=` is only supported by the complete post-synthesis Makefile.

## 5.4 Rebuild independent firmware images

**Important verified discrepancy:** in the supplied archive `firmware_flash.hex` and `firmware_uart.hex` are byte-identical (428 bytes). The correct RV32I image is `firmware_flash.rv32i.hex`, 4096 lines. Do not use the default image for the RV32I scoreboard. The original `make firmware` also runs an older `fix_shift.py` conversion and overwrites `firmware_flash.hex`; it is not needed here.

Use the following explicit build recipe from `cocotb/` (a reproducible alternative to the original Makefile; it uses the same Clang flags). It preserves separate images and pads them with FF using the supplied `bin_to_hex.py`.

```bash
set -e
build_asm() {
    local src="$1" stem="$2" image="$3"
    clang --target=riscv32-unknown-elf -march=rv32i -mabi=ilp32 \
        -nostdlib -fuse-ld=lld -Wl,--image-base=0 \
        -Wl,-Ttext=0 -Wl,--no-relax -o "$stem.elf" "$src"
    llvm-objcopy -O binary "$stem.elf" "$stem.bin"
    python3 bin_to_hex.py "$stem.bin" "$image"
    riscv64-unknown-elf-objdump -d "$stem.elf" > "$stem.lst"
}
build_asm program.S program firmware_flash.rv32i.hex
build_asm program_uart.S program_uart firmware_uart.hex
build_asm program_i2c.S program_i2c firmware_i2c.hex
wc -l firmware_flash.rv32i.hex firmware_uart.hex firmware_i2c.hex
```

The original I²C-specific target `make firmware_i2c` is also valid; unlike `make firmware`, it does not overwrite the RV32I/UART images. The converter currently pads to 4096 bytes. The supplied UART and I²C images are shorter (428/348 lines) and work when the accessed address range is initialized. Rebuilding yields padded files, which avoids `$readmemh` warnings. Inspect the disassembly: first four instructions must be NOPs, `_start=0`, RV32I `AUIPC` expected at `0xC4` for both test programs. If you alter firmware layout or operands, update the scoreboard.

## 5.5 Run all three RTL tests

```bash
cd "$VLSI_ROOT/cocotb"
source .venv/bin/activate
set -o pipefail
make sim COCOTB_TEST_MODULES=test_rv32i IMAGE=firmware_flash.rv32i.hex \
    2>&1 | tee debug_rv32i_pre.log
cp cocotb_femto.vcd pre_test_rv32i.vcd
cp results.xml results_pre_test_rv32i.xml

make sim COCOTB_TEST_MODULES=test_uart IMAGE=firmware_uart.hex \
    2>&1 | tee debug_uart_pre.log
cp cocotb_femto.vcd pre_test_uart.vcd
cp results.xml results_pre_test_uart.xml

make sim COCOTB_TEST_MODULES=test_i2c IMAGE=firmware_i2c.hex \
    2>&1 | tee debug_i2c_pre.log
cp cocotb_femto.vcd pre_test_i2c.vcd
cp results.xml results_pre_test_i2c.xml
```

Check each final `TESTS=1 PASS=1 FAIL=0 SKIP=0` and detailed assertions. `set -o pipefail` ensures a simulator failure is not hidden by `tee`; use `set -e` or run one command at a time if you want to stop on failure. Save distinct XML and VCDs. If sources change or the simulator reuses stale build files, use `make clean` then repeat. For C and assembly applications see chapters 9 and 10.

**Sources:** `entorno_vlsi.txt`, `cocotb.zip/Makefile`, `tb_cocotb.v`, firmware files and converter, earlier user simulation logs.
