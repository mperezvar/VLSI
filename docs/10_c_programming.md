# 10. Bare-metal C applications and startup

## 10.1 Why a different build flow was required

The original FemtoRV C firmware uses a BRAM-oriented linker script (`ORIGIN=0`, `LENGTH=0x40000`) and `crt0_baremetal.S`, with hard-coded older toolchain paths. The current SoC separates read-only SPI Flash from writable SPI RAM. New application-specific startup, linker and UART MMIO code were developed under `cocotb/apps/hello/`; the original library's `print.c`, `printf.c` and headers are reused. No operating system or full libc is linked.

| File | Purpose |
|---|---|
| `hello_sim.c` | Final application with `printf`, print_hex and LED loop |
| `hello_sin_printf.c` | Diagnostic variant without variadic printf |
| `hello_sim_original.c` | Earlier application backup |
| `startup.S` | Boot NOPs, stack, initialize data/BSS, call main |
| `linker_spi.ld` | Flash/RAM allocation and entry point |
| `uart_mmio.c` | `putchar()` adapted to UART registers |
| `build_hello.sh` | Compile, link, disassemble and generate padded HEX |
| `hello.elf`, `.bin`, `.map`, `.lst` | Generated executable, raw image, linker map and disassembly |
| `../../firmware_hello.hex` | SPI Flash image |

The required external library directory is `femtoRV/firmware/c/libfemtorv/`, containing `include/femtorv32.h`, `include/femtostdlib.h`, `print.c`, `printf.c` and their dependencies. The previous terminal listing confirmed these in the checkout; the full library is not in the latest application archive, so preserve it when copying the project. The application uses `-lgcc` for compiler arithmetic helpers when required.

## 10.2 Linker and memory layout

The final linker is reproduced below from `apps.zip`:

```ld
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
    FLASH (rx)  : ORIGIN = 0x00000000, LENGTH = 4K
    RAM   (rwx) : ORIGIN = 0x00010000, LENGTH = 64K
}

SECTIONS
{
    .text :
    {
        KEEP(*(.text.start))
        *(.text .text.*)
        . = ALIGN(4);
    } > FLASH

    .rodata :
    {
        *(.rodata .rodata.*)
        *(.srodata .srodata.*)
        . = ALIGN(4);
    } > FLASH

    .data :
    {
        . = ALIGN(4);
        __data_start = .;

        *(.data .data.*)
        *(.sdata .sdata.*)

        . = ALIGN(4);
        __data_end = .;
    } > RAM AT > FLASH

    __data_load = LOADADDR(.data);

    .bss (NOLOAD) :
    {
        . = ALIGN(4);
        __bss_start = .;

        *(.bss .bss.*)
        *(.sbss .sbss.*)
        *(COMMON)

        . = ALIGN(4);
        __bss_end = .;
    } > RAM

    __stack_top = ORIGIN(RAM) + LENGTH(RAM);

    ASSERT(__bss_end <= __stack_top - 0x1000,
           "Insufficient stack space")
}
```


`.text` and `.rodata` live in Flash. `.data` resides at runtime in RAM but is initialized from a Flash load address; `.bss` is zero-initialized in RAM and consumes no payload bytes. Stack grows down from `0x00020000` (one past the RAM range), so the first pushed words lie inside RAM. The linker reserves a minimum 4 KiB gap for stack; this is not a runtime stack-overflow check. The final supplied `hello.lst` gives `.text=0x478` (1144 bytes), `.rodata=0x28` (40 bytes), `.data=0`, `.bss=0`. Thus this specific application exercises stack and constant reads but does **not** independently validate nonempty `.data` copy or `.bss` clearing.

## 10.3 Startup

The startup file (exact supplied version):

```asm
.section .text.start, "ax"

.global _start
.type _start, @function

.option norelax

_start:
    nop
    nop
    nop
    nop

    # Inicializar stack
    la sp, __stack_top

    # Conservar la convencion original de IO
    li gp, 0x00400000

    # Copiar .data desde Flash hacia RAM
    la t0, __data_load
    la t1, __data_start
    la t2, __data_end

copy_data:
    bgeu t1, t2, clear_bss_init

    lw t3, 0(t0)
    sw t3, 0(t1)

    addi t0, t0, 4
    addi t1, t1, 4

    j copy_data

clear_bss_init:
    la t0, __bss_start
    la t1, __bss_end

clear_bss:
    bgeu t0, t1, run_main

    sw zero, 0(t0)
    addi t0, t0, 4

    j clear_bss

run_main:
    call main

halt:
    j halt
```


The four NOPs must precede `la sp,__stack_top`; adding them in `main()` would be too late. `gp` uses the original MMIO base convention, and the compiler is instructed not to generate small-data accesses relative to `gp`. The word-aligned initialization loops copy `.data`, clear `.bss`, call `main`, then halt in an infinite loop if it returns. These are common startup routines for all C programs, not application-specific delays.

## 10.4 UART backend

```c
#include <stdint.h>

#define UART_DATA (*(volatile uint32_t *)0x00400008u)
#define UART_CTRL (*(volatile uint32_t *)0x00400010u)

#define UART_TX_WR   (1u << 3)
#define UART_TX_BUSY (1u << 9)

int putchar(int c)
{
    // Esperar UART disponible
    while (UART_CTRL & UART_TX_BUSY)
        ;

    // Cargar byte
    UART_DATA = (uint8_t)c;

    // Solicitar transmision
    UART_CTRL = UART_TX_WR;

    // Esperar inicio de transmision
    while (!(UART_CTRL & UART_TX_BUSY))
        ;

    // Retirar solicitud
    UART_CTRL = 0;

    // Esperar fin de transmision
    while (UART_CTRL & UART_TX_BUSY)
        ;

    return (uint8_t)c;
}
```


Use `volatile` 32-bit MMIO accesses so the compiler preserves required device operations. The function waits before/after each transfer. It writes CTRL=0 after starting transmission, which also clears the LED bit; for concurrent LED/RX use, maintain a software control shadow. No timeout is present in this implementation. Do not rely on the read status value to preserve control bits.

## 10.5 Final application

```c
#include <femtorv32.h>

#define LED_CTRL (*(volatile uint32_t *)0x00400010u)

// Retardo corto para simulacion funcional
static void delay_sim(void)
{
    for (unsigned int i = 0; i < 64; i++) {
        __asm__ volatile ("nop");
    }
}

int main(void)
{
    for (unsigned int k = 1; k <= 10; k++) {

        print_hex(k);

        printf("\n\r");
    }

    printf("\n\rHello C World!\n\r");

    while (1) {

        LED_CTRL = 4;

        delay_sim();

        LED_CTRL = 0;

        delay_sim();
    }

    return 0;
}
```


The original uploaded `hello.c` used `delay(50)` and `delay(500)` in milliseconds (`delay` expands to `milliwait`). The simulation version removes the inter-number delay and uses 64 loop iterations with a NOP for each LED interval. This is intentionally not a calibrated time delay; Flash instruction fetch and loop overhead determine actual execution time. It reduces gate-simulation cost while preserving the functional behavior. The final source uses `printf()` again; the alternative `hello_sin_printf.c` was only a diagnostic.

## 10.6 Compile

```bash
cd "$VLSI_ROOT/cocotb/apps/hello"
chmod +x build_hello.sh
./build_hello.sh
```

The existing script hard-codes `VLSI_ROOT="$HOME/mperezvar/VLSI_Optimizado"`. If cloned elsewhere, edit that assignment or use `VLSI_ROOT="$(cd ../../.. && pwd)"` **after** `cd "$(dirname "$0")"` in the script. This is a documented portability adjustment, not a change applied to the uploaded source.

Exact build script for reference:

```bash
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
```


Flags: `-march=rv32i -mabi=ilp32` select 32-bit base ISA and calling convention; `-Os` limits Flash use; `-g` creates debug information in ELF (not loaded into Flash); `-ffreestanding -fno-builtin -nostdlib` avoid host runtime assumptions; `-fno-pic -fno-pie -fno-stack-protector -msmall-data-limit=0 -mno-relax` avoid incompatible startup assumptions; per-function/data sections and `--gc-sections` remove unused functions. `-lgcc` links compiler support library for RV32I. `objcopy -O binary` emits the load image, then Python pads to 4096 bytes. Do not load the ELF file directly via `$readmemh`.

```bash
riscv64-unknown-elf-readelf -h hello.elf
riscv64-unknown-elf-readelf -lW hello.elf
riscv64-unknown-elf-nm -n hello.elf | grep -E '(_start|main|putchar|printf|print_hex|__stack_top)'
head -n 35 hello.lst
wc -c hello.bin
wc -l ../../firmware_hello.hex
```

The supplied final binary contains 1184 bytes (28.91% of 4 KiB) and matches the first 1184 bytes of the padded C firmware exactly; the remaining 2912 bytes are FF. Its startup NOP sequence is confirmed in the ELF listing and image. Do not compare ELF file size with the Flash capacity: debug and symbol information are excluded from the load image.

## 10.7 Run C application on RTL and gate-level SoC

```bash
cd "$VLSI_ROOT/cocotb"
source .venv/bin/activate
set -o pipefail
HELLO_TIMEOUT_MS=60 HELLO_LED=1 \
make sim COCOTB_TEST_MODULES=monitor_hello IMAGE=firmware_hello.hex \
    2>&1 | tee debug_hello_c_pre.log
cp cocotb_femto.vcd pre_hello_c.vcd
cp results.xml results_pre_hello_c.xml

HELLO_TIMEOUT_MS=60 HELLO_LED=1 \
make -f Makefile.post.completo sim COCOTB_TEST_MODULES=monitor_hello \
    IMAGE=firmware_hello.hex VCD=post_hello_c.vcd \
    2>&1 | tee debug_hello_c_post.log
```

The monitor supplied earlier uses `CLK_NS=40`, `HELLO_BIT_NS=8320` by default, `HELLO_TIMEOUT_MS` (default 30), and optional `HELLO_LED=1`. It validates start/stop and resolvable TXD bits, accumulates bytes and logs complete ASCII lines. It stops receiving when the substring `Hello C World!` appears. If enabled it then observes LED high, low, high. The timeout applies separately to receiving the target and observing LEDs. In the final local test, a per-byte debug log may also be present. That edited local monitor was not re-uploaded in the latest archive; the previously supplied monitor is included as a reference copy.

Expected application output:

```text
00000001
00000002
00000003
00000004
00000005
00000006
00000007
00000008
00000009
0000000A
Hello C World!
```

Afterward, the program alternates LED_CTRL=4 and LED_CTRL=0 continuously. Passing the supplied monitor establishes target reception and optional LED transitions; it does not automatically assert the exact entire numeric prefix. To make that stronger in a future regression, compare the full captured prefix against `b''.join(f'{k:08X}\n\r'.encode() for k in range(1, 11))` (using actual newline/carriage return escapes) followed by `b'\n\rHello C World!'`. Also add nonempty data/BSS and explicit stack tests rather than generalizing from this program.

## 10.8 Creating other applications

Keep the startup/linker/backend, replace `hello_sim.c` with your application, rebuild, and load its new HEX. Change the monitor's expected protocol or write an application-specific scoreboard; `monitor_hello.py` only accepts its own target. Use RV32I and ILP32, initialize all required registers and keep the load image within 4 KiB. Avoid relying on partial RAM writes preserving adjacent bytes until that limitation is fixed. Firmware changes alone require no hardware resynthesis. The final user reported success on RTL and post-synthesis; raw final application logs were not included in the last archive.

**Sources:** `apps.zip` (all exact snippets and ELF listing), `cocotb.zip/firmware_hello.hex`, earlier C library sources and monitor, original hello C attachment and terminal logs.
