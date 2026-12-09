# 2. Unified SPI Flash and RAM controller

`MappedSPI.v` replaces separate memory engines with one state machine, divider and shift datapath. The two devices share MOSI, MISO and SCK; their active-low selects are independent. The selected device determines the clock divider and the transaction direction. The CPU accesses byte addresses, but transfers are aligned to 32-bit words.

```mermaid
stateDiagram-v2
    [*] --> START: reset
    START --> WAIT_INST: release CS / clear busy
    WAIT_INST --> SEND: accepted read or RAM write
    SEND --> RECEIVE: 32 command/address bits sent
    RECEIVE --> START: 32 data bits complete
```

| State | Operation |
|---|---|
| `START` | Release both CS, clear busy, provide final CS hold interval |
| `WAIT_INST` | Accept exactly one device; Flash reads only; RAM write has priority if both requests assert |
| `SEND` | Shift `{opcode, address[23:0]}`, MSB first; MOSI changes on falling SPI edges |
| `RECEIVE` | Sample MISO on rising SPI edges for reads; shift write data on falling edges for writes |

Transaction frame: 8-bit command + 24-bit address + 32-bit payload = 64 SPI clock periods (plus controller/CS overhead). Read opcode `0x03`, RAM write `0x02`. SPI mode 0 (idle low). The RAM chip address strips the region bits, while the Flash address retains them; both force bits `[1:0]` to zero. Thus `0x0001FFEC` maps to RAM device address `0x00FFEC`.

## Timing and byte order

At a 25 MHz system clock, the hard-coded top-level half-period settings are 1 for Flash and 5 for RAM. Nominal serial clocks are 12.5 MHz and 2.5 MHz, respectively. The ideal 64-cycle serial portion takes 5.12 µs for Flash or 25.6 µs for RAM. The complete transaction is longer due to state transitions and hold time. These frequencies follow from RTL, not physical timing closure.

Flash is stored as a sequential little-endian program image and the controller reverses the received byte order to reconstruct the CPU word. RAM is instantiated with `RAM_LITTLE_ENDIAN=0`: the controller writes a word MSB byte first and reads the same byte order back. This preserves aligned word read-after-write results but is not a conventional little-endian physical byte layout. Do not connect a different byte-addressed RAM or change endian parameters without checking byte-lane behavior.

## Important limitation: partial writes

The CPU produces `mem_wmask`, but `MappedSPI` only receives `wr=|mem_wmask` and sends 32 bits. It does not merge bytes with previous RAM contents. The existing SB/LBU case writes a byte at `RAM+4` and reads it back; this does not prove adjacent bytes are preserved. Arbitrary C `char` arrays, packed structures or halfword stores may corrupt adjacent data. A future implementation should pass the mask and implement byte writes or read-modify-write, then add tests for each lane and both halfwords with nonzero surrounding bytes. The current Hello C demonstration is not a blanket guarantee of C memory semantics.

## Behavioral memory models

- `spiflash.v`: `reg [7:0] memory [0:4095]`; reads `+firmware=<file>` via `$readmemh`, defaults to `firmware_flash.hex`. Images are byte-per-line HEX, not ELF, Intel HEX, or 32-bit word-per-line dumps.
- `spiram.v`: `MEM_BYTES=65536`, memory initialized to zero once at simulator start; CS rising resets transaction state without clearing RAM. Commands and addresses are received on SCK rising edges. Output is prepared on falling edges and driven only during selected read, otherwise high impedance. Out-of-range reads produce unknown values.

## Waveform checks

Use `spi_cs_n`, `spi_cs_n_ram`, `spi_clk`, `spi_mosi`, `spi_miso`. Confirm selects are never both active, SCK is idle low, commands/addresses use MSB-first order, and selected RAM read/write transactions return expected aligned words. For an RTL trace inspect `uut.mapped_spi.state`, `shift_out`, `shift_in`, `rbusy`, `wbusy`, and CPU bus signals. See [GTKWave](11_gtkwave_analysis.md).

**Sources:** `RTL.zip/MappedSPI.v`, `RTL.zip/femto.v`, supplied `spiflash.v`, `spiram.v`, and `cocotb.zip/program.S`.
