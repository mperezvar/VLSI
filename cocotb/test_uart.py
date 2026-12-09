"""Verificacion funcional TX UART del SoC FemtoRV (Cocotb 2.x).

Firmware asociado: program_uart.S. Receptor 8N1, LSB primero,
cuatro bytes little-endian por resultado. No usa señales internas RTL.
"""
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer, ReadOnly, with_timeout, SimTimeoutError
from cocotb.utils import get_sim_time

CLK_NS = 40
BAUD = 115200
BIT_NS = round(1_000_000_000 / BAUD)
BYTE_TIMEOUT_MS = 3
GUARD_US = 1000

# Correspondientes exactamente a program_uart.S, x1=58, x2=546.
# AUIPC usa su direccion de enlace, comprobada en el ELF (0xC4).
ESPERADO = [
    ("ADD", 0x0000025C),
    ("SUB", 0xFFFFFE18),
    ("AND", 0x00000022),
    ("OR", 0x0000023A),
    ("XOR", 0x00000218),
    ("SLL", 0x00000888),
    ("SRL", 0x0000000E),
    ("SRA", 0xFFFFFFFC),
    ("SLT", 0),
    ("SLTU", 0),
    ("ADDI", 56),
    ("ANDI", 2),
    ("ORI", 554),
    ("XORI", 57),
    ("SLLI", 8736),
    ("SRLI", 29),
    ("SRAI", 0xFFFFFFFC),
    ("SLTI", 0),
    ("SLTIU", 0),
    ("LUI", 0x12345000),
    ("AUIPC", 0x000000C4),
    ("SW/LW (SPI RAM)", 58),
    ("SB/LBU (SPI RAM)", 127),
    ("BEQ/BNE/BLT/BGE/BLTU/BGEU", 100),
    ("JAL", 101),
    ("JALR", 102),
    ("FIN", 0x55),
]


async def muestrear(txd, demora_ns):
    await Timer(demora_ns, unit="ns")
    await ReadOnly()
    return str(txd.value)


async def recibir_byte(txd):
    """Devuelve (byte o None, errores de trama, instante de inicio en ns).

    Se consumen los diez bits incluso si hay X/Z o un stop incorrecto,
    para no abandonar de inmediato las siguientes comprobaciones.
    """
    await with_timeout(FallingEdge(txd), BYTE_TIMEOUT_MS, "ms")
    inicio = get_sim_time(unit="ns")
    errores = []
    start = await muestrear(txd, BIT_NS // 2)
    if start != "0":
        errores.append(f"start={start}, esperado 0")
    dato = 0
    desconocido = False
    for i in range(8):
        bit = await muestrear(txd, BIT_NS)
        if bit not in ("0", "1"):
            errores.append(f"D{i}={bit}")
            desconocido = True
        else:
            dato |= int(bit) << i
    stop = await muestrear(txd, BIT_NS)
    if stop != "1":
        errores.append(f"stop={stop}, esperado 1")
    return (None if desconocido else dato), errores, inicio


def fmt_byte(byte):
    return "XX" if byte is None else f"{byte:02X}"


@cocotb.test()
async def probar_uart(dut):
    dut.resetn.value = 0
    dut.RXD.value = 1
    cocotb.start_soon(Clock(dut.clk, CLK_NS, unit="ns").start())
    for _ in range(5):
        await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    await Timer(1, unit="ns")
    dut.resetn.value = 1
    await Timer(1, unit="ns")
    await ReadOnly()

    correctas = 0
    procesadas = 0
    bytes_recibidos = 0
    fallos = []
    problemas = []
    if str(dut.TXD.value) != "1":
        msg = f"TXD no esta en reposo tras reset: {dut.TXD.value}"
        problemas.append(msg)
        dut._log.error(msg)

    dut._log.info("UART 8N1: %d baudios, bit nominal %d ns", BAUD, BIT_NS)
    for nombre, esperado in ESPERADO:
        datos = []
        errores_palabra = []
        incompleta = False
        for i in range(4):
            try:
                byte, errores, inicio = await recibir_byte(dut.TXD)
            except SimTimeoutError:
                msg = (f"Timeout en {nombre}, byte {i}: sin inicio durante "
                       f"{BYTE_TIMEOUT_MS} ms; recibidos: "
                       + " ".join(map(fmt_byte, datos)))
                problemas.append(msg)
                dut._log.error(msg)
                incompleta = True
                break
            datos.append(byte)
            bytes_recibidos += 1
            dut._log.info("UART %-26s byte[%d]=%s | inicio=%s ns",
                          nombre, i, fmt_byte(byte), inicio)
            for error in errores:
                errores_palabra.append(f"byte {i}: {error}")
                dut._log.error("TRAMA %s byte %d: %s", nombre, i, error)

        # Sin delimitadores en el protocolo, no se puede recuperar de forma
        # fiable el indice tras perder un byte. Finalizar con pendientes.
        if incompleta:
            break
        procesadas += 1
        obtenido = (int.from_bytes(bytes(datos), "little")
                    if all(b is not None for b in datos) else None)
        recibido = "X/Z" if obtenido is None else f"0x{obtenido:08X}"
        if obtenido == esperado and not errores_palabra:
            correctas += 1
            dut._log.info("OK   %-26s = %s", nombre, recibido)
        else:
            msg = (f"{nombre}: esperado 0x{esperado:08X}, recibido {recibido}; "
                   f"bytes={' '.join(map(fmt_byte, datos))}")
            if errores_palabra:
                msg += "; " + "; ".join(errores_palabra)
            fallos.append(msg)
            dut._log.error("FAIL %s", msg)

    # Detecta transmisiones extra tras FIN en una ventana limitada.
    if procesadas == len(ESPERADO):
        if str(dut.TXD.value) != "1":
            problemas.append("TXD no esta alto al terminar la ultima trama")
        try:
            await with_timeout(FallingEdge(dut.TXD), GUARD_US, "us")
        except SimTimeoutError:
            pass
        else:
            problemas.append("Actividad TXD inesperada despues de FIN")
            dut._log.error(problemas[-1])
        await ReadOnly()
        if str(dut.TXD.value) != "1":
            problemas.append("TXD no esta alto al concluir la ventana de reposo")

    pendientes = len(ESPERADO) - procesadas
    dut._log.info("========== RESUMEN UART TX ==========")
    dut._log.info("Bytes recibidos: %d/%d", bytes_recibidos, 4 * len(ESPERADO))
    dut._log.info("Palabras correctas: %d/%d", correctas, len(ESPERADO))
    dut._log.info("Palabras fallidas: %d", len(fallos))
    dut._log.info("Palabras pendientes: %d", pendientes)
    for msg in fallos + problemas:
        dut._log.error("  %s", msg)
    for nombre, _ in ESPERADO[procesadas:]:
        dut._log.warning("  PENDIENTE: %s", nombre)
    assert not (fallos or problemas or pendientes), (
        f"UART TX: {correctas}/{len(ESPERADO)} correctas; "
        f"{len(fallos)} fallidas, {pendientes} pendientes, "
        f"{len(problemas)} problemas adicionales"
    )
