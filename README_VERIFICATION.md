# FemtoRV32 SoC — architecture, synthesis and verification

A bare-metal RV32I system with a shared SPI Flash/RAM controller, memory-mapped UART/LED and single-master I²C. This documentation covers the `spi-nuevo` integration and the functional SKY130 gate-level flow. It is written to reproduce RTL and netlist tests and load independent assembly and C applications. It does not describe a completed FPGA or ASIC physical implementation.

**Boot requirement:** every firmware image must start with four NOP instructions at address zero in the current implementation. For C, put them in `startup.S`, before stack initialization. This is a verified workaround, not a demonstrated hardware root cause.

**Status:** RTL and gate-level regression successes were reported during development. Earlier detailed logs support RV32I and I²C post-synthesis results; the final application successes are user-reported. The final synthesis log is supplied, but final success logs for every test on its exact netlist are not available. See chapter 13 for evidence boundaries.

## Documentation index

1. [SoC architecture and address map](docs/01_soc_architecture.md)
2. [Unified SPI controller](docs/02_unified_spi.md)
3. [UART and LED interface](docs/03_uart_interface.md)
4. [I²C master integration and protocol](docs/04_i2c_interface.md)
5. [RTL toolchain, firmware build and Cocotb commands](docs/05_rtl_simulation.md)
6. [SKY130 synthesis, complete Yosys script and Podman commands](docs/06_sky130_synthesis.md)
7. [Gate-level testbench and complete Makefile](docs/07_post_synthesis.md)
8. [RV32I, UART and I²C verification](docs/08_functional_tests.md)
9. [Autonomous assembly Hello World](docs/09_assembly_programming.md)
10. [Bare-metal C: startup, linker, UART and build](docs/10_c_programming.md)
11. [Waveform inspection](docs/11_gtkwave_analysis.md)
12. [Four NOPs and limitations](docs/12_known_limitations.md)
13. [Results, evidence and fingerprints](docs/13_verification_results.md)

## Quick start

From a checkout containing the final sources, see chapters 5 and 6 for dependencies and full synthesis setup.

```bash
export VLSI_ROOT="$PWD"
cd cocotb
python3 -m venv .venv
source .venv/bin/activate
python -m pip install cocotb==2.1.0
make sim COCOTB_TEST_MODULES=test_rv32i IMAGE=firmware_flash.rv32i.hex
make sim COCOTB_TEST_MODULES=test_uart IMAGE=firmware_uart.hex
make sim COCOTB_TEST_MODULES=test_i2c IMAGE=firmware_i2c.hex
```

Use separate firmware images: the supplied default `firmware_flash.hex` duplicates the UART firmware. Once `build/post_sintesis_completo/femto_sky130.v` is synthesized and the full cell models are installed, run the same tests with `make -f Makefile.post.completo sim ...`. For full commands, see chapters 6–7.

For autonomous software examples, follow chapters 9–10. The current applications and monitors were untracked in the supplied Git snapshot; make sure the validated sources are present before following the commands. The three reference files absent from the latest Cocotb ZIP can be found in [reference_files](reference_files/README.md).

## Repository integration

This README is a proposed repository-level index. Preserve the existing detailed RTL README in `femtoRV/OpenLane/src/README.md` and any existing root README content that must be retained; merge this index rather than replacing unrelated documentation blindly. Copy `docs/` to the repository root. The documentation does not alter the supplied Verilog, Python or firmware source files.

## Source baseline and caveats

Prepared from the supplied RTL, Cocotb, post-synthesis, cell model and application archives, SPI memory models, environment report, commit diffs and prior simulation transcripts. Recorded branch `spi-nuevo`, last logged commit `febe120`. The original local checkout may have newer uncommitted changes. No new simulation or synthesis was run while writing this guide. The UART divisor mismatch, full-word SPI RAM stores and boot workaround are documented explicitly.
