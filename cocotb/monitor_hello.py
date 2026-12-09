"""Monitor UART de aplicación C para el testbench FemtoRV."""
import os
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer, ReadOnly, with_timeout

CLK_NS = 40
BIT_NS = int(os.getenv("HELLO_BIT_NS", "8320"))
TIMEOUT_MS = int(os.getenv("HELLO_TIMEOUT_MS", "30"))
CHECK_LED = os.getenv("HELLO_LED", "0") == "1"
TARGET = b"Hello C World!"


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


async def receive_message(dut):
    output = bytearray()
    line = bytearray()
    while True:
        b = await receive_byte(dut.TXD)
        output.append(b)

        dut._log.info(
            "UART RX: 0x%02X | ASCII: %r",
            b,
            chr(b)
        )

        
        if b in (10, 13):
            if line:
                dut._log.info("UART > %s", line.decode("ascii", errors="replace"))
                line.clear()
        else:
            line.append(b)
        if TARGET in output:
            if line:
                dut._log.info("UART > %s", line.decode("ascii", errors="replace"))
            return bytes(output)


async def observe_led(dut):
    await ReadOnly()
    if str(dut.LEDS.value) != "1":
        await RisingEdge(dut.LEDS)
    dut._log.info("LED encendido")
    await FallingEdge(dut.LEDS)
    dut._log.info("LED apagado")
    await RisingEdge(dut.LEDS)
    dut._log.info("LED encendido nuevamente")


@cocotb.test()
async def ejecutar_hello(dut):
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
    output = await with_timeout(receive_message(dut), TIMEOUT_MS, "ms")
    dut._log.info("Salida UART capturada: %r", output)
    if CHECK_LED:
        # Pasar al siguiente paso temporal antes de entrar en ReadOnly.
        await Timer(1, unit="ns")
        await with_timeout(observe_led(dut), TIMEOUT_MS, "ms")
    dut._log.info("PASS: mensaje de la aplicacion C recibido por TXD")
