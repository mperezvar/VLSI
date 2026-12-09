"""Prueba RV32I con acumulación de errores y diagnóstico del bus."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, FallingEdge

# Deben coincidir con los operandos de program.S.
# Para el firmware anterior, cambiar a X1 = 10 y X2 = 3.
X1 = 58
X2 = 546
# Dirección de AUIPC cuando REPORTAR contiene únicamente sw.
AUIPC_PC = 0x000000C4
MASK32 = 0xFFFFFFFF


def u32(value):
    return value & MASK32


# Reproduce la lógica de los seis bloques de saltos del assembly:
# cuando no se toma el salto, x3 se reemplaza por 99 antes de sumar 1.
resultado_saltos = 0
for condicion in (True, X1 != X2, X2 < X1, X1 >= X2,
                  u32(X2) < u32(X1), u32(X1) >= u32(X2)):
    resultado_saltos = (resultado_saltos if condicion else 99) + 1

ESPERADO = [
    ("ADD", u32(X1 + X2)),
    ("SUB", u32(X1 - X2)),
    ("AND", u32(X1 & X2)),
    ("OR", u32(X1 | X2)),
    ("XOR", u32(X1 ^ X2)),
    ("SLL", u32(X2 << (X2 & 31))),
    ("SRL", u32(X1) >> (X2 & 31)),
    ("SRA", u32(-16 >> (X2 & 31))),
    ("SLT", int(X2 < X1)),
    ("SLTU", int(u32(X2) < u32(X1))),
    ("ADDI", u32(X1 - 2)),
    ("ANDI", u32(X1 & 6)),
    ("ORI", u32(X2 | 8)),
    ("XORI", u32(X1 ^ 3)),
    ("SLLI", u32(X2 << 4)),
    ("SRLI", u32(X1) >> 1),
    ("SRAI", u32(-16 >> 2)),
    ("SLTI", int(X2 < 10)),
    ("SLTIU", int(u32(X2) < 10)),
    ("LUI", 0x12345000),
    ("AUIPC", AUIPC_PC),
    ("SW/LW (SPI RAM)", u32(X1)),
    ("SB/LBU (SPI RAM)", 127),
    ("BEQ/BNE/BLT/BGE/BLTU/BGEU", resultado_saltos),
    ("JAL", resultado_saltos + 1),
    ("JALR", resultado_saltos + 2),
    ("FIN", 0x55),
]


def señal(dut, ruta):
    """Una señal ausente (p. ej. netlist) no debe interrumpir el diagnóstico."""
    try:
        obj = dut
        for nombre in ruta.split("."):
            obj = getattr(obj, nombre)
        return str(obj.value)
    except (AttributeError, ValueError, TypeError):
        return "N/D"


def diagnostico(dut):
    for etiqueta, ruta in (
        ("PC", "uut.CPU.PC"),
        ("Instrucción", "uut.CPU.instr"),
        ("mem_address", "uut.mem_address"),
        ("mem_wmask", "uut.mem_wmask"),
        ("mem_wdata", "uut.mem_wdata"),
        ("mem_rdata", "uut.mem_rdata"),
        ("SPI CS_N FLASH", "spi_cs_n"),
        ("SPI CS_N RAM", "spi_cs_n_ram"),
        ("SPI CLK", "spi_clk"),
        ("SPI MOSI", "spi_mosi"),
        ("SPI MISO", "spi_miso"),
        ("UART TXD", "TXD"),
    ):
        dut._log.info("%-16s = %s", etiqueta, señal(dut, ruta))


@cocotb.test()
async def probar_rv32i(dut):
    dut.resetn.value = 0
    dut.RXD.value = 1
    cocotb.start_soon(Clock(dut.clk, 40, unit="ns").start())

    for _ in range(5):
        await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.resetn.value = 1

    indice = 0
    correctas = 0
    fallos = []
    ciclos_desconocidos = 0
    desconocido_anterior = False
    max_ciclos = 250_000

    for ciclo in range(max_ciclos):
        # Se conserva el punto de muestreo del test original.
        await FallingEdge(dut.clk)
        valido = str(dut.resultado_valido.value)

        if valido not in ("0", "1"):
            ciclos_desconocidos += 1
            # Evita repetir cientos de mensajes si X/Z permanece activo.
            if not desconocido_anterior:
                dut._log.error("resultado_valido desconocido: %s; ciclo %d",
                               valido, ciclo)
                diagnostico(dut)
            desconocido_anterior = True
            continue

        desconocido_anterior = False
        if valido == "0":
            continue

        nombre, esperado = ESPERADO[indice]
        pc = señal(dut, "uut.CPU.PC")
        try:
            obtenido = int(dut.resultado.value)
        except (ValueError, TypeError):
            obtenido = None

        if obtenido == esperado:
            correctas += 1
            dut._log.info("OK   %-27s = 0x%08X | PC=%s",
                          nombre, obtenido, pc)
        else:
            recibido = (f"0x{obtenido:08X}" if obtenido is not None
                        else str(dut.resultado.value))
            mensaje = (f"{nombre}: esperado 0x{esperado:08X}, "
                       f"recibido {recibido} | PC={pc} | ciclo={ciclo}")
            fallos.append(mensaje)
            dut._log.error("FAIL %s", mensaje)
            diagnostico(dut)

        # Siempre avanzar, tanto en PASS como en FAIL.
        indice += 1
        if indice == len(ESPERADO):
            break

    pendientes = len(ESPERADO) - indice
    if pendientes:
        dut._log.error("Timeout: %d/%d resultados", indice, len(ESPERADO))
        diagnostico(dut)

    dut._log.info("========== RESUMEN RV32I ==========")
    dut._log.info("Correctas: %d", correctas)
    dut._log.info("Fallidas: %d", len(fallos))
    dut._log.info("Pendientes: %d", pendientes)
    dut._log.info("Ciclos con resultado_valido X/Z: %d", ciclos_desconocidos)
    for fallo in fallos:
        dut._log.error("  %s", fallo)
    for nombre, _ in ESPERADO[indice:]:
        dut._log.warning("  PENDIENTE: %s", nombre)

    # Único assert: se ejecuta al finalizar todas las comprobaciones
    # o al alcanzar el límite de ciclos.
    assert not (fallos or pendientes or ciclos_desconocidos), (
        f"RV32I: {correctas}/{len(ESPERADO)} correctas, "
        f"{len(fallos)} fallidas, {pendientes} pendientes, "
        f"{ciclos_desconocidos} ciclos X/Z"
    )
