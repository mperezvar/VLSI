# 3. UART and LED interface

## MMIO registers

| Address | Write | Read |
|---|---|---|
| `0x00400008` | TX byte in bits [7:0], latched as `d_in_uart` | RX byte, zero-extended |
| `0x00400010` | Control byte `uart_ctrl` | Status: bit 9 TX busy, bit 8 RX available, bit 7 RX error; other bits zero |

Control bits: bit 0 RX acknowledge (clears RX status), bit 2 LED, bit 3 TX write request. The other bits do not have a documented function. The LED output follows `uart_ctrl[2]` on a subsequent system clock edge. A read of CTRL is a status read, not a readback of the control byte: maintain a software shadow if other bits must be preserved. `uart_mmio.c` clears the control byte and therefore clears LED state during transmission.

```mermaid
flowchart LR
    CPU[CPU word write] --> DATA["d_in_uart[7:0]"] --> SHIFT["uart0.txd_reg"] --> TXD[TXD]
    CPU --> CTRL["uart_ctrl[3]"] --> SHIFT
    SHIFT --> BUSY[tx_busy] --> CPU
    CTRL --> LED["bit 2 → LEDS"]
```

The UART accepts `tx_data` when `tx_wr && !tx_busy`, loads the shift register and sets busy. It produces an idle high level, start bit zero, eight data bits LSB first, one stop bit high (8N1). RX has a two-flop synchronizer and receive shift register, but the verification suite here tests TX, not exhaustive RX behavior.

## Firmware transmission procedure

1. Poll CTRL bit 9 until clear.
2. Write the byte to DATA.
3. Write `0x08` to CTRL to request TX.
4. In `program_uart.S` and `uart_mmio.c`, poll until busy is set, clear CTRL, then poll until busy is clear. This avoids repeatedly launching transmission while the request remains high.
5. Repeat for the next byte. `hello_world_femto_UN.S` instead clears CTRL immediately after the request and polls busy before each character; this specific sequence was reported working.

The RV32I and I²C result monitors merely watch a write to DATA. They do not check physical serialization. `test_uart.py` and the Hello monitors decode actual TXD.

## Timing discrepancy and compatibility

`femto.v` hard-codes `.clk_freq(27000000)` and `.baud(115200)` in `per_uart`, independent of the top's `CLK_FREQ` and `UART_BAUD` parameters. `uart.v` defines `divisor=freq_hz/baud/16` (integer), `divisor_trunc=divisor-1`, and reloads `divisor_trunc-1` after each enable. At 25 MHz the steady-state enable interval is 13 system cycles (integer divisor 14, reload 12), so the predicted bit period is `16 × 13 × 40 ns = 8320 ns`, or 120192.3 baud (+4.33% relative to 115200). The first enable interval after reset is slightly different. The legacy UART test samples with nominal `round(1e9/115200)=8681 ns`; both Hello monitors use 8320 ns by default. Passing a test does not establish timing compatibility with every physical serial receiver.

Measure an isolated single-bit pulse on TXD in GTKWave; `baud = 1e9 / T_bit(ns)`. For `0x5C`, D6 is an isolated high bit; for `H` (`0x48`), D3 and D6 are isolated high bits. Before FPGA implementation, parameterize the UART from actual clock frequency and fix/verify the divider reload; re-run the serial tests at nominal baud. Do not change the tested RTL merely to reproduce these historical results.

## ASCII versus binary results

`0x0000025C` is serialized by the UART test as `5C 02 00 00` (little-endian word). Each byte is independently framed. The application prints ASCII (`H` = 48 hex, `e` = 65 hex, `l` = 6C hex, `o` = 6F hex). TXD itself is one bit, so it cannot show a parallel hexadecimal word unless decoded externally.

**Sources:** `RTL.zip/perip_uart.v`, `uart.v`, `femto.v`; `cocotb.zip/program_uart.S`, `test_uart.py`, `hello_world_femto_UN.S`; application `uart_mmio.c` and previously supplied monitors.
