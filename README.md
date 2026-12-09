## Novedades de branch spi-nuevo

# FemtoRV SoC — RV32I, SPI, UART e I²C

Sistema en chip (SoC) basado en el procesador **FemtoRV32**, implementado en Verilog RTL. El proyecto integra un controlador SPI compartido para memoria Flash y RAM, una interfaz UART y un controlador I²C Master, mediante un bus de memoria de 32 bits y periféricos mapeados en memoria (MMIO).

El objetivo es verificar funcionalmente la arquitectura con Cocotb, sintetizarla con Yosys y la biblioteca SKY130, y posteriormente adaptarla a una FPGA Altera Cyclone IV.

> **Estado:** SPI, UART TX e I²C cuentan con pruebas funcionales RTL aprobadas durante el desarrollo. La regresión completa de la última revisión, la síntesis del SoC con I²C y su implementación física permanecen pendientes de confirmación. Rama de desarrollo: `spi-nuevo`.

## Contenido

- [Arquitectura](#arquitectura)
- [Mapa de memoria](#mapa-de-memoria)
- [Asignación de pines](#asignación-de-pines)
- [Controlador SPI unificado](#controlador-spi-unificado)
- [Interfaz UART](#interfaz-uart)
- [Interfaz I²C](#interfaz-i²c)
- [Estructura del repositorio](#estructura-del-repositorio)
- [Instalación y simulación](#instalación-y-simulación)
- [Compilación del firmware](#compilación-del-firmware)
- [Resultados de verificación](#resultados-de-verificación)
- [Depuración con GTKWave](#depuración-con-gtkwave)
- [Síntesis y trabajo futuro](#síntesis-y-trabajo-futuro)

## Arquitectura

```mermaid
flowchart TD
    CPU["FemtoRV32 · RV32I"] <-->|"Bus de 32 bits"| DEC["Decodificador de direcciones y MUX de lectura"]
    DEC <--> SPI["MappedSPI"]
    DEC <--> UART["Peripheral UART"]
    DEC <--> I2C["Peripheral I²C Master"]
    SPI <-->|"SPI · CS_N_FLASH"| FLASH["SPI Flash · firmware"]
    SPI <-->|"SPI · CS_N_RAM"| RAM["SPI RAM · datos"]
    UART <-->|"TXD / RXD"| HOST["Dispositivo UART"]
    I2C <-->|"SDA / SCL · open-drain"| SLAVE["Dispositivo I²C externo"]
```

La Flash contiene el programa RV32I. La RAM almacena datos y los periféricos se controlan mediante instrucciones de carga y almacenamiento, sin modificar la ISA del procesador.

| Señal del bus | Ancho | Función |
| --- | ---: | --- |
| `mem_address` | 32 | Dirección solicitada por la CPU |
| `mem_wdata` | 32 | Datos de escritura |
| `mem_rdata` | 32 | Datos de lectura |
| `mem_wmask` | 4 | Máscara de escritura por byte |
| `mem_rstrb` | 1 | Solicitud de lectura |
| `spi_rbusy`, `spi_wbusy` | 1 cada una | Espera durante transacciones de memoria SPI |

Las señales de acceso se derivan de `wr = |mem_wmask` y `rd = mem_rstrb`. La CPU espera durante los accesos SPI mediante las señales de ocupación; el periférico I²C se controla por *polling* de su propio estado.

### Configuración de reloj

| Parámetro | Valor |
| --- | --- |
| Reloj nominal del SoC (`CLK_FREQ`) | 27 MHz |
| Reloj de las pruebas Cocotb | 25 MHz (40 ns) |
| UART | 115200 baudios configurados |
| I²C | 100 kHz objetivo, divisor configurable |
| Reset del SoC | Activo en bajo |

El testbench I²C configura 25 MHz para el divisor del nuevo periférico. La instancia UART original emplea una constante de 27 MHz; se debe armonizar con el reloj real y revisar `uart.v` antes de la implementación física. El PASS funcional no reemplaza la comprobación de baudrate y márgenes temporales.

## Mapa de memoria

El decodificador selecciona la región mediante `mem_address[31:16]`.

| Periférico | Selector | Dirección base | Ventana de decodificación |
| --- | --- | --- | --- |
| SPI Flash | `0x0000` | `0x00000000` | `0x00000000–0x0000FFFF` |
| SPI RAM | `0x0001` | `0x00010000` | `0x00010000–0x0001FFFF` |
| UART | `0x0040` | `0x00400000` | `0x00400000–0x0040FFFF` |
| I²C | `0x0041` | `0x00410000` | `0x00410000–0x0041FFFF` |

Las ventanas indican regiones decodificadas, no capacidades físicas de memoria ni registros válidos en todas las direcciones. La UART utiliza los cinco bits inferiores de la dirección; I²C decodifica los offsets de 16 bits.

## Asignación de pines

El módulo superior `tt_um_femto` conserva la interfaz estándar de Tiny Tapeout. El módulo `femto` contiene la CPU y los periféricos.

| Pin lógico | Señal | Dirección |
| --- | --- | --- |
| `ui_in[0]` | SPI MISO | Entrada |
| `ui_in[2]` | UART RXD | Entrada |
| `uo_out[0]` | SPI MOSI | Salida |
| `uo_out[2]` | SPI CS Flash (activo en bajo) | Salida |
| `uo_out[3]` | SPI CS RAM (activo en bajo) | Salida |
| `uo_out[5]` | SPI CLK | Salida |
| `uo_out[6]` | LED | Salida |
| `uo_out[7]` | UART TXD | Salida |
| `uio[0]` | I²C SDA | Bidireccional open-drain |
| `uio[1]` | I²C SCL | Bidireccional open-drain |
| `clk` | Reloj | Entrada |
| `rst_n` | Reset activo en bajo | Entrada |

Los demás GPIO se reservan. En I²C, `uio_out` permanece a cero y `uio_oe[0]` y `uio_oe[1]` habilitan el nivel bajo correspondiente. Con OE desactivado, el pin se libera y el nivel alto se obtiene mediante una resistencia pull-up. Los niveles se leen por `uio_in[0]` y `uio_in[1]`. En hardware se requieren pull-ups compatibles con la tensión del banco de E/S y la capacitancia del bus.

## Controlador SPI unificado

`MappedSPI.v` sustituye los controladores independientes de Flash y RAM. Ambos dispositivos comparten MOSI, MISO y reloj SPI, con señales de selección independientes.

- FSM de cuatro estados: `START`, `WAIT_INST`, `SEND`, `RECEIVE`.
- Un contador de bits y registros de desplazamiento compartidos para el camino de datos.
- SPI modo 0: reloj inactivo en bajo, desplazamiento en flanco descendente y recepción en flanco ascendente.
- Flash de lectura (`0x03`) y RAM de lectura/escritura (`0x03` / `0x02`).
- Encabezado de 32 bits: comando de 8 bits y dirección de 24 bits; transferencia de datos de 32 bits.
- Semiperiodos configurados en 1 ciclo para Flash y 5 ciclos para RAM en la instancia de referencia.

```mermaid
stateDiagram-v2
    [*] --> START
    START --> WAIT_INST
    WAIT_INST --> SEND: Solicitud válida
    SEND --> RECEIVE: Encabezado completo
    RECEIVE --> START: Datos completos
```

La versión de referencia de `MappedSPI` alinea direcciones a palabra de 32 bits y no recibe `mem_wmask` directamente. Las pruebas `SB/LBU` constituyen casos funcionales concretos, no una garantía de escrituras parciales en todas las posiciones. Se recomienda añadir pruebas de `SB` y `SH` sobre cada posición y comprobar la conservación de bytes vecinos. La reducción de área por unificación se cuantificará con síntesis bajo condiciones equivalentes.

## Interfaz UART

El periférico `perip_uart.v` conecta el bus de la CPU con `uart.v`. El registro de datos TX almacena los ocho bits menos significativos de la palabra escrita.

| Dirección | Escritura | Lectura |
| --- | --- | --- |
| `0x00400008` | Byte TX | Byte RX |
| `0x00400010` | Control | Estado |

| Bit | Control (escritura) | Estado (lectura) |
| ---: | --- | --- |
| 0 | `rx_ack` | — |
| 2 | LED | — |
| 3 | `tx_wr` | — |
| 7 | — | `rx_error` |
| 8 | — | `rx_avail` |
| 9 | — | `tx_busy` |

Para transmitir un byte, el firmware carga el registro de datos, activa el bit 3, espera que `tx_busy` se active, desactiva `tx_wr` y espera el final de la transmisión.

### Verificación de la salida serial

Se distinguen dos pruebas independientes:

1. `test_rv32i.py` observa las escrituras de 32 bits en el bus de memoria (`0x00400008`).
2. `test_uart.py` decodifica el pin `TXD` como tramas 8N1, verifica los bits de inicio y parada y reconstruye cada resultado de 32 bits a partir de cuatro bytes little-endian.

Por ejemplo, `0x0000025C` (58 + 546) se transmite como `5C 02 00 00`.

En `program.S`, la macro `REPORTAR` debe generar una sola escritura por resultado del test de bus. En `program_uart.S`, la macro llama a `enviar_palabra` para producir cuatro tramas. Mezclar ambas estrategias produce escrituras adicionales en el mismo registro y desincroniza el monitor del bus.

La prueba UART TX se reportó aprobada en RTL; la recepción UART RX todavía requiere una prueba independiente.

## Interfaz I²C

`perip_i2c.v` implementa un controlador maestro single-master, con reloj objetivo de 100 kHz y direccionamiento de siete bits gestionado por firmware. El procesador inicia operaciones mediante registros MMIO y consulta su estado sin bloquear el bus de CPU.

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> START: 0x01
    START --> IDLE
    IDLE --> TRANSFER: 0x04 / 0x08 / 0x18
    TRANSFER --> ACK: 8 bits
    ACK --> IDLE
    IDLE --> STOP: 0x02
    STOP --> IDLE
```

La FSM utiliza un contador de fase, un contador de bits, un divisor de reloj y un registro de desplazamiento de ocho bits compartido entre TX y RX. Las líneas de entrada se sincronizan con el reloj del sistema. El controlador conserva SCL bajo entre comandos de una transacción activa.

### Registros MMIO

| Dirección | Registro | Acceso | Función |
| --- | --- | --- | --- |
| `0x00410000` | `DATA` | R/W | Cargar byte TX o recuperar byte RX |
| `0x00410004` | `CTRL` | W | Ejecutar comando |
| `0x00410008` | `STATUS` | R | Consultar estado |

| Comando | Valor | Descripción |
| --- | --- | --- |
| START | `0x01` | Inicio o repeated START |
| STOP | `0x02` | Finalización |
| WRITE | `0x04` | Envía ocho bits y recibe ACK/NACK |
| READ + ACK | `0x08` | Recibe ocho bits y responde ACK |
| READ + NACK | `0x18` | Recibe ocho bits y responde NACK |

Los comandos son valores exclusivos, no una combinación arbitraria de operaciones.

| Bit STATUS | Nombre | Descripción |
| ---: | --- | --- |
| 0 | BUSY | Operación en progreso |
| 1 | NACK | NACK recibido del esclavo |
| 2 | DONE | Operación finalizada |
| 3 | ERROR | Comando inválido |
| 4 | ACTIVE | Transacción iniciada |
| 31:5 | — | Reservados a cero |

`DONE`, `NACK` y `ERROR` se limpian al aceptar un comando nuevo. `ACTIVE` puede permanecer a uno con `BUSY=0` entre operaciones. No escribir `DATA` ni `CTRL` mientras `BUSY=1`. El registro `DATA` se desplaza durante la transmisión y no conserva necesariamente el byte TX original.

### Ejemplo de firmware RV32I

El siguiente fragmento ilustra un START y el envío de la dirección de escritura `0xA0` (dirección I²C de siete bits `0x50`). El código real de prueba está en `program_i2c.S`.

```asm
    lui x20, 0x410       # Base I2C: 0x00410000
    addi x5, x0, 1
    sw x5, 4(x20)        # START
wait_start:
    lw x6, 8(x20)
    andi x7, x6, 1
    bne x7, x0, wait_start

    addi x5, x0, 0xA0
    sw x5, 0(x20)        # DATA
    addi x5, x0, 4
    sw x5, 4(x20)        # WRITE
wait_write:
    lw x6, 8(x20)
    andi x7, x6, 1
    bne x7, x0, wait_write
    andi x7, x6, 2       # Comprobar NACK
    # Continuar o terminar con STOP según el resultado.
```

Es una secuencia parcial ilustrativa. Un firmware de aplicación debe manejar errores y límites de espera, y terminar correctamente la transacción con STOP.

### Prueba de comunicación I²C

El testbench emplea redes `tri1` para representar pull-ups ideales y un esclavo externo controlado desde Cocotb. Se comprueban tanto las señales SDA/SCL como los resultados que lee el procesador.

```text
START  A0 ACK  12 ACK  repeated START  A1 ACK
       A5 ACK  3C NACK  STOP
START  A2 NACK STOP
```

- `A0` y `A1`: dirección de escritura y lectura del esclavo simulado `0x50`.
- `12`: puntero de registro enviado al esclavo.
- `A5` y `3C`: bytes devueltos por el esclavo.
- `A2`: dirección de escritura de un dispositivo inexistente (`0x51`).
- Clock stretching: el esclavo mantiene SCL bajo durante 30 µs adicionales tras la liberación del master.

El controlador no implementa arbitraje multi-master, direccionamiento de diez bits, FIFO, interrupciones, recuperación automática del bus ni timeout de clock stretching en hardware. El modelo es un esclavo de prueba dirigido por una secuencia, no una EEPROM completa.

## Estructura del repositorio

Árbol de los archivos relevantes para la arquitectura y la verificación (no exhaustivo):

```text
VLSI/
├── femtoRV/
│   ├── OpenLane/src/
│   │   ├── femto.v
│   │   ├── femtorv32_quark_un_irq.v
│   │   ├── MappedSPI.v
│   │   ├── perip_uart.v
│   │   ├── uart.v
│   │   └── perip_i2c.v
│   ├── cores/
│   │   ├── sim_spi_flash/spiflash.v
│   │   └── sim_spi_ram/spiram.v
│   └── firmware/asm/fix_shift.py
├── cocotb/
│   ├── Makefile
│   ├── tb_cocotb.v
│   ├── bin_to_hex.py
│   ├── test_rv32i.py
│   ├── program.S
│   ├── firmware_flash.hex
│   ├── test_uart.py
│   ├── program_uart.S
│   ├── firmware_uart.hex
│   ├── test_i2c.py
│   ├── program_i2c.S
│   └── firmware_i2c.hex
└── README.md
```

## Instalación y simulación

### Requisitos

Entorno Linux con Git, Python y `venv`, GNU Make, Icarus Verilog (`iverilog` y `vvp`), Cocotb 2.x, GTKWave (opcional), y Clang/LLD/LLVM para regenerar firmwares RISC-V.

Ejemplo para Debian/Ubuntu (los nombres de paquetes pueden variar según la distribución):

```bash
sudo apt update
sudo apt install git make python3 python3-venv iverilog gtkwave clang lld llvm
```

### Obtener el proyecto

```bash
git clone --branch spi-nuevo https://github.com/mperezvar/VLSI.git
cd VLSI/cocotb
python3 -m venv .venv
source .venv/bin/activate
python -m pip install 'cocotb>=2.0,<3'

iverilog -V
cocotb-config --version
```

El clon presupone que la rama y los archivos de prueba ya fueron publicados. Para una copia existente, entrar directamente en su carpeta `cocotb`. La prueba I²C reportada utilizó Python 3.13.8, Icarus Verilog 12.0 y Cocotb 2.1.0.

### Ejecutar las pruebas RTL

El Makefile permite seleccionar el módulo Python mediante `COCOTB_TEST_MODULES` y la imagen de Flash mediante `IMAGE`, que se convierte en `+firmware=<archivo>`.

```bash
make clean

# CPU y memorias SPI: seleccionar la imagen RV32I compatible con el test.
make sim COCOTB_TEST_MODULES=test_rv32i IMAGE=firmware_flash.hex

# Transmisión serial UART.
make sim COCOTB_TEST_MODULES=test_uart IMAGE=firmware_uart.hex

# Comunicación I2C.
make sim COCOTB_TEST_MODULES=test_i2c IMAGE=firmware_i2c.hex
```

**Importante:** si `firmware_flash.hex` se sustituyó por la imagen UART durante pruebas anteriores, usar `IMAGE=firmware_flash.rv32i.hex` (si existe y es el respaldo correcto). No se debe confundir el firmware de bus con el de UART. Los operandos de `program.S`, la tabla `ESPERADO` del test y la dirección de `AUIPC` deben corresponder a la misma compilación.

### Regresión y conservación de resultados

Desde `cocotb/`, con el entorno virtual activo:

```bash
#!/usr/bin/env bash
set -o pipefail
mkdir -p regresion
rv_image=firmware_flash.hex  # Cambiar al respaldo RV32I si corresponde.
failed=0

for test in rv32i uart i2c; do
    case "$test" in
        rv32i) image="$rv_image" ;;
        uart)  image=firmware_uart.hex ;;
        i2c)   image=firmware_i2c.hex ;;
    esac
    if [[ ! -f "$image" ]]; then
        echo "Falta $image" >&2
        failed=1
        continue
    fi
    rm -f cocotb_femto.vcd results.xml
    if make sim COCOTB_TEST_MODULES="test_$test" IMAGE="$image" \
        2>&1 | tee "regresion/$test.log"; then
        echo "$test: PASS"
    else
        echo "$test: FAIL"
        failed=1
    fi
    if [[ -f cocotb_femto.vcd ]]; then
        cp cocotb_femto.vcd "regresion/$test.vcd"
    fi
    if [[ -f results.xml ]]; then
        cp results.xml "regresion/$test.xml"
    fi
done
exit "$failed"
```

Guardar este bloque como un script Bash si se quiere ejecutarlo de forma recurrente. Los resultados y las formas de onda se conservan por separado, incluso si una prueba falla.

## Compilación del firmware

El firmware se ensambla para RV32I sin biblioteca estándar, se enlaza en dirección cero y se convierte a un binario plano. El script `bin_to_hex.py` genera la imagen que carga el modelo SPI Flash mediante `$readmemh`.

```bash
# Firmware RV32I: genera firmware_flash.hex y firmware_shifted.hex.
make firmware

# Firmware I2C: genera firmware_i2c.hex sin sobrescribir las otras imágenes.
make firmware_i2c
```

Para regenerar el firmware UART:

```bash
clang --target=riscv32-unknown-elf -march=rv32i -mabi=ilp32 \
    -nostdlib -fuse-ld=lld \
    -Wl,--image-base=0 -Wl,-Ttext=0 -Wl,--no-relax \
    -o program_uart.elf program_uart.S
llvm-objcopy -O binary program_uart.elf program_uart.bin
python3 bin_to_hex.py program_uart.bin firmware_uart.hex
```

El Makefile original también contempla una imagen desplazada para pruebas anteriores de SPI. Usar la imagen sin desplazamiento que corresponda al controlador actual, salvo que se esté investigando expresamente ese comportamiento.

## Resultados de verificación

### Pruebas implementadas

| Test | Observación | Cobertura funcional | Estado informado |
| --- | --- | --- | --- |
| `test_rv32i.py` | Bus de CPU | 27 resultados previstos: aritmética, lógica, desplazamientos, comparaciones, inmediatos, memoria, saltos y FIN | PASS en etapa anterior |
| `test_uart.py` | TXD | 27 palabras de 32 bits / 108 tramas previstas, inicio, datos y parada | PASS en etapa anterior |
| `test_i2c.py` | SDA, SCL y bus CPU | 14 resultados, START/STOP, repeated START, escritura, lectura, ACK/NACK y clock stretching | PASS en RTL con I²C |

La prueba RV32I incluye `ADD`, `SUB`, `AND`, `OR`, `XOR`, `SLL`, `SRL`, `SRA`, `SLT`, `SLTU`, `ADDI`, `ANDI`, `ORI`, `XORI`, `SLLI`, `SRLI`, `SRAI`, `SLTI`, `SLTIU`, `LUI`, `AUIPC`, `SW/LW`, `SB/LBU`, saltos condicionales, `JAL` y `JALR`. Es una selección de casos funcionales, no una certificación exhaustiva de RV32I.

### Evidencia de la ejecución I²C

Resultado reportado en la simulación del 8 de diciembre de 2026:

```text
CPU OK read byte 0               = 0x000000A5
CPU OK read byte 1               = 0x0000003C
CPU OK absent address NACK       = 0x00000016
CPU OK final STOP                = 0x00000004
CPU OK FIN                       = 0x00000055
CPU results: 14/14; START/STOP: ['START', 'START', 'STOP', 'START', 'STOP']; errors: 0
test_i2c.probar_i2c passed
```

| Métrica | Resultado |
| --- | ---: |
| Resultados CPU correctos | 14/14 |
| Errores detectados | 0 |
| Tests Cocotb aprobados en esa ejecución | 1/1 |
| Tiempo simulado | 1 140 220 ns (1,14022 ms) |
| Tiempo real de la prueba | 1,89 s |
| Periodo SCL estable observado | 10,16 µs |
| Frecuencia SCL estimada | 98,43 kHz |

La frecuencia se estima a partir de flancos ascendentes consecutivos del registro de simulación, fuera del intervalo de clock stretching. No equivale a una medición física. El warning `$readmemh: Not enough words ... [0:4095]` indica que la imagen no llena toda la memoria simulada; no impidió aprobar el ensayo. No debe confundirse con `Unable to open`, que significa que el firmware no se cargó.

La prueba I²C inspecciona el protocolo en las señales resueltas; los mensajes CPU se observan en el bus, no a través de la salida UART TX. Se deja pendiente una prueba de aplicación que transmita por UART los bytes recibidos mediante I²C.

## Depuración con GTKWave

```bash
gtkwave cocotb_femto.vcd
# O una forma de onda guardada en la regresión:
gtkwave regresion/i2c.vcd
```

| Bloque | Señales de interés |
| --- | --- |
| CPU | `PC`, `instr`, `mem_address`, `mem_wdata`, `mem_rdata`, `mem_wmask` |
| SPI | `spi_clk`, `spi_mosi`, `spi_miso`, `spi_cs_n`, `spi_cs_n_ram`, `spi_rbusy`, `spi_wbusy` |
| UART | `TXD`, `RXD`, `d_in_uart`, `uart_ctrl`, `tx_wr`, `tx_busy` |
| I²C | `i2c_sda`, `i2c_scl`, `i2c_sda_drive_low`, `i2c_scl_drive_low`, `slave_sda_low`, `slave_scl_low` |
| FSM I²C | `uut.per_i2c.state`, `phase`, `bit_count`, `data_reg`, `active` |

Algunas señales están dentro de las instancias `uut`, `CPU`, `mapped_spi`, `per_uart` o `per_i2c`. Sus rutas pueden cambiar en la netlist sintetizada. Los caracteres no imprimibles que aparecen junto a mensajes de prueba provienen del bloque de depuración `BENCH`, que imprime bytes escritos en la región UART.

## Síntesis y trabajo futuro

Se mantiene el flujo de trabajo incremental: simulación RTL → síntesis lógica → simulación funcional de netlist → implementación FPGA.

La simulación funcional de la netlist no sustituye el análisis temporal ni la comprobación eléctrica del dispositivo. No se presentan métricas de área del SoC con I²C ni resultados de FPGA todavía.

## Referencias técnicas

- [FemtoRV — proyecto original](https://github.com/BrunoLevy/learn-fpga)
- [Cocotb — documentación](https://docs.cocotb.org/)
- [Icarus Verilog](https://steveicarus.github.io/iverilog/)
- [NXP UM10204 — I²C-bus specification and user manual](https://www.nxp.com/docs/en/user-guide/UM10204.pdf)
- [Tiny Tapeout — especificación GPIO](https://tinytapeout.com/specs/gpio/)
- [Yosys — documentación](https://yosyshq.readthedocs.io/)
- [SKY130 PDK — documentación](https://skywater-pdk.readthedocs.io/)



# Instalación de Herramientas – Flujo ASIC

Este documento recoge los pasos para instalar las herramientas utilizadas para trabajar con en el flujo de diseño ASIC 
## 1. Yosys

Yosys es un framework para síntesis Verilog-RTL con soporte para Verilog‑2005 y diversas capacidades de síntesis.

### Pasos de instalación:

```bash
git clone https://github.com/YosysHQ/yosys.git
cd yosys
sudo apt install make
sudo apt-get install build-essential clang bison flex \
    libreadline-dev gawk tcl-dev libffi-dev git \
    graphviz xdot pkg-config python3 libboost-system-dev \
    libboost-python-dev libboost-filesystem-dev zlib1g-dev
make config-gcc
make
sudo make install
```

---

## 2. Icarus Verilog

Icarus Verilog es un compilador Verilog que genera netlists y soporta múltiples estándares.

### Instalación:

```bash
sudo apt-get install iverilog
```

---

## 3. GTKWave

GTKWave es un visualizador de ondas (waveform) compatible con formatos comunes como VCD.

### Instalación:

```bash
sudo apt install gtkwave
```

---

## 4. ngspice

ngspice es un simulador SPICE de código abierto para circuitos analógicos, digitales y mixtos.

### Pasos de instalación (compilación desde fuente):

```bash
# Dependencias
sudo apt-get install build-essential
sudo apt-get install libxaw7-dev

# Instalación
tar -zxvf ngspice-40.tar.gz
cd ngspice-40
mkdir release
cd release
../configure --with-x --with-readline=yes --disable-debug
make
sudo make install
```

---

## 5. OpenSTA

OpenSTA es un verificador de timing estático (Static Timing Analysis) para gates.

### Pasos de instalación:

```bash
sudo apt-get install cmake clang gcc tcl swig bison flex

git clone https://github.com/The-OpenROAD-Project/OpenSTA.git
cd OpenSTA
mkdir build
cd build
cmake ..
make
sudo make install
```

---

## 6. Magic

Magic es una herramienta de EDA para diseño físico basado en VLSI desarrollada inicialmente en UC Berkeley.

### Instalación:

```bash
sudo apt-get install m4
sudo apt-get install tcsh
sudo apt-get install csh
sudo apt-get install libx11-dev
sudo apt-get install tcl-dev tk-dev
sudo apt-get install libcairo2-dev
sudo apt-get install mesa-common-dev libglu1-mesa-dev
sudo apt-get install libncurses-dev

git clone https://github.com/RTimothyEdwards/magic
cd magic
./configure
make
sudo make install
```

---

## 7. OpenLane

OpenLane es un flujo automatizado que abarca desde RTL hasta GDSII, integrando herramientas como OpenROAD, Yosys, Magic, Netgen, KLayout, entre otras.

### Instalación de dependencias:

```bash
sudo apt-get update
sudo apt-get upgrade
sudo apt install -y build-essential python3 python3-venv python3-pip make git
```

### Instalación de Docker (requisito para algunas partes del flujo):

```bash
sudo apt install apt-transport-https ca-certificates curl software-properties-common
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg
echo "deb [arch=amd64 signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

sudo apt update
sudo apt install docker-ce docker-ce-cli containerd.io

sudo docker run hello-world
sudo groupadd docker
sudo usermod -aG docker $USER
sudo reboot
# Después del reinicio:
sudo docker run hello-world
```

### Clonar e instalar OpenLane y PDKs:

```bash
cd $HOME
git clone https://github.com/The-OpenROAD-Project/OpenLane
cd OpenLane
make
make test
```

---

## 8. Recrear el SDK de Tiny Tapeout SKY25b

El script `Docs/create_SDK_TinyTapeOut.sh` reconstruye el entorno usado para
fabricar `tt_um_femto`. Está preparado para Ubuntu o Debian Linux x86-64 y
fija las versiones históricas del proyecto, LibreLane 2.4.2, `sky130A`, Open
PDKs y `tt-support-tools`.

Sintaxis:

```bash
./Docs/create_SDK_TinyTapeOut.sh <docker|native> [setup|run|all|info]
```

Modos:

- `docker`: reproduce el flujo original de GitHub Actions usando Docker.
- `native`: ejecuta LibreLane sin Docker mediante un entorno Nix.

Acciones:

- `setup`: instala o verifica dependencias y prepara el SDK.
- `run`: ejecuta el hardening sobre un SDK preparado previamente.
- `all`: prepara el SDK y ejecuta el hardening.
- `info`: muestra rutas y versiones sin modificar el sistema.

Consultar la configuración que utilizará el script:

```bash
./Docs/create_SDK_TinyTapeOut.sh docker info
./Docs/create_SDK_TinyTapeOut.sh native info
```

Preparar el SDK y ejecutar todo el flujo:

```bash
# Flujo con Docker
./Docs/create_SDK_TinyTapeOut.sh docker all

# Flujo sin Docker
./Docs/create_SDK_TinyTapeOut.sh native all
```

También se pueden ejecutar la preparación y el hardening por separado:

```bash
./Docs/create_SDK_TinyTapeOut.sh docker setup
./Docs/create_SDK_TinyTapeOut.sh docker run

./Docs/create_SDK_TinyTapeOut.sh native setup
./Docs/create_SDK_TinyTapeOut.sh native run
```

Variables opcionales:

```bash
# Cambiar el directorio de instalación del SDK
TT_SDK_ROOT=/ruta/al/sdk ./Docs/create_SDK_TinyTapeOut.sh docker all

# Ejecutar sobre un checkout existente del proyecto
TT_PROJECT_DIR=/ruta/al/proyecto ./Docs/create_SDK_TinyTapeOut.sh docker run

# No instalar automáticamente dependencias del sistema
TT_INSTALL_DEPS=0 ./Docs/create_SDK_TinyTapeOut.sh docker setup
```

Rutas de salida predeterminadas en modo Docker:

```text
~/ttsky25b-sdk/docker/femto_UN/runs/wokwi
~/ttsky25b-sdk/docker/femto_UN/tt_submission
```

En modo `native`, `docker` se reemplaza por `native` en estas rutas. Si el
script instala Docker o Nix y solicita iniciar una sesión nueva, se debe abrir
otra terminal y ejecutar nuevamente el mismo comando.

---

## 9. Simulación del netlist fabricado de `tt_um_femto`

Los archivos preparados para la simulación del netlist final se encuentran en:

- Netlist post-layout: `tinytapeout/tt_um_femto.v`
- Testbench: `tinytapeout/tt_um_femto_TB.v`
- Reglas de compilación y ejecución: `tinytapeout/Makefile`

Ejecutar desde la raíz del repositorio:

```bash
cd tinytapeout
make tt_um_femto
```

El target compila el netlist con `USE_POWER_PINS`, `FUNCTIONAL` y
`UNIT_DELAY`, ejecuta el testbench y abre `tt_um_femto_TB.vcd` en GTKWave.

---

## 10. Análisis de bugs SPI en `tt_um_femto`

El diseño fabricado presenta tres bugs en las interfaces SPI:

### Bug 1: 65 flancos de SCK y skew CS_N/SCK

`MappedSPIFlash` genera 65 flancos de SCK mientras CS_N está bajo. El modelo
`spiflash.v` muestrea en **negedge** SCK y descarta el bit 65 incompleto. La
flash física muestrea en **posedge** SCK. Cuando CS_N baja simultáneamente con
SCK (transacciones 1 y 2), el setup es casi nulo y la flash lee 0x06 (WREN) en
lugar de 0x03 (READ). Desde la transacción 3, SCK está estable y la flash lee
correctamente 0x03.

### Bug 2: Captura de 31 bits en lectura RAM

`MappedSPIRAM` termina cuando `rcv_bitcount <= 1`, ejecutando solo 31 shifts.
El bit 31 de `rcv_data` retiene el valor de la lectura anterior.

### Bug 3: WRITE sin WREN en RAM

`MappedSPIRAM` envía WRITE 0x02 sin el comando WREN 0x06 previo. El modelo
`spiram.v` fuerza WEL=1 artificialmente, ocultando el bug. La FRAM física
ignora la escritura.



## 11. Generar la netlist post-síntesis del SoC `femto` con Podman y Yosys

Este procedimiento sintetiza el módulo `femto` que instancia el banco de pruebas de cocotb. Yosys convierte el RTL del SoC en una netlist Verilog de celdas estándar SKY130. La netlist permite simular el diseño a nivel de compuertas antes de la colocación y el ruteo.

La versión del script incluida aquí sintetiza la CPU `FemtoRV32`, la UART y los dos controladores `MappedSPIFlash` y `MappedSPIRAM`. Los modelos de las memorias SPI externas y el firmware se cargan durante la simulación.

### 11.1. Preparar el entorno

En Ubuntu, instala Podman y el soporte para entornos virtuales de Python:

```bash
sudo apt update
sudo apt install -y podman python3-venv
```

Desde cualquier carpeta dentro de tu copia del repositorio `VLSI`, ejecuta los siguientes comandos en la misma terminal:

```bash
cd "$(git rev-parse --show-toplevel)"
export VLSI_ROOT="$PWD"
export IMAGE="ghcr.io/librelane/librelane:2.4.2"

podman pull "$IMAGE"
podman --cgroup-manager=cgroupfs run --rm \
    --entrypoint yosys "$IMAGE" -V
```

El último comando debe imprimir la versión de Yosys. Se usa `--cgroup-manager=cgroupfs` para que Podman pueda iniciar el contenedor en sesiones donde `crun` falla al comunicarse con `systemd` mediante `sd-bus`.

### 11.2. Localizar o instalar la biblioteca SKY130

El script de síntesis utiliza la biblioteca `sky130_fd_sc_hd` en la condición típica de 25 °C y 1,80 V. Si ya tienes el PDK instalado, asigna a `PDK_ROOT` el directorio que **contiene** `sky130A`. Por ejemplo:

```bash
export PDK_ROOT="${PDK_ROOT:-$HOME/.volare}"
export LIB_REL="sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"

ls -lh "$PDK_ROOT/$LIB_REL"
```

Si `ls` muestra el archivo `.lib`, continúa con la sección 11.3. Si todavía no tienes el PDK, instala la revisión usada por el proyecto:

```bash
export PDK_ROOT="$HOME/ttsky25b-pdk"
python3 -m venv "$HOME/.venvs/femto-pdk"
"$HOME/.venvs/femto-pdk/bin/pip" install ciel

"$HOME/.venvs/femto-pdk/bin/ciel" enable \
    --pdk sky130 \
    --pdk-root "$PDK_ROOT" \
    0fe599b2afb6708d281543108caf8310912f54af

ls -lh "$PDK_ROOT/$LIB_REL"
```

### 11.3. Ejecutar la síntesis

Desde la raíz de `VLSI`, ejecuta:

```bash
podman --cgroup-manager=cgroupfs run --rm \
    -v "$VLSI_ROOT:/work" \
    -v "$PDK_ROOT:/pdk:ro" \
    -w /work \
    --entrypoint yosys \
    "$IMAGE" \
    -l build/post_sintesis/yosys.log \
    -s build/post_sintesis/sintetizar.ys
```

Podman monta el repositorio en `/work` y el PDK en `/pdk`. Yosys lee los archivos RTL indicados en `sintetizar.ys`, selecciona `femto` como módulo superior, aplana la jerarquía y mapea los registros y la lógica combinacional a celdas SKY130. Cada ejecución vuelve a generar la netlist y el log en la copia local del repositorio.

### 11.4. Verificar los archivos generados

```bash
ls -lh build/post_sintesis/femto_sky130.v build/post_sintesis/yosys.log
grep -m 3 'sky130_fd_sc_hd__' build/post_sintesis/femto_sky130.v
tail -n 12 build/post_sintesis/yosys.log
```

Al completar la síntesis, el log muestra `Dumping module` para `femto` y termina con `End of script`. El comando `grep` permite verificar que la netlist contiene instancias de celdas SKY130.

| Archivo | Función |
|---|---|
| `build/post_sintesis/sintetizar.ys` | Script de entrada. Define las fuentes RTL, el módulo superior, la biblioteca y los pasos de síntesis. |
| `build/post_sintesis/femto_sky130.v` | Netlist generada. Se utiliza como diseño bajo prueba en la simulación post-síntesis. |
| `build/post_sintesis/yosys.log` | Registro de la ejecución. Incluye advertencias, conteo de celdas y área estimada. |

Para comparar con el RTL, simula `femto_sky130.v` junto con los modelos Verilog de las celdas SKY130, el banco de pruebas y las memorias SPI externas. Usa el mismo firmware en ambas corridas para comparar las salidas en GTKWave. La netlist corresponde al módulo `femto` previo al layout. El archivo `tinytapeout/tt_um_femto.v` de la sección 9 corresponde al diseño fabricado.


### Documentación y diagramas

- Análisis detallado: `tinytapeout/bugs_MappedSPIFlash.md`
- Diagrama flash: `tinytapeout/spi_flash_vcd_findings.svg`
- Diagrama RAM: `tinytapeout/spi_ram_vcd_findings.svg`
- Comparación Tx1 vs Tx3: `tinytapeout/spi_flash_tx_comparison.svg`
- Tres lecturas en secuencia: `tinytapeout/spi_flash_3reads.svg`

---




## Verificación funcional con Cocotb: RV32I, SPI y UART

Se implementó un banco de pruebas automatizado mediante Cocotb
e Icarus Verilog para verificar el funcionamiento del SoC femto,
integrado por el procesador FemtoRV32, los controladores de memoria
SPI Flash y SPI RAM, y el periférico UART.

El programa de pruebas, escrito en Assembly (`program.S`), se
compila y almacena en la memoria SPI Flash simulada mediante
el archivo `firmware_flash.hex`.

### Metodología de verificación

El script `test_rv32i.py` realiza las siguientes etapas:

1. Genera un reloj de 25 MHz (período de 40 ns) e inicializa
   el procesador mediante un reset de cinco ciclos.
2. Supervisa la ejecución del programa almacenado en la
   memoria SPI Flash.
3. Verifica las escrituras de resultados en el registro de
   datos UART, ubicado en la dirección `0x00400008`.
4. Comprueba la dirección, la máscara de escritura y el dato
   de 32 bits generado por el procesador.
5. Recibe y decodifica los datos transmitidos por la señal TXD
   utilizando el protocolo UART 8N1.
6. Compara los resultados del bus y los bytes recibidos por
   UART con los valores esperados.

### Instrucciones verificadas

| Categoría | Instrucciones | Comprobaciones |
|---|---|---:|
| Aritmética | ADD, SUB | 2 |
| Lógica | AND, OR, XOR | 3 |
| Desplazamientos | SLL, SRL, SRA | 3 |
| Comparaciones | SLT, SLTU | 2 |
| Inmediatos | ADDI, ANDI, ORI, XORI, SLLI, SRLI, SRAI, SLTI, SLTIU | 9 |
| Carga de inmediatos | LUI, AUIPC | 2 |
| Acceso a SPI RAM | SW/LW, SB/LBU | 2 |
| Saltos condicionales | BEQ, BNE, BLT, BGE, BLTU, BGEU | 1 |
| Saltos incondicionales | JAL, JALR | 2 |
| Finalización | Código 0x55 | 1 |
| **Total** | | **27** |

### Verificación de la comunicación UART

Cada resultado de 32 bits se transmite como cuatro bytes
en formato little-endian, comenzando por el byte menos
significativo.

La rutina Assembly controla el inicio y la finalización
de cada transmisión mediante las señales `tx_wr` y `tx_busy`
del periférico UART.

El receptor implementado en Cocotb detecta el bit de inicio,
muestrea los ocho bits de datos y verifica el bit de parada.

Por ejemplo, para la instrucción ADD:

- Operandos: 10 y 3.
- Resultado decimal: 13.
- Resultado hexadecimal: 0x0000000D.
- Bytes transmitidos: 0D 00 00 00.

### Alcance de la prueba

| Elemento verificado | Cantidad esperada |
|---|---:|
| Resultados de 32 bits | 27 |
| Escrituras de resultados completos | 27 |
| Escrituras para transmisión UART | 108 |
| Escrituras totales al registro de datos UART | 135 |
| Bytes recibidos por TXD | 108 |

### Ejecución de la simulación

Desde la carpeta `cocotb`:

```bash
source .venv/bin/activate
make firmware
make clean
make sim IMAGE=firmware_flash.hex
```

Es necesario recompilar el firmware cada vez que se modifica
el archivo `program.S`.

Una ejecución exitosa debe finalizar con:

```text
PASS: 27 resultados RV32I, 108 bytes UART verificados
TESTS=1 PASS=1 FAIL=0 SKIP=0
```

### Visualización de resultados

Las señales generadas durante la simulación se almacenan
en el archivo `cocotb_femto.vcd`, que puede visualizarse
mediante GTKWave:

```bash
gtkwave cocotb_femto.vcd
```

Las principales señales de interés son:

| Señal | Descripción |
|---|---|
| clk | Reloj del sistema |
| resetn | Reset activo en bajo |
| mem_address | Dirección del bus de memoria |
| mem_wdata | Datos de escritura |
| mem_wmask | Máscara de escritura |
| resultado_valido | Escritura válida al registro de datos UART |
| resultado | Dato de 32 bits presente en el bus de escritura |
| spi_clk | Reloj de la memoria SPI Flash |
| spi_clk_ram | Reloj de la memoria SPI RAM |
| spi_cs_n | Selección de la memoria Flash |
| spi_cs_n_ram | Selección de la memoria RAM |
| TXD | Transmisión serial UART |
| tx_busy | Estado de transmisión UART |
| tx_wr | Solicitud de transmisión UART |

Los valores del bus de escritura deben interpretarse
únicamente cuando `resultado_valido` se encuentra activo.

### Limitaciones

Esta prueba permite verificar casos específicos de ejecución
de instrucciones RV32I, acceso a memorias SPI simuladas y
transmisión UART. No constituye una validación exhaustiva
del conjunto de instrucciones ni comprueba la recepción UART,
la temporización física o todos los posibles casos límite.


### Operaciones realizadas durante el test

El programa Assembly inicializa los siguientes registros
para ejecutar las pruebas:

| Registro | Valor decimal | Valor hexadecimal |
|---|---:|---|
| x1 | 10 | 0x0000000A |
| x2 | 3 | 0x00000003 |
| x4 | -16 | 0xFFFFFFF0 |
| x20 | 4194304 | 0x00400000 |
| x21 | 65536 | 0x00010000 |

El registro `x3` almacena el resultado de cada operación.
Los registros `x20` y `x21` contienen las direcciones base
del periférico UART y de la memoria SPI RAM, respectivamente.

#### Operaciones aritméticas y lógicas

| Instrucción Assembly | Operación | Decimal | Hexadecimal |
|---|---|---:|---|
| ADD x3, x1, x2 | 10 + 3 | 13 | 0x0000000D |
| SUB x3, x1, x2 | 10 - 3 | 7 | 0x00000007 |
| AND x3, x1, x2 | 10 AND 3 | 2 | 0x00000002 |
| OR x3, x1, x2 | 10 OR 3 | 11 | 0x0000000B |
| XOR x3, x1, x2 | 10 XOR 3 | 9 | 0x00000009 |

#### Operaciones de desplazamiento

| Instrucción Assembly | Operación | Decimal | Hexadecimal |
|---|---|---:|---|
| SLL x3, x2, x2 | 3 << 3 | 24 | 0x00000018 |
| SRL x3, x1, x2 | 10 >> 3 (lógico) | 1 | 0x00000001 |
| SRA x3, x4, x2 | -16 >> 3 (aritmético) | -2 | 0xFFFFFFFE |

#### Operaciones de comparación

| Instrucción Assembly | Operación | Decimal | Hexadecimal |
|---|---|---:|---|
| SLT x3, x2, x1 | 3 < 10 (con signo) | 1 | 0x00000001 |
| SLTU x3, x2, x1 | 3 < 10 (sin signo) | 1 | 0x00000001 |

#### Operaciones con inmediatos

| Instrucción Assembly | Operación | Decimal | Hexadecimal |
|---|---|---:|---|
| ADDI x3, x1, -2 | 10 - 2 | 8 | 0x00000008 |
| ANDI x3, x1, 6 | 10 AND 6 | 2 | 0x00000002 |
| ORI x3, x2, 8 | 3 OR 8 | 11 | 0x0000000B |
| XORI x3, x1, 3 | 10 XOR 3 | 9 | 0x00000009 |
| SLLI x3, x2, 4 | 3 << 4 | 48 | 0x00000030 |
| SRLI x3, x1, 1 | 10 >> 1 | 5 | 0x00000005 |
| SRAI x3, x4, 2 | -16 >> 2 | -4 | 0xFFFFFFFC |
| SLTI x3, x2, 10 | 3 < 10 (con signo) | 1 | 0x00000001 |
| SLTIU x3, x2, 10 | 3 < 10 (sin signo) | 1 | 0x00000001 |

#### Carga de inmediatos superiores

| Instrucción Assembly | Operación | Decimal | Hexadecimal |
|---|---|---:|---|
| LUI x3, 0x12345 | 0x12345 << 12 | 305418240 | 0x12345000 |
| AUIPC x3, 0 | PC + 0 | 276 | 0x00000114 |

El resultado de AUIPC depende de la posición de la instrucción
dentro del programa Assembly. Si se modifica el programa,
es necesario verificar nuevamente este valor.

#### Operaciones de lectura y escritura en SPI RAM

| Instrucción Assembly | Operación | Dirección | Dato |
|---|---|---|---:|
| SW x1, 0(x21) | Escritura de palabra | 0x00010000 | 10 |
| LW x3, 0(x21) | Lectura de palabra | 0x00010000 | 10 |
| SB x3, 4(x21) | Escritura de byte | 0x00010004 | 127 |
| LBU x3, 4(x21) | Lectura de byte sin signo | 0x00010004 | 127 |

Estas operaciones permiten verificar la comunicación entre
el procesador y la memoria SPI RAM externa simulada,
comprobando que los datos escritos coincidan con los leídos.

#### Saltos condicionales

Se inicializa un contador en cero y se incrementa cada vez
que una instrucción de salto ejecuta correctamente la
condición establecida.

| Instrucción | Condición | Resultado esperado |
|---|---|---|
| BEQ | 10 == 10 | Verdadero |
| BNE | 10 != 3 | Verdadero |
| BLT | 3 < 10 | Verdadero |
| BGE | 10 >= 3 | Verdadero |
| BLTU | 3 < 10 (sin signo) | Verdadero |
| BGEU | 10 >= 3 (sin signo) | Verdadero |

El resultado acumulado esperado después de ejecutar los
seis saltos condicionales es 6 (0x00000006).

#### Saltos incondicionales y finalización

| Prueba | Operación | Decimal | Hexadecimal |
|---|---|---:|---|
| JAL | Salto directo e incremento del contador | 7 | 0x00000007 |
| JALR | Salto indirecto e incremento del contador | 8 | 0x00000008 |
| FIN | Código de finalización | 85 | 0x00000055 |

### Resultados esperados en la comunicación UART

Cada resultado de 32 bits se divide en cuatro bytes y se
transmite en formato little-endian, comenzando por el byte
menos significativo.

| N.º | Prueba | Decimal | Hexadecimal | Bytes UART (HEX) |
|---:|---|---:|---|---|
| 1 | ADD | 13 | 0x0000000D | 0D 00 00 00 |
| 2 | SUB | 7 | 0x00000007 | 07 00 00 00 |
| 3 | AND | 2 | 0x00000002 | 02 00 00 00 |
| 4 | OR | 11 | 0x0000000B | 0B 00 00 00 |
| 5 | XOR | 9 | 0x00000009 | 09 00 00 00 |
| 6 | SLL | 24 | 0x00000018 | 18 00 00 00 |
| 7 | SRL | 1 | 0x00000001 | 01 00 00 00 |
| 8 | SRA | -2 | 0xFFFFFFFE | FE FF FF FF |
| 9 | SLT | 1 | 0x00000001 | 01 00 00 00 |
| 10 | SLTU | 1 | 0x00000001 | 01 00 00 00 |
| 11 | ADDI | 8 | 0x00000008 | 08 00 00 00 |
| 12 | ANDI | 2 | 0x00000002 | 02 00 00 00 |
| 13 | ORI | 11 | 0x0000000B | 0B 00 00 00 |
| 14 | XORI | 9 | 0x00000009 | 09 00 00 00 |
| 15 | SLLI | 48 | 0x00000030 | 30 00 00 00 |
| 16 | SRLI | 5 | 0x00000005 | 05 00 00 00 |
| 17 | SRAI | -4 | 0xFFFFFFFC | FC FF FF FF |
| 18 | SLTI | 1 | 0x00000001 | 01 00 00 00 |
| 19 | SLTIU | 1 | 0x00000001 | 01 00 00 00 |
| 20 | LUI | 305418240 | 0x12345000 | 00 50 34 12 |
| 21 | AUIPC | 276 | 0x00000114 | 14 01 00 00 |
| 22 | SW/LW | 10 | 0x0000000A | 0A 00 00 00 |
| 23 | SB/LBU | 127 | 0x0000007F | 7F 00 00 00 |
| 24 | Branches | 6 | 0x00000006 | 06 00 00 00 |
| 25 | JAL | 7 | 0x00000007 | 07 00 00 00 |
| 26 | JALR | 8 | 0x00000008 | 08 00 00 00 |
| 27 | FIN | 85 | 0x00000055 | 55 00 00 00 |

En total, Cocotb debe comprobar 27 resultados de 32 bits
y 108 bytes transmitidos mediante UART.

### Parámetros de la comunicación UART

| Parámetro | Valor |
|---|---|
| Reloj de simulación | 25 MHz |
| Período del reloj | 40 ns |
| Formato UART | 8N1 |
| Bits de inicio | 1 |
| Bits de datos | 8 |
| Bits de paridad | 0 |
| Bits de parada | 1 |
| Ciclos de reloj por bit | 208 |
| Duración de cada bit | 8320 ns |
| Baudrate efectivo simulado | 120192 baudios |
| Orden de bits | LSB primero |
| Orden de bytes | Little-endian |
| Bytes totales esperados | 108 |

### Criterio de aceptación

La prueba se considera exitosa cuando:

- Los 27 resultados coinciden con los valores esperados.
- Las 135 escrituras al registro de datos UART presentan
  la dirección y la máscara de escritura correctas.
- Los 108 bytes recibidos por TXD coinciden con la
  secuencia esperada.
- Todos los bits de parada UART son válidos.
- No se producen errores de aserción ni tiempos de
  espera agotados durante la simulación.


## Technical Documentation

The complete technical documentation covers:

- FemtoRV32 SoC architecture and memory map.
- Unified SPI Flash and RAM controller.
- UART and I2C peripheral integration.
- RTL verification using Cocotb.
- Reproducible SKY130 synthesis using Yosys and Podman.
- Post-synthesis functional verification.
- Bare-metal assembly and C application development.
- GTKWave waveform analysis.
- Startup requirements and known limitations.

[Complete Technical Documentation](README_VERIFICATION.md)


## Referencias

- [Repositorio original: Introduction to ASIC Flow](https://github.com/KanishR1/Introduction-to-ASIC-Flow)
- [Pagina Web YOSYS](https://yosyshq.net/yosys/)
- [Github Icarus verilog](https://steveicarus.github.io/iverilog/)
- [Github OPENSTA](https://github.com/The-OpenROAD-Project/OpenSTA)
- [Pagina Web GTKWAVE](https://gtkwave.sourceforge.net/)
- [Github OpenLane](https://github.com/The-OpenROAD-Project/OpenLane)
- [Pagina Ngspice](https://ngspice.sourceforge.io/)
- [Github OpenPDK](https://github.com/RTimothyEdwards/open_pdks)
