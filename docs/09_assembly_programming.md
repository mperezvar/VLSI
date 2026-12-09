# 9. Running autonomous assembly applications

The verified `cocotb/hello_world_femto_UN.S` repeatedly prints `Hello World from femto UN` followed by LF (`0x0A`) and CR (`0x0D`). There are 27 bytes per message, no RAM accesses, stack or function calls. It initializes t1 to DATA (`0x00400008`) and t2 to CTRL (`0x00400010`), then repeats per-character code: poll busy (`0x200`), write ASCII byte, assert CTRL `0x08`, clear CTRL, move to next character. `j restart` repeats indefinitely.

## 9.1 Mandatory boot prologue for the current implementation

```asm
.section .text
.global _start
_start:
    nop
    nop
    nop
    nop
    lui t1, 0x400
    addi t1, t1, 8
    lui t2, 0x400
    addi t2, t2, 16
```

All supplied final firmware images begin with four little-endian encodings `13 00 00 00`. These occupy addresses 0x00, 0x04, 0x08, 0x0C. The first meaningful instruction starts at 0x10. This is an observed startup workaround, not a general RISC-V requirement. Do not add more NOPs when the prologue is already present. See [limitations](12_known_limitations.md).

## 9.2 Build and check image

```bash
cd "$VLSI_ROOT/cocotb"
source .venv/bin/activate
riscv64-unknown-elf-gcc \
    -march=rv32i -mabi=ilp32 -nostdlib -nostartfiles \
    -fno-pic -fno-pie -mno-relax \
    -Wl,-Ttext=0x0 -Wl,-e,_start -Wl,--no-relax \
    hello_world_femto_UN.S -o hello_world_femto_UN.elf
riscv64-unknown-elf-size hello_world_femto_UN.elf
riscv64-unknown-elf-objdump -d hello_world_femto_UN.elf > hello_world_femto_UN.lst
riscv64-unknown-elf-objcopy -O binary hello_world_femto_UN.elf hello_world_femto_UN.bin
python3 bin_to_hex.py hello_world_femto_UN.bin firmware_hello_asm.hex
head -n 20 hello_world_femto_UN.lst
wc -l firmware_hello_asm.hex
```

Expected final payload: 1008 bytes (24.61% of 4 KiB), before padding. Before the NOP fix, the program was 992 bytes. `firmware_hello_asm.hex` is padded to 4096 lines and remains independent of the CPU and I²C regression images.

## 9.3 External serial monitor

`monitor_hello_asm.py` is the previously supplied Cocotb application monitor. Unlike `test_uart.py`, it compares ASCII, not 32-bit computational results. It detects start bits on TXD, samples using `HELLO_BIT_NS` (default 8320), validates 8 data bits and stop bit, and compares each byte with `b"Hello World from femto UN\n\r"`. Default repeats=2, timeout=20 ms. Each mismatch immediately raises an assertion; two complete repetitions imply 54 matching bytes. It intentionally terminates the simulation while the firmware itself is still running indefinitely.

```bash
# RTL
set -o pipefail
HELLO_REPEATS=2 HELLO_TIMEOUT_MS=20 \
make sim COCOTB_TEST_MODULES=monitor_hello_asm IMAGE=firmware_hello_asm.hex \
    2>&1 | tee debug_hello_asm_pre.log
cp cocotb_femto.vcd pre_hello_asm.vcd
cp results.xml results_pre_hello_asm.xml

# Functional gate-level
HELLO_REPEATS=2 HELLO_TIMEOUT_MS=20 \
make -f Makefile.post.completo sim COCOTB_TEST_MODULES=monitor_hello_asm \
    IMAGE=firmware_hello_asm.hex VCD=post_hello_asm.vcd \
    2>&1 | tee debug_hello_asm_post.log
```

Expected transcript (illustrative):

```text
UART RX [1:00]: 0x48 'H'
UART RX [1:01]: 0x65 'e'
...
UART > Hello World from femto UN
UART > Hello World from femto UN
PASS: 2 mensajes completos, 54 bytes correctos por TXD
```

User reported success before/after synthesis with the NOP fix. Final raw Hello success logs were not included in the latest archives. See evidence table in chapter 13. The monitor file was supplied earlier but is absent from `cocotb.zip`; a reference copy is included with this documentation in `reference_files/cocotb/` for reproducibility. It is not a new or independently verified version of the user's local file.

**Sources:** final assembly and HEX from `cocotb.zip`; previous monitor file and terminal transcript.
