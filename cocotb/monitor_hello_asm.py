"""Receive two complete Hello World messages from the physical UART TXD."""
import os
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer, ReadOnly, with_timeout

CLK_NS = 40
BIT_NS = int(os.getenv("HELLO_BIT_NS", "8320"))
TIMEOUT_MS = int(os.getenv("HELLO_TIMEOUT_MS", "20"))
REPEATS = int(os.getenv("HELLO_REPEATS", "2"))
MESSAGE = b"Hello World from femto UN\n\r"

async def sample(pin, ns):
    await Timer(ns, unit="ns")
    await ReadOnly()
    v = str(pin.value)
    assert v in ("0", "1"), f"UART: nivel desconocido {v}"
    return int(v)

async def receive_byte(txd):
    await FallingEdge(txd)
    assert await sample(txd, BIT_NS // 2) == 0, "Start incorrecto"
    value = 0
    for i in range(8):
        value |= (await sample(txd, BIT_NS)) << i
    assert await sample(txd, BIT_NS) == 1, "Stop incorrecto"
    return value

async def receive_messages(dut):
    for n in range(REPEATS):
        received = bytearray()
        for i, expected in enumerate(MESSAGE):
            b = await receive_byte(dut.TXD)
            received.append(b)
            dut._log.info("UART RX [%d:%02d]: 0x%02X %r", n+1, i, b, chr(b))
            assert b == expected, (
                f"Mensaje {n+1}, byte {i}: esperado 0x{expected:02X}, "
                f"recibido 0x{b:02X}; parcial={bytes(received)!r}"
            )
        dut._log.info("UART > %s", received.decode("ascii").rstrip("\n\r"))

@cocotb.test()
async def ejecutar_hello_asm(dut):
    assert REPEATS > 0 and BIT_NS > 0 and TIMEOUT_MS > 0
    dut.resetn.value = 0
    dut.RXD.value = 1
    dut.slave_sda_low.value = 0
    dut.slave_scl_low.value = 0
    cocotb.start_soon(Clock(dut.clk, CLK_NS, unit="ns").start())
    for _ in range(5):
        await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    await Timer(1, unit="ns")
    dut.resetn.value = 1
    await Timer(1, unit="ns")
    await with_timeout(receive_messages(dut), TIMEOUT_MS, "ms")
    dut._log.info("PASS: %d mensajes completos, %d bytes correctos por TXD",
                  REPEATS, REPEATS * len(MESSAGE))
