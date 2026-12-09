# 8. Functional regression tests: CPU, UART and I²C

The complete regression uses the same three Cocotb test modules and firmware images in both RTL and gate-level simulation. A test is a finite observation of autonomous execution; Python does not force the CPU registers or inject instructions. It generates clock/reset, models an external I²C slave when required, and checks observations. Commands are in [RTL simulation](05_rtl_simulation.md) and [gate-level simulation](07_post_synthesis.md).

| Test module | Firmware source | Image | Observation |
|---|---|---|---|
| `test_rv32i.py` | `program.S` | `firmware_flash.rv32i.hex` | 27 ordered 32-bit writes to MMIO DATA |
| `test_uart.py` | `program_uart.S` | `firmware_uart.hex` | 108 serial bytes = 27 words on TXD |
| `test_i2c.py` | `program_i2c.S` | `firmware_i2c.hex` | 14 CPU reports plus external SDA/SCL checks |

## 8.1 RV32I integration test

`program.S` loads operands x1=58 (`0x3A`), x2=546 (`0x222`), sets x20 to UART base and x21 to RAM base, then performs arithmetic, bitwise logic, shifts, signed/unsigned comparisons, immediates, upper immediates, load/store and control flow. `REPORTAR` expands to `sw x3,8(x20)` only. It is not a call to the UART transmit routine. `0x55` marks completion, followed by an infinite loop. Four startup NOPs precede initialization.

The scoreboard reproduces 32-bit wraparound (`MASK32=0xFFFFFFFF`). Shift amounts are masked to five bits. `AUIPC` depends on the linked instruction address: `0xC4` in this firmware. Branches share an accumulated result (not six separately reported values); when a branch is not taken, x3 becomes 99 before incrementing. JAL and JALR add one each. RAM stores/loads check one aligned word at RAM base and a byte at RAM+4, not preservation of all byte lanes. The expected list (from the supplied Python test) is:

| # | Check | Expected word |
|---:|---|---|
| 1 | ADD | `0x0000025C` |
| 2 | SUB | `0xFFFFFE18` |
| 3 | AND | `0x00000022` |
| 4 | OR | `0x0000023A` |
| 5 | XOR | `0x00000218` |
| 6 | SLL | `0x00000888` |
| 7 | SRL | `0x0000000E` |
| 8 | SRA | `0xFFFFFFFC` |
| 9 | SLT | `0x00000000` |
| 10 | SLTU | `0x00000000` |
| 11 | ADDI | `0x00000038` |
| 12 | ANDI | `0x00000002` |
| 13 | ORI | `0x0000022A` |
| 14 | XORI | `0x00000039` |
| 15 | SLLI | `0x00002220` |
| 16 | SRLI | `0x0000001D` |
| 17 | SRAI | `0xFFFFFFFC` |
| 18 | SLTI | `0x00000000` |
| 19 | SLTIU | `0x00000000` |
| 20 | LUI | `0x12345000` |
| 21 | AUIPC | `0x000000C4` |
| 22 | SW/LW (SPI RAM) | `0x0000003A` |
| 23 | SB/LBU (SPI RAM) | `0x0000007F` |
| 24 | BEQ/BNE/BLT/BGE/BLTU/BGEU | `0x00000064` |
| 25 | JAL | `0x00000065` |
| 26 | JALR | `0x00000066` |
| 27 | FIN | `0x00000055` |

The test samples on falling system clock edges, interprets `resultado_valido`, advances the index even on failure, accumulates mismatches and reports missing results at 250,000 cycles (10 ms at 25 MHz). Unknown valid cycles are counted and cause a failure; unreadable data cannot match expected integer values. The diagnostic helper tolerates missing CPU hierarchy in a flattened netlist (`PC=N/D`) and prints available memory and SPI signals. Passing requires 27 correct, zero failed/pending, zero unknown valid cycles. This is instruction-oriented integration coverage, not official RISC-V architectural compliance (e.g., exhaustive corner cases, all alignment cases, traps/CSR semantics are not established).

## 8.2 UART TX functional test

`program_uart.S` performs the same computational checks but `REPORTAR` calls `enviar_palabra` with x19 as its return register. The routine copies x3 to x22, sets x23=4, writes the low byte to DATA, requests TX, polls busy assertion, clears the request, polls completion, shifts x22 right eight bits, decrements the byte count and repeats. It returns through `jalr x0,0(x19)`. It intentionally does not use the C ABI stack.

`test_uart.py` waits for a falling TXD edge (start), samples at the nominal bit center, reads eight LSB-first bits at `BIT_NS=8681`, then checks stop high. It reconstructs `int.from_bytes(bytes(datos), 'little')`, compares with the 27 expected words above, and accumulates frame/word errors. It checks idle high after reset and an additional 1000 µs guard after the final byte (no unexpected start). Timeout is 3 ms per byte. The receiver is independent of RTL internals. Passing means 108/108 bytes, 27/27 words, zero frame or extra-activity errors.

Example: ADD = `0x0000025C` → bytes `5C 02 00 00`; `0x5C` LSB-first data bits = `0 0 1 1 1 0 1 0`. Wire format is idle 1, start 0, data bits, stop 1. These are binary result words, not ASCII decimal text. The UART test does not validate RX, exact baud compliance or electrical signal quality.

## 8.3 I²C SoC integration test

The test has three concurrent roles:

```mermaid
flowchart LR
    FW[CPU executing program_i2c.S] --> MMIO[I2C commands]
    FW --> REPORT[32-bit status/data reports]
    MMIO --> BUS[SDA/SCL resolved wires]
    BUS <-->|open drain| SLAVE[Cocotb scripted slave]
    BUS --> EVT[Independent START/STOP monitor]
    REPORT --> SCB[CPU scoreboard]
    SLAVE --> END[Combined assertions]
    EVT --> END
    SCB --> END
```

1. `Slave`: waits for START, samples master bytes on SCL rising edges, drives ACK only for expected values, transmits two scripted bytes, checks every data bit and master ACK/NACK, waits for STOP. The second transaction to absent address 0x51 is not acknowledged.
2. `monitor_bus`: independently detects SDA changes while SCL high and records START/STOP order, including unexpected STOP before repeated START.
3. `monitor_cpu`: samples `resultado_valido`/`resultado` on falling system clock edges and compares the following 14 reports. No serial UART decoder is needed for this test.

```text
S  A0 ACK  12 ACK  Sr  A1 ACK  A5 ACK  3C NACK  P
S  A2 NACK  P
```

`S` = START, `Sr` = repeated START, `P` = STOP. A0 = 7-bit address 0x50 write; A1 = same address read; A2 = 0x51 write (absent). The pointer byte 0x12 is checked by the scripted slave; A5 and 3C are predetermined returned data, not contents of a modeled EEPROM.

| # | CPU report | Expected |
|---:|---|---|
| 1 | START | `0x14` |
| 2 | Address 0x50 W ACK | `0x14` |
| 3 | Pointer ACK | `0x14` |
| 4 | Repeated START | `0x14` |
| 5 | Address 0x50 R ACK | `0x14` |
| 6 | Read ACK status | `0x14` |
| 7 | First read byte | `0xA5` |
| 8 | Read NACK status | `0x14` |
| 9 | Second read byte | `0x3C` |
| 10 | STOP | `0x04` |
| 11 | Second START | `0x14` |
| 12 | Absent-address NACK | `0x16` |
| 13 | Final STOP | `0x04` |
| 14 | FIN | `0x55` |

### Clock stretching experiment

On the first bit of A5, the slave asserts `slave_scl_low=1`. It waits for the master to release its SCL output (sink enable becomes zero), then waits 30 µs with the slave still holding the line. It asserts that `i2c_scl_drive_low==0` and physical SCL is still 0, then releases the slave and continues data transfer. The post-synthesis log recorded both checks at 581800 ns, and sampling resumed at 581801 ns. This confirms the master waits for actual SCL high rather than assuming its released output forces a high level.

CPU monitor has 250,000-cycle bound, global CPU wait 11 ms, and a further 1 ms wait for slave completion. A 10 µs guard precedes final assertions. The required event list is `['START','START','STOP','START','STOP']`; both resolved wires must be high at the end; errors list must be empty. Invalid commands, arbitration, analog rise times, a permanently held clock, and multiple independent devices have not been exhaustively tested.

## 8.4 Evidence and acceptance

A `TESTS=1 PASS=1` result means the assertions for that particular test passed, not that every possible instruction or peripheral behavior is covered. Record the commit, netlist hash, firmware hash, simulator versions and full log for each run. Test coverage and measured/reported results are separated in [chapter 13](13_verification_results.md).

**Sources:** the three final `test_*.py` and associated assembly files from `cocotb.zip`, the I²C commit diff and historical simulation transcript.
