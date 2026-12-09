# 4. I²C master design and integration

## What was added

The integration commit `25b7542` introduces `peripheral_i2c` in `perip_i2c.v`, adds the high-halfword address region `0041`, inserts the I²C response into the SoC read mux, exposes four open-drain signals in `femto`, and maps SDA/SCL to two bidirectional TinyTapeout pins. It extends the RTL Makefile, creates `program_i2c.S` and its Flash image, and adds an external slave plus independent CPU/bus checks in Cocotb. The existing SPI controller and UART remain independent peripherals.

```verilog
assign cs_i2c = (mem_address[31:16] == 16'h0041);
peripheral_i2c #(.CLK_FREQ(CLK_FREQ), .I2C_FREQ(I2C_FREQ)) per_i2c (
    .clk(clk), .resetn(resetn), .cs(cs_i2c), .wr(wr),
    .addr(mem_address[15:0]), .d_in(mem_wdata[7:0]), .d_out(i2c_dout),
    .sda_in(i2c_sda_in), .scl_in(i2c_scl_in),
    .sda_drive_low(i2c_sda_drive_low), .scl_drive_low(i2c_scl_drive_low)
);
```

The controller is a single master with byte-level commands; firmware forms the 7-bit slave address byte `(address << 1) | R/W`. It has no autonomous transaction FIFO, automatic addressing or interrupt handshake.

## Open-drain physical interface

A `drive_low` value of 1 sinks the corresponding wire; 0 releases it. Neither master nor slave actively drives a logic high. The RTL samples the resolved wire through two-flop synchronizers. In the wrapper, `uio_out=0` and OE is the sink-enable. In simulation the following ideal wired bus is used (same in both testbenches):

```verilog
tri1 i2c_sda, i2c_scl;
reg slave_sda_low = 0, slave_scl_low = 0;
assign i2c_sda = i2c_sda_drive_low ? 1'b0 : 1'bz;
assign i2c_scl = i2c_scl_drive_low ? 1'b0 : 1'bz;
assign i2c_sda = slave_sda_low ? 1'b0 : 1'bz;
assign i2c_scl = slave_scl_low ? 1'b0 : 1'bz;
```

In actual hardware install suitable pull-ups to the correct I/O voltage; choose resistance from bus capacitance, rise-time requirements and sink capability. Ideal `tri1` does not model analog rise time, glitches or electrical compliance.

## Register map

| Address | Register | Semantics |
|---|---|---|
| `0x00410000` | DATA | Shared 8-bit TX/RX shift register; write next TX byte while idle, read received byte after operation |
| `0x00410004` | CTRL | Write command; read returns zero |
| `0x00410008` | STATUS | Read flags, zero-extended; writes ignored |

| CTRL value | Command | Prerequisite |
|---|---|---|
| `0x01` | START / repeated START | Controller idle; may already be active |
| `0x02` | STOP | Active transaction |
| `0x04` | Write 8 bits then sample slave ACK | Active |
| `0x08` | Read 8 bits then drive master ACK | Active |
| `0x18` | Read 8 bits then release master NACK | Active |

Commands are exact encoded byte values, not freely combinable flags. Any unknown command or STOP/transfer while inactive sets ERROR and DONE without entering a transaction. Writes to DATA or CTRL while busy are ignored. At each accepted CTRL write DONE, NACK and ERROR clear; DONE asserts at completion. DATA is a shift register and is destroyed by transmission (do not expect TX readback). The bus is kept active between byte operations even when BUSY is zero.

| STATUS bit | Mask | Meaning |
|---|---|---|
| 0 | `0x01` | BUSY (`state != IDLE`) |
| 1 | `0x02` | NACK sampled from slave during write |
| 2 | `0x04` | DONE |
| 3 | `0x08` | ERROR (invalid command/state) |
| 4 | `0x10` | ACTIVE (START issued, no STOP yet) |

Examples: `0x14` = active + done, `0x16` = active + done + slave NACK, `0x04` = done after STOP. A read with master NACK (`0x18`) still returns `0x14`, because the NACK status records the slave response to a write, not the master's transmitted ACK/NACK bit.

## State machine and timing

```mermaid
stateDiagram-v2
    [*] --> IDLE: reset / release lines
    IDLE --> START: CTRL 01
    START --> IDLE: ACTIVE=1, DONE=1
    IDLE --> TRANSFER: CTRL 04 / 08 / 18, ACTIVE
    TRANSFER --> TRANSFER: next bit
    TRANSFER --> ACK: 8 bits complete
    ACK --> IDLE: DONE=1
    IDLE --> STOP: CTRL 02, ACTIVE
    STOP --> IDLE: ACTIVE=0, DONE=1
```

`QUARTER = ceil(CLK_FREQ / (4*I2C_FREQ))`, `DIV_W=max(1, clog2(QUARTER))`, tick when `div_counter==QUARTER-1`. At 25 MHz and 100 kHz, QUARTER=63, nominal quarter 2.52 µs and ideal SCL 10.08 µs period (~99.206 kHz). The two-flop input synchronizer and clock-stretch wait extend the actual period. The earlier supplied gate-level log shows adjacent data sample times 10.16 µs apart (~98.425 kHz). At the default 27 MHz, QUARTER=68; the simulation and synthesis flow intentionally use 25 MHz.

| State | Phase 0 | Phase 1 | Phase 2 | Phase 3 | Phase 5 |
|---|---|---|---|---|---|
| START | release SDA | release SCL | wait for high | sink SDA | sink SCL; active/done; idle |
| TRANSFER | drive TX bit or release SDA for read | release SCL | sample SDA on read | sink SCL; shift TX or advance count | — |
| ACK | release SDA for slave ACK; drive low for master ACK or release for master NACK | release SCL | sample slave NACK on write | sink SCL; done; idle | — |
| STOP | sink SDA | release SCL | wait for high | release SDA | clear active; done; idle |

Unused phases hold previous outputs. The controller holds SDA between operations until the next low-phase setup. START changes SDA high-to-low while SCL high; STOP changes SDA low-to-high while SCL high. Repeated START leaves ACTIVE set and does not insert STOP. Bits transfer MSB first. Clock stretching: in phases 2 and 3, if synchronized SCL is still low, the divider is reset and phase progress pauses until the actual line goes high. There is no hardware stretch timeout; application software should have a timeout policy. Arbitration, bus recovery and multi-master operation are not implemented/tested.

## Firmware sequence and example

The regression uses the `COMMAND`, `WRITE`, `REPORT_STATUS`, and `REPORT_DATA` macros in `program_i2c.S`. Poll STATUS bit 0 after every command. A basic software interface (illustrative, not a separately executed C test):

```c
#include <stdint.h>
#define I2C_DATA (*(volatile uint32_t *)0x00410000u)
#define I2C_CTRL (*(volatile uint32_t *)0x00410004u)
#define I2C_STATUS (*(volatile uint32_t *)0x00410008u)
static uint32_t command(uint32_t c) {
    while (I2C_STATUS & 1u) {}
    I2C_CTRL = c;
    while (I2C_STATUS & 1u) {}
    return I2C_STATUS;
}
static uint32_t write_byte(uint8_t b) {
    while (I2C_STATUS & 1u) {}
    I2C_DATA = b;
    return command(4);
}
```

For a real driver, replace the unbounded waits with timeouts, check DONE/ERROR/NACK at each step and issue STOP if appropriate. For the verified transaction, use START → write A0 → write 12 → repeated START → write A1 → read ACK A5 → read NACK 3C → STOP. A separate transaction to A2 (address 0x51, absent) must yield slave NACK and STOP. The testbench slave is a scripted device, not a full EEPROM model.

See [functional tests](08_functional_tests.md) for the 14 CPU values, bus checks and clock-stretch experiment.

**Sources:** `RTL.zip/perip_i2c.v`, `femto.v`; `integracion_i2c.txt` (commit diff); `cocotb.zip/program_i2c.S`, `test_i2c.py`, `tb_cocotb.v`, `tb_cocotb_post_completo.v`; earlier I²C simulation transcript.
