# 12. Boot workaround, limitations and next steps

## 12.1 Four-NOP startup requirement

The current tested implementation requires the first four instructions at the reset vector to be NOPs (`addi x0,x0,0`, machine word `0x00000013`). This is an empirical software boot convention, not an RV32I specification requirement. Use it at `_start` in every assembly application and in the common startup file for every C application. Do not add NOPs in each C function. All five distinct final images in the supplied archive have the required 16-byte prologue (the default image duplicates UART).

| Experiment | Observed outcome |
|---|---|
| C application without startup NOPs | Eight characters `00000001`, then 30/60 ms timeout; no complete target |
| C without printf, still no NOPs | Same eight characters, timeout at 40 ms; printf not necessary for the failure |
| Assembly Hello without NOPs | First decoded byte `0x00` instead of `0x48`, failure at 137480 ns |
| Assembly Hello with four NOPs | User reported correct operation |
| C startup with four NOPs | User reported successful RTL and post-synthesis execution; final source again contains printf |

Why this matters: assembly first instruction without the prologue initializes UART DATA base via `lui t1,0x400`. C first instruction initializes `sp` via `auipc` as part of `la sp,__stack_top`. Skipping or corrupting those operations could leave incorrect MMIO addresses or stack state, consistent with the failures. A possible mechanism is fetch/request synchronization or initial SPI data validity around reset. However, inspection of the state machine alone does not prove the exact cycle or prove that exactly four instructions are lost. In fact, the CPU resets into `WAIT_ALU_OR_MEM`, and SPI resets into `START`; the CPU starts fetch after busy clears and the SPI advances on the opposite edge. An actual trace is required to establish the root cause. The four NOPs may be more than the minimum necessary. Preserve the workaround for reproduction rather than attributing it to a confirmed RTL defect of a particular state.

For a future hardware fix: record first five instruction fetch addresses and returned words, check reset ordering on both clock edges, ensure the first request is accepted before the CPU consumes `mem_rdata`, add a regression whose very first instruction produces observable state, then verify both with and without the prologue. Until this is done, do not remove the NOP convention.

## 12.2 Other known limitations

| Issue | Evidence / consequence | Recommended work |
|---|---|---|
| Partial SPI RAM writes | `MappedSPI` lacks `mem_wmask`, performs full-word writes; SB/LBU test is narrow | Byte-enable or RMW implementation; all lane and halfword tests |
| UART timing | Hard-coded 27 MHz, 25 MHz sim and divider reload; predicted 120192 baud | Parameter propagation, accurate reload, measure and test real receivers |
| UART RX | Implemented but not covered by the TX tests | RX framing, ACK, overrun behavior, boundary-rate tests |
| I²C | Single-master, no arbitration or stretch timeout, ideal pull-ups | Timeout/recovery, invalid commands, stuck bus, real pull-up/signal tests |
| CPU interrupts | `interrupt_request` tied low | Separate interrupt validation if needed |
| C runtime | Current Hello has empty data/BSS; partial stores may corrupt data | Tests for global initialization, arrays, nested calls, stack bounds |
| Functional gate verification | No timing constraints or SDF; no place-and-route | STA, clock/reset constraints, physical implementation and formal equivalence where applicable |
| Wrapper | Direct `femto` top verified; TinyTapeout wrapper not the DUT | Wrapper simulation, pin checks and board integration |
| Configurable parameters | SPI/UART values hard-coded in current `femto.v` instantiations | Propagate parameters before relying on top-level overrides |

## 12.3 FPGA migration (future work, not completed)

For Cyclone IV, synthesize the RTL with the FPGA toolchain rather than using the SKY130 standard-cell netlist. Add a board top with clock/reset and correct I/O voltage constraints, infer/instantiate on-chip RAM/ROM or implement compatible SPI models in synthesizable logic, and resolve endian/byte enables and reset startup. Preserve open-drain I²C using tri-state I/O (sink zero or release), use board-compatible pull-ups, and measure actual UART baud. Re-run functional tests on the changed architecture and check timing closure. VGA and physical FPGA implementation are outside this completed verification flow.

**Sources:** supplied final RTL, earlier failed and reported successful application runs, final application images, synthesis log and test sources. Root-cause hypotheses and proposed improvements are explicitly not established results.
