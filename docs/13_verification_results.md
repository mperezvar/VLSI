# 13. Verification evidence and synthesis results

## 13.1 Synthesis statistics from supplied logs

| Metric | Before IRQ tie-off | Final supplied netlist |
|---|---:|---:|
| Standard-cell area estimate (µm²) | 73158.9152 | 73207.7120 |
| Yosys cell count (includes 5 `$scopeinfo` entries in final stat) | 9300 | 9310 |
| Sequential area (µm²) | 30569.3184 | 30569.3184 |
| Sequential share | 41.78% | 41.76% |
| Final `sky130_fd_sc_hd__dfxtp_1` count | — | 1527 |
| Undriven interrupt input | Warning present | Not reported |

Final total includes 5 `$scopeinfo` metadata entries (unknown area), so it is not 9310 physical cells. The mapped standard-cell count excluding these entries is 9305. The difference between the two logs is 48.7968 µm² (+0.0667%), not a direct measurement of an interrupt block's physical area. The older baseline area of 71547.3696 µm² was reported in previous development, not included in the current synthesis archive; comparison to the final area would be +1660.3424 µm² (+2.32%), but multiple changes differ between versions. Do not attribute all of that difference to I²C alone.

The final log reports 26 unique warning messages, 234 total, and three structural checks reporting zero problems. Liberty mapping warnings and ABC multi-output warnings remain. The pre-IRQ log explicitly shows the undriven interrupt input and an earlier check with one problem. The current script uses `check -assert` before mapping. No placement/routing or physical chip/die area is inferred from this cell area.

## 13.2 Functional validation ledger

Evidence categories: **log-backed** = earlier terminal transcript or supplied Yosys log contains detailed results; **reported** = user confirmed success, but final raw log not included; **expected** = derived from the test source, not a measured run.

| Test | Expected checks | RTL status | Post-synthesis status |
|---|---|---|---|
| RV32I | 27/27 words; no X/Z valid | Reported PASS during development | Earlier log-backed PASS, 27/27 |
| UART TX | 108 bytes, 27/27 words; 8N1 and idle guard | Reported PASS | Earlier reported/log summary PASS, 108/108, 27/27 |
| I²C | 14/14 CPU results, bus ACK/NACK, stretch and event order | Reported PASS; integration commit | Earlier log-backed PASS, 14/14 and zero errors |
| Hello assembly | Two messages / 54 bytes by TXD | Reported PASS after NOP fix | Reported PASS after NOP fix |
| Hello C | Receive target, LED if enabled | Reported PASS after NOP fix | Reported PASS after NOP fix |

Earlier post-synthesis runs documented in the conversation:

| Test | Simulated time | Host runtime | Evidence |
|---|---:|---:|---|
| RV32I | 555980 ns | 9.14 s | Earlier transcript |
| UART | 16166829 ns | 234.52 s | Earlier development result summary; raw UART log not present in latest archive |
| I²C | 1140220 ns | 17.71 s | Earlier transcript |
| I²C full internal VCD | 1140220 ns | 38.52 s | Earlier transcript |

These measurements are run-specific, not performance promises. The earlier regression transcripts do not uniquely establish a hash match to the final IRQ-corrected netlist. The final synthesis log and current netlist were supplied, but final per-test successful logs/XML and VCDs were not included in the latest archives. The user confirmed successful application runs before/after synthesis. No new simulation or synthesis was executed during preparation of this documentation; re-run the complete commands and capture results for formal reproducibility. In particular, obtain final regression logs after the interrupt correction, and verify whether `HELLO_LED=1` was enabled for the successful C test.

## 13.3 Firmware checks performed during documentation

| Image | Payload bytes (before trailing FF padding) | Image bytes | Boot NOPs |
|---|---:|---:|---|
| `firmware_flash.rv32i.hex` | 428 | 4096 | 4 |
| `firmware_uart.hex` | 428 | 428 | 4 |
| `firmware_i2c.hex` | 348 | 348 | 4 |
| `firmware_hello_asm.hex` | 1008 | 4096 | 4 |
| `firmware_hello.hex` | 1184 | 4096 | 4 |

`firmware_flash.hex` is identical to the supplied UART image; do not use it for the RV32I result-bus test. All five distinct images begin with exactly the required sequence of four NOP encodings. C image and `hello.bin` were compared byte-for-byte, including FF padding. The C ELF listing has zero-size `.data` and `.bss`. These are actual static checks performed on the uploaded archives, not a simulation result. Rebuilding short images with the padded converter will change file hashes while preserving payload bytes.

## 13.4 Record the final reproducible evidence

```bash
cd "$VLSI_ROOT"
git rev-parse HEAD
git status --short
sha256sum build/post_sintesis_completo/femto_sky130.v \
          cocotb/firmware_flash.rv32i.hex cocotb/firmware_uart.hex \
          cocotb/firmware_i2c.hex cocotb/firmware_hello_asm.hex \
          cocotb/firmware_hello.hex
cd cocotb
grep -aH 'TESTS=' debug_*.log
ls -lh results*.xml
```

Capture separate logs/XML for each run, along with the actual source commit (or diff for uncommitted application files), simulator and container versions. Save selected VCD/GTKWave screenshots as supporting evidence if needed. Keep generated files separate from source-controlled scripts. Do not claim exact final test timings without their logs.

## 13.5 SHA-256 fingerprints of the supplied files

These identify the uploaded inputs used for documentation. Paths are labels, not claims that every file is already tracked in the repository. They provide a comparison point for future runs.

| Artifact | SHA-256 |
|---|---|
| `RTL/femto.v` | `d002c2c22d863c8fcea02ada9c5002b97c274ed41890f16edbb9a895e64b1cd7` |
| `RTL/perip_i2c.v` | `9363465fda4d2793562438849c4bfb87e3d670cf2dbe9badf2980909cc5aee1c` |
| `RTL/MappedSPI.v` | `94ea725538059bb0f39065708632a709470875d8b4bfba7852e37f47981ce391` |
| `Netlist` | `185448804b134115365c3718253393578828ed4bd1da12051d2535711ae89347` |
| `Yosys script` | `ed4ab0ce2685b2b3bb86526099216dfc290caf0e14680ddbce3f7510f7400596` |
| `Yosys log` | `6707ccee1a7a4a6d0e57be7ac39612203694bdaa05469ba897984dec68a3c495` |
| `C binary` | `1f6431825fd8dc8a050635836483ca4ac1e98201082b2fdd080c7a2450ee5de4` |
| `firmware_flash.hex` | `3add9b1cd266e628e1b430426173897f6d10aee2ad6e4c9ccc5f4dfccf6c0dc7` |
| `firmware_flash.rv32i.hex` | `820670d30759981bea06b27fed28dde44993956617a578a0699fd03a0099c6c1` |
| `firmware_hello.hex` | `e3a8462aa671e523c0ade43a47a5bd692c60c881907ca636f84020d8ce8c369e` |
| `firmware_hello_asm.hex` | `48e62df5b2b44902813def4bdd19e5c526b9ed84c7e3a565c7505584debf1f6d` |
| `firmware_i2c.hex` | `7a1359872a3a9915bcc2872bfdfecaf9fe448219b23a85d7934285cb7363efc5` |
| `firmware_uart.hex` | `3add9b1cd266e628e1b430426173897f6d10aee2ad6e4c9ccc5f4dfccf6c0dc7` |

**Source basis:** final and pre-IRQ Yosys logs in `post_sintesis.zip`, final RTL and firmware/application archives, environment report, prior terminal transcripts and user confirmation. Tests were documented, not independently re-executed.
