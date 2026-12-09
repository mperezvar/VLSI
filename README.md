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


## Referencias

- [Repositorio original: Introduction to ASIC Flow](https://github.com/KanishR1/Introduction-to-ASIC-Flow)
- [Pagina Web YOSYS](https://yosyshq.net/yosys/)
- [Github Icarus verilog](https://steveicarus.github.io/iverilog/)
- [Github OPENSTA](https://github.com/The-OpenROAD-Project/OpenSTA)
- [Pagina Web GTKWAVE](https://gtkwave.sourceforge.net/)
- [Github OpenLane](https://github.com/The-OpenROAD-Project/OpenLane)
- [Pagina Ngspice](https://ngspice.sourceforge.io/)
- [Github OpenPDK](https://github.com/RTimothyEdwards/open_pdks)
