#!/usr/bin/env bash

set -euo pipefail

cd "$(dirname "$0")"

VLSI_ROOT="$HOME/mperezvar/VLSI_Optimizado"
FEMTO_LIB="$VLSI_ROOT/femtoRV/firmware/c/libfemtorv"

riscv64-unknown-elf-gcc \
    -march=rv32i \
    -mabi=ilp32 \
    -Os \
    -g \
    -ffreestanding \
    -fno-builtin \
    -fno-pic \
    -fno-pie \
    -fno-stack-protector \
    -msmall-data-limit=0 \
    -ffunction-sections \
    -fdata-sections \
    -mno-relax \
    -nostdlib \
    -I"$FEMTO_LIB/include" \
    -I"$FEMTO_LIB" \
    -T linker_spi.ld \
    -Wl,--no-relax \
    -Wl,--gc-sections \
    -Wl,--print-memory-usage \
    -Wl,-Map,hello.map \
    startup.S \
    hello_sim.c \
    uart_mmio.c \
    "$FEMTO_LIB/print.c" \
    "$FEMTO_LIB/printf.c" \
    -lgcc \
    -o hello.elf

riscv64-unknown-elf-objdump \
    -h -d -S hello.elf > hello.lst

riscv64-unknown-elf-objcopy \
    -O binary hello.elf hello.bin

riscv64-unknown-elf-size hello.elf

python3 - <<'PY'
from pathlib import Path

data = Path("hello.bin").read_bytes()

assert 0 < len(data) <= 4096

output = Path("../../firmware_hello.hex")

output.write_text(
    "".join(
        f"{byte:02x}\n"
        for byte in data.ljust(4096, b"\xff")
    )
)

print(f"Programa: {len(data)} bytes")
print(f"Flash utilizada: {len(data)/4096*100:.2f}%")
print(f"Firmware: {output.resolve()}")
PY

echo "Compilacion completada."
