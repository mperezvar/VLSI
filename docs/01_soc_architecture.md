# 1. SoC architecture and integration

## Scope and source baseline

This guide describes the `spi-nuevo` branch of `mperezvar/VLSI`, with the recorded history ending at `febe120` (reproducible SKY130 verification flow). Application files were still untracked in the supplied `git status`, so they must be added or copied separately to a fresh checkout. The uploaded RTL includes the I²C integration and the interrupt tie-off. This is a bare-metal RV32I SoC, not a Linux-capable system. The synthesis top is `femto`, not `tt_um_femto`.

```mermaid
flowchart TB
    CPU["FemtoRV32 CPU<br/>RV32I, 32-bit data"] <-->|"memory bus"| DEC["Region decoder + read-data mux"]
    DEC <-->|"read/write + busy"| SPI[MappedSPI]
    DEC <-->|MMIO| UART[peripheral_uart / uart]
    DEC <-->|MMIO| I2C[peripheral_i2c]
    SPI <-->|"shared SCK/MOSI/MISO, CS flash"| FLASH[External SPI Flash]
    SPI <-->|"shared SCK/MOSI/MISO, CS RAM"| RAM[External SPI RAM]
    UART --> TXD[TXD / LEDS]
    RXD[RXD] --> UART
    I2C <-->|"SDA/SCL input + sink enables"| PINS[I2C bus]
```

## Source tree

| File (relative to repository root) | Responsibility |
|---|---|
| `femtoRV/OpenLane/src/femto.v` | `tt_um_femto` wrapper, `femto` top, decoder, read mux, peripheral connections |
| `femtoRV/OpenLane/src/femtorv32_quark_un_irq.v` | `FemtoRV32` core |
| `femtoRV/OpenLane/src/MappedSPI.v` | Shared Flash/RAM SPI engine |
| `femtoRV/OpenLane/src/perip_uart.v`, `uart.v` | UART registers, serial TX/RX, LED |
| `femtoRV/OpenLane/src/perip_i2c.v` | Single-master I²C engine |
| `femtoRV/cores/sim_spi_flash/spiflash.v` | Behavioral external Flash model |
| `femtoRV/cores/sim_spi_ram/spiram.v` | Behavioral external RAM model |

The memory models are outside the synthesized SoC. No memory macros, SRAM implementation or Flash array is included in the reported SKY130 cell area.

## CPU and bus

The default reset vector is `0x00000000`. `ADDR_WIDTH=24` in the CPU limits its internal address calculation/PC even though its memory interface is 32 bits wide. The core uses a 32-register file (x0 is held at zero), ALU, load/store byte selection, immediate decoding and four one-hot control states: `FETCH_INSTR` (0001), `WAIT_INSTR` (0010), `EXECUTE` (0100), `WAIT_ALU_OR_MEM` (1000). A fetch asserts `mem_rstrb`, then waits for `mem_rbusy` to deassert; execution selects operands, updates the PC and issues stores through `mem_wmask`. Memory and ALU waits hold progress until the busy signals are clear. CPU logic uses the positive system clock edge; `MappedSPI` uses the negative edge. Reset is active low. Do not assume all registers are initialized to zero: software must establish its own state.

| Signal | Direction relative to CPU | Meaning |
|---|---|---|
| `mem_address` / `mem_addr` | out | Byte address |
| `mem_rstrb` | out | Read request |
| `mem_wdata[31:0]` | out | Write data |
| `mem_wmask[3:0]` | out | Byte write enables |
| `mem_rdata[31:0]` | in | Read response |
| `spi_rbusy`, `spi_wbusy` | in | Shared memory engine busy flags |

`wr = |mem_wmask`, `rd = mem_rstrb`. The MMIO devices are accessed directly; their long-running operations are handled by firmware polling rather than by stalling the CPU through I²C or UART busy.

## Memory map

| Region selector `mem_address[31:16]` | Decoded range | Effective resource |
|---|---|---|
| `0000` | `00000000–0000FFFF` | SPI Flash, only `00000000–00000FFF` modeled (4 KiB) |
| `0001` | `00010000–0001FFFF` | SPI RAM, 64 KiB |
| `0040` | `00400000–0040FFFF` | UART / LED, registers at offsets 08 and 10 hex |
| `0041` | `00410000–0041FFFF` | I²C, offsets 00, 04, 08 hex |
| other | — | Read mux returns zero; no selected peripheral |

UART decodes only `mem_address[4:0]`, so addresses with the same low five bits alias within its region. I²C uses the full low 16 bits. Use the canonical addresses and aligned word accesses. The mux selects SPI for either memory region, then UART, then I²C; there is no simultaneous selection for different high-halfword regions.

```verilog
assign mem_rdata = (cs_flash | cs_ram) ? spi_rdata :
                   cs_uart ? uart_dout :
                   cs_i2c  ? i2c_dout : 32'b0;
```

## TinyTapeout wrapper pins

The wrapper is in the same file, not a separate `tt_um_femto.v`. It registers `rst_n` on `negedge clk` and instantiates `femto femto0` with default parameters. The testbench instead directly instantiates `femto` with active-low `resetn` and 25 MHz.

| Pin | Function |
|---|---|
| `uo_out[0]`, `ui_in[0]` | SPI MOSI, MISO |
| `uo_out[5]` | SPI clock |
| `uo_out[2]`, `uo_out[3]` | Flash CS_N, RAM CS_N |
| `ui_in[2]`, `uo_out[7]` | UART RXD, TXD |
| `uo_out[6]` | LED |
| `uio_in[0]`, `uio_oe[0]` | SDA input and sink-enable |
| `uio_in[1]`, `uio_oe[1]` | SCL input and sink-enable |
| `uio_out[7:0]` | Always zero; only OE controls open-drain drive |

`uo_out[1]`, `uo_out[4]`, and `uio_oe[7:2]` are tied low. I²C requires external pull-ups in hardware. This wrapper was not the synthesis or simulation top in the documented flow.

## Integration history

| Commit | Recorded change |
|---|---|
| `a2588b2` | RV32I Cocotb tests |
| `1a699fa` | Unified/optimized SPI controller |
| `9263fff` | SPI and UART verification update |
| `25b7542` | Memory-mapped I²C integration and RTL verification |
| `690794d` | Tie unused CPU interrupt request to `1'b0` |
| `febe120` | Reproducible SKY130 post-synthesis flow |

The commit `690794d` explicitly connects `.interrupt_request(1'b0)` in `FemtoRV32 CPU`. This avoids an undriven active-high input. The processor's interrupt support remains in its source, but no interrupt source is connected in this SoC. It is not an interrupt-validation claim.

**Source basis:** uploaded `RTL.zip`, external `spiflash.v` and `spiram.v`, `integracion_i2c.txt`, `correccion_interrupt.txt`, `entorno_vlsi.txt`.
