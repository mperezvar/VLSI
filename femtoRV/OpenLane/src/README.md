
# Unificación de los controladores SPI Flash y SPI RAM

## 1. Introducción

La arquitectura original del SoC FemtoRV dispone de dos controladores SPI independientes:

- `MappedSPIFlash.v`: controlador de lectura de memoria SPI Flash.
- `MappedSPIRAM.v`: controlador de lectura y escritura de memoria SPI RAM.

Ambos módulos presentan similitudes en su estructura de control, registros de desplazamiento, contadores y generación de reloj. Por esta razón, se propone unificar ambos controladores en un único módulo denominado `MappedSPI.v`, reutilizando los recursos de hardware comunes.

La implementación busca reducir la duplicación de componentes, simplificar la arquitectura y disminuir potencialmente el área de silicio, conservando la estructura de control de los módulos originales.

La documentación toma como referencia los módulos originales y la revisión `MappedSPI(4).v`.

## 2. Objetivos de la unificación

- Compartir una única máquina de estados para ambas memorias.
- Compartir los registros de desplazamiento de transmisión y recepción.
- Reemplazar los contadores de transmisión y recepción por un contador común.
- Utilizar un único generador de reloj SPI.
- Mantener frecuencias SPI configurables e independientes para Flash y RAM.
- Compartir las señales MOSI, MISO y CLK.
- Mantener señales Chip Select independientes.
- Simplificar la conexión con el procesador FemtoRV32.
- Evitar modificaciones en la arquitectura interna del procesador.
- Reducir la duplicación de recursos de hardware.
- Facilitar la síntesis lógica y la posterior implementación física.

## 3. Arquitectura original

Inicialmente, el procesador se comunica con dos controladores independientes mediante su bus de memoria.

```mermaid
flowchart TD
    CPU["FemtoRV32"]
    DEC["Decodificador de direcciones"]
    FLASH_CTRL["MappedSPIFlash"]
    RAM_CTRL["MappedSPIRAM"]
    FLASH["SPI Flash"]
    RAM["SPI RAM"]
    MUX["Multiplexor de lectura"]

    CPU --> DEC
    DEC --> FLASH_CTRL
    DEC --> RAM_CTRL

    FLASH_CTRL <-->|"MOSI, MISO, CLK, CS_N"| FLASH
    RAM_CTRL <-->|"MOSI, MISO, CLK, CS_N"| RAM

    FLASH_CTRL --> MUX
    RAM_CTRL --> MUX
    MUX --> CPU
```

Cada controlador contiene sus propios elementos de hardware:

- Máquina de estados.
- Registro de transmisión.
- Registro de recepción.
- Contador de transmisión.
- Contador de recepción.
- Divisor de frecuencia.
- Señales de control y selección.

Debido a que el procesador no necesita acceder simultáneamente a ambas memorias mediante el mismo bus, estos recursos pueden compartirse.

## 4. Arquitectura propuesta

La nueva arquitectura integra ambos controladores en el módulo `MappedSPI`.

```mermaid
flowchart TD
    CPU["FemtoRV32"]
    DEC["Decodificador de direcciones"]
    SPI["MappedSPI"]
    FLASH["SPI Flash"]
    RAM["SPI RAM"]

    CPU -->|"mem_address, mem_wdata, rd, wr"| DEC
    DEC -->|"chip_select_flash"| SPI
    DEC -->|"chip_select_ram"| SPI

    SPI -->|"rdata, rbusy, wbusy"| CPU

    SPI <-->|"MOSI, MISO, CLK"| FLASH
    SPI <-->|"MOSI, MISO, CLK"| RAM

    SPI -->|"CS_N_FLASH"| FLASH
    SPI -->|"CS_N_RAM"| RAM
```

Las memorias comparten las siguientes señales:

| Señal | Descripción |
| --- | --- |
| `MOSI` | Datos transmitidos desde el controlador |
| `MISO` | Datos recibidos desde la memoria seleccionada |
| `CLK` | Reloj SPI compartido |

Cada memoria conserva su propia señal de selección:

| Señal | Descripción |
| --- | --- |
| `CS_N_FLASH` | Selección de memoria Flash, activa en bajo |
| `CS_N_RAM` | Selección de memoria RAM, activa en bajo |

Las dos memorias deben liberar su salida MISO cuando no se encuentran seleccionadas, evitando conflictos eléctricos sobre el bus compartido.

## 5. Comparación de recursos de hardware

| Recurso | Arquitectura original | Arquitectura unificada |
| --- | ---: | ---: |
| Controladores SPI | 2 | 1 |
| Máquinas de estados | 2 | 1 |
| Registros de estado | 2 | 1 |
| Registros de desplazamiento TX | 2 | 1 |
| Registros de desplazamiento RX | 2 | 1 |
| Contadores de bits | 4 | 1 |
| Contadores del divisor de reloj | 2 | 1 |
| Generadores de reloj SPI | 2 | 1 |
| Señales MOSI | 2 | 1 |
| Señales MISO | 2 | 1 |
| Señales CLK | 2 | 1 |
| Señales Chip Select | 2 | 2 |
| Buffer independiente de escritura | 0 | 1 |

La reducción de recursos se obtiene principalmente mediante la reutilización de componentes que anteriormente estaban presentes en ambos controladores.

La incorporación de un buffer de escritura de 32 bits responde al cambio del protocolo de escritura de RAM, que ahora contempla una fase de datos independiente.

La reducción efectiva del área debe determinarse mediante síntesis lógica, utilizando la misma tecnología, restricciones y condiciones de comparación.

## 6. Interfaz del módulo MappedSPI

El nuevo controlador presenta la siguiente interfaz:

```verilog
module MappedSPI #(
    parameter integer FLASH_HALF_PERIOD = 1,
    parameter integer RAM_HALF_PERIOD = 5,
    parameter RAM_LITTLE_ENDIAN = 1'b0
)(
    input wire clk,
    input wire reset,

    input wire chip_select_flash,
    input wire chip_select_ram,

    input wire rd,
    input wire wr,

    input wire [23:0] mem_addr,
    input wire [31:0] wdata,

    output wire [31:0] rdata,

    output reg rbusy,
    output reg wbusy,

    output reg CLK,
    output reg CS_N_FLASH,
    output reg CS_N_RAM,

    output wire MOSI,
    input wire MISO
);
```

### Señales de entrada

| Señal | Ancho | Descripción |
| --- | ---: | --- |
| `clk` | 1 | Reloj del sistema |
| `reset` | 1 | Reset síncrono activo en bajo |
| `chip_select_flash` | 1 | Selección lógica de Flash |
| `chip_select_ram` | 1 | Selección lógica de RAM |
| `rd` | 1 | Solicitud de lectura |
| `wr` | 1 | Solicitud de escritura |
| `mem_addr` | 24 | Dirección de memoria en bytes |
| `wdata` | 32 | Datos de escritura |
| `MISO` | 1 | Entrada de datos SPI |

### Señales de salida

| Señal | Ancho | Descripción |
| --- | ---: | --- |
| `rdata` | 32 | Datos recibidos |
| `rbusy` | 1 | Lectura en progreso |
| `wbusy` | 1 | Escritura en progreso |
| `CLK` | 1 | Reloj SPI |
| `CS_N_FLASH` | 1 | Chip Select de Flash |
| `CS_N_RAM` | 1 | Chip Select de RAM |
| `MOSI` | 1 | Salida de datos SPI |

## 7. Modificación de la máquina de estados

### 7.1. Controlador Flash original

El controlador `MappedSPIFlash` utiliza los siguientes estados:

```verilog
parameter START     = 3'b000;
parameter WAIT_STRB = 3'b001;
parameter SEND      = 3'b010;
parameter RECEIVE   = 3'b011;

reg [2:0] state;
```

Su funcionamiento se limita a operaciones de lectura.

### 7.2. Controlador RAM original

El controlador `MappedSPIRAM` utiliza una máquina de estados similar:

```verilog
parameter START     = 2'b00;
parameter WAIT_INST = 2'b01;
parameter SEND      = 2'b10;
parameter RECEIVE   = 2'b11;

reg [1:0] state;
```

A diferencia del controlador Flash, permite operaciones de lectura y escritura.

### 7.3. Máquina de estados unificada

Debido a la similitud entre ambas estructuras, se conserva la máquina de estados de cuatro estados del controlador RAM.

```verilog
localparam START     = 2'b00;
localparam WAIT_INST = 2'b01;
localparam SEND      = 2'b10;
localparam RECEIVE   = 2'b11;

reg [1:0] state;
```

No se incorporan estados adicionales ni un registro independiente `next_state`.

```mermaid
stateDiagram-v2
    [*] --> START

    START --> WAIT_INST: Inicialización o fin de transacción

    WAIT_INST --> WAIT_INST: Sin solicitud válida

    WAIT_INST --> SEND: Lectura Flash
    WAIT_INST --> SEND: Lectura RAM
    WAIT_INST --> SEND: Escritura RAM

    SEND --> SEND: Transmitir encabezado
    SEND --> RECEIVE: 32 bits enviados

    RECEIVE --> RECEIVE: Transferencia de datos
    RECEIVE --> START: 32 bits transferidos
```

### Descripción de los estados

| Estado | Función |
| --- | --- |
| `START` | Inicialización, liberación de Chip Select y finalización |
| `WAIT_INST` | Espera de una solicitud válida del procesador |
| `SEND` | Transmisión del comando y la dirección |
| `RECEIVE` | Transferencia de datos de lectura o escritura |

Aunque el último estado conserva el nombre `RECEIVE`, también se utiliza para transmitir los datos de escritura hacia la RAM.

Esto permite mantener la estructura original sin introducir un estado adicional denominado `WRITE` o `TRANSMIT`.

## 8. Arquitectura interna del controlador

```mermaid
flowchart TD
    CONTROL["Control Machine"]
    ADDR["Address Multiplexer"]
    OUTMUX["Output Multiplexer"]
    WDATA["Write Data Register - 32 bits"]
    SHIFTOUT["Output Shift Register - 32 bits"]
    SHIFTIN["Input Shift Register - 32 bits"]
    COUNTER["Shared Bit Counter - 5 bits"]
    DIVIDER["Shared Clock Divider"]
    ENDIAN["Byte Order Multiplexer"]

    MEMADDR["mem_addr"] --> ADDR
    DATA["wdata"] --> WDATA

    ADDR --> OUTMUX
    WDATA --> OUTMUX

    CONTROL --> ADDR
    CONTROL --> OUTMUX
    CONTROL --> COUNTER
    CONTROL --> DIVIDER
    CONTROL --> SHIFTOUT
    CONTROL --> SHIFTIN

    COUNTER -->|"bit_cnt == 31"| CONTROL

    OUTMUX --> SHIFTOUT
    SHIFTOUT --> MOSI

    MISO --> SHIFTIN
    SHIFTIN --> ENDIAN
    ENDIAN --> RDATA["rdata"]

    DIVIDER --> CLK
    DIVIDER -->|"tick"| CONTROL

    CONTROL --> CSFLASH["CS_N_FLASH"]
    CONTROL --> CSRAM["CS_N_RAM"]
    CONTROL --> BUSY["rbusy / wbusy"]
```

La máquina de estados coordina todos los elementos del camino de datos. Los multiplexores se implementan mediante asignaciones condicionales y no requieren registros adicionales para almacenar sus señales de selección.

## 9. Multiplexor de direcciones

### 9.1. Direccionamiento Flash original

El controlador Flash recibe una dirección de palabra de 20 bits y la convierte a una dirección de byte mediante la concatenación de dos ceros.

```verilog
cmd_addr <= {
    8'h03,
    2'b00,
    word_address[19:0],
    2'b00
};
```

El encabezado resultante contiene:

| Campo | Tamaño |
| --- | ---: |
| Comando | 8 bits |
| Dirección | 24 bits |
| Total | 32 bits |

### 9.2. Direccionamiento RAM original

El controlador RAM original construye el comando de lectura de la siguiente manera:

```verilog
cmd_addr <= {
    8'h03,
    word_address[15:0],
    8'h00
};
```

Sin embargo, solamente transmite los primeros 24 bits del registro.

Para escritura utiliza:

```verilog
cmd_addr <= {
    8'h02,
    word_address[15:0],
    wdata[7:0]
};
```

En este caso transmite los 32 bits del registro, incluyendo únicamente ocho bits de datos.

### 9.3. Direccionamiento unificado

Para compartir el registro de transmisión, ambos dispositivos utilizan un encabezado de 32 bits compuesto por un comando de ocho bits y una dirección de 24 bits.

El nuevo controlador recibe directamente una dirección de byte del procesador.

```verilog
wire [23:0] addr_reg;

assign addr_reg = {
    chip_select_flash ? mem_addr[23:16] : 8'h00,
    mem_addr[15:2],
    2'b00
};
```

Para Flash se conservan los bits superiores de la dirección.

Para RAM, los ocho bits superiores se sustituyen por cero, eliminando el desplazamiento correspondiente a la región de memoria RAM dentro del mapa de direcciones del procesador.

```mermaid
flowchart LR
    FLASH["mem_addr[23:16]"]
    RAM["8'h00"]
    MUX["MUX 2:1"]
    LOWER["mem_addr[15:2]"]
    ZERO["2'b00"]
    CONCAT["Concatenación"]
    ADDR["addr_reg[23:0]"]

    FLASH -->|"1"| MUX
    RAM -->|"0"| MUX

    CS["chip_select_flash"] --> MUX

    MUX --> CONCAT
    LOWER --> CONCAT
    ZERO --> CONCAT
    CONCAT --> ADDR
```

La concatenación de `2'b00` alinea la dirección a una palabra de cuatro bytes.

### Ejemplos de conversión

| Dispositivo | Dirección CPU | Dirección SPI |
| --- | --- | --- |
| Flash | `0x00000000` | `0x000000` |
| Flash | `0x00000004` | `0x000004` |
| Flash | `0x00000010` | `0x000010` |
| RAM | `0x00010000` | `0x000000` |
| RAM | `0x00010004` | `0x000004` |
| RAM | `0x00010010` | `0x000010` |

El controlador trabaja con direcciones de palabra alineadas. Los bits `mem_addr[1:0]` no se transmiten.

## 10. Multiplexor de transmisión

En los controladores originales, el registro `cmd_addr` contiene el comando, la dirección y, dependiendo de la operación, los datos.

La arquitectura unificada sustituye estos registros independientes por un único registro de desplazamiento:

```verilog
reg [31:0] shift_out;
```

Este registro puede cargarse con tres tipos de información:

| Entrada | Contenido |
| --- | --- |
| Encabezado de lectura | `{8'h03, addr_reg}` |
| Encabezado de escritura | `{8'h02, addr_reg}` |
| Fase de datos | `wbusy ? wdata_reg : 32'd0` |

```mermaid
flowchart LR
    READ["8'h03 + addr_reg"]
    WRITE["8'h02 + addr_reg"]
    DATA["wdata_reg o ceros"]

    MUX["Output Multiplexer"]
    SHIFT["shift_out"]
    CONTROL["Control Machine"]

    READ --> MUX
    WRITE --> MUX
    DATA --> MUX

    CONTROL --> MUX

    MUX --> SHIFT
    SHIFT -->|"shift_out[31]"| MOSI
```

Para operaciones de lectura:

```verilog
shift_out <= {8'h03, addr_reg};
```

Para operaciones de escritura:

```verilog
shift_out <= {8'h02, addr_reg};
```

Una vez enviado el encabezado:

```verilog
shift_out <= wbusy ? wdata_reg : 32'd0;
```

La señal MOSI se obtiene directamente del bit más significativo del registro:

```verilog
assign MOSI = shift_out[31];
```

La lógica de selección se infiere durante la síntesis a partir de las asignaciones realizadas por la máquina de estados, evitando señales intermedias innecesarias.

## 11. Registro de escritura

Se incorpora un registro adicional para almacenar los datos que se enviarán a la RAM.

```verilog
reg [31:0] wdata_reg;
```

Este registro captura la palabra entregada por el procesador cuando se acepta una solicitud de escritura.

```verilog
wdata_reg <= RAM_LITTLE_ENDIAN ?
    {wdata[7:0], wdata[15:8],
     wdata[23:16], wdata[31:24]} :
    wdata;
```

Durante el estado `SEND`, `shift_out` contiene el encabezado SPI. Una vez finalizado este estado, `shift_out` se carga con `wdata_reg`.

El buffer permite conservar los datos mientras se transmite el encabezado y evita depender de que `wdata` permanezca estable durante toda la transacción.

```mermaid
sequenceDiagram
    participant CPU
    participant BUF as wdata_reg
    participant SHIFT as shift_out
    participant RAM

    CPU->>BUF: Capturar palabra de 32 bits
    CPU->>SHIFT: Cargar comando y dirección
    SHIFT->>RAM: Transmitir encabezado
    BUF->>SHIFT: Cargar datos almacenados
    SHIFT->>RAM: Transmitir 32 bits de datos
```

## 12. Unificación de los contadores

### 12.1. Contadores originales

Cada controlador dispone de dos contadores de seis bits:

```verilog
reg [5:0] snd_bitcount;
reg [5:0] rcv_bitcount;
```

Considerando ambos módulos, se utilizan cuatro contadores, equivalentes a 24 bits de almacenamiento.

### 12.2. Contador compartido

El controlador unificado utiliza un único contador de cinco bits.

```verilog
reg [4:0] bit_cnt;
```

El contador recorre los valores de 0 a 31 y se reutiliza durante las fases de encabezado y datos.

```verilog
if (bit_cnt == 5'd31) begin
    bit_cnt <= 0;
    state <= RECEIVE;
end else begin
    bit_cnt <= bit_cnt + 1'b1;
end
```

```mermaid
flowchart LR
    FSM["Control Machine"]
    COUNT["bit_cnt - 5 bits"]
    COMP["Comparador == 31"]

    FSM -->|"Incrementar / Reiniciar"| COUNT
    COUNT --> COMP
    COMP -->|"Transferencia completa"| FSM
```

### Comparación

| Característica | Original | Unificado |
| --- | ---: | ---: |
| Contadores de transmisión | 2 | 1 compartido |
| Contadores de recepción | 2 | 1 compartido |
| Total de contadores físicos | 4 | 1 |
| Bits de almacenamiento | 24 | 5 |

La diferencia corresponde a 19 bits de almacenamiento dedicados exclusivamente a los contadores de transferencia.

Esto representa una reducción estructural del 79,17 % en dichos bits, sin considerar la lógica combinacional asociada.

## 13. Unificación del divisor de frecuencia

Los controladores originales utilizan divisores de frecuencia independientes.

```verilog
parameter divisor = 2;

reg clk_div;
reg [5:0] div_counter;
```

En el controlador unificado se utiliza un único contador para generar el reloj SPI.

Se mantienen dos parámetros independientes para configurar la velocidad de cada memoria:

```verilog
parameter integer FLASH_HALF_PERIOD = 1;
parameter integer RAM_HALF_PERIOD = 5;
```

El ancho del contador se calcula automáticamente:

```verilog
localparam integer MAX_HALF =
    (FLASH_HALF_PERIOD > RAM_HALF_PERIOD) ?
    FLASH_HALF_PERIOD : RAM_HALF_PERIOD;

localparam integer DIV_WIDTH =
    (MAX_HALF > 1) ? $clog2(MAX_HALF) : 1;

reg [DIV_WIDTH-1:0] div_counter;
```

También se calculan los valores terminales de cada divisor:

```verilog
localparam [DIV_WIDTH-1:0] FLASH_LAST =
    FLASH_HALF_PERIOD - 1;

localparam [DIV_WIDTH-1:0] RAM_LAST =
    RAM_HALF_PERIOD - 1;
```

La señal `tick` indica que el contador ha alcanzado el final del semiperiodo correspondiente.

```verilog
wire tick;

assign tick =
    (div_counter ==
    (CS_N_RAM ? FLASH_LAST : RAM_LAST));
```

```mermaid
flowchart TD
    F["FLASH_LAST"]
    R["RAM_LAST"]

    MUX["Divider Multiplexer"]
    COUNT["div_counter"]
    COMP["Comparator"]
    TICK["tick"]
    CLOCK["SPI Clock Register"]
    CTRL["Control Machine"]

    F --> MUX
    R --> MUX

    CS["CS_N_RAM"] --> MUX

    MUX --> COMP
    COUNT --> COMP

    COMP --> TICK

    TICK --> CLOCK
    TICK --> CTRL

    CLOCK --> CLK
    CTRL --> COUNT
```

La selección del divisor utiliza la señal registrada `CS_N_RAM`, en lugar de depender continuamente de la dirección solicitada por el procesador.

Esto mantiene estable la frecuencia SPI durante toda la transacción.

### Frecuencia SPI

Durante una transferencia continua, la frecuencia SPI se determina mediante:

$$
f_{SPI}=\frac{f_{clk}}{2N}
$$

Donde:

- $f_{clk}$ es la frecuencia del reloj del sistema.
- $N$ es el número de ciclos correspondientes al semiperiodo SPI.

Para una frecuencia del sistema de 25 MHz:

| Memoria | Semiperiodo | Frecuencia SPI |
| --- | ---: | ---: |
| Flash | 1 ciclo | 12,5 MHz |
| RAM | 5 ciclos | 2,5 MHz |

Para una frecuencia del sistema de 27 MHz:

| Memoria | Semiperiodo | Frecuencia SPI |
| --- | ---: | ---: |
| Flash | 1 ciclo | 13,5 MHz |
| RAM | 5 ciclos | 2,7 MHz |

Las frecuencias deben seleccionarse teniendo en cuenta las especificaciones temporales de las memorias utilizadas.

### Generación del reloj

```verilog
always @(negedge clk) begin

    if (!reset) begin
        div_counter <= 0;
        CLK <= 1'b0;

    end else if (state == SEND ||
                 state == RECEIVE) begin

        if (tick) begin
            div_counter <= 0;
            CLK <= ~CLK;
        end else begin
            div_counter <= div_counter + 1'b1;
        end

    end else begin

        CLK <= 1'b0;

        if (state == START &&
            (!CS_N_FLASH || !CS_N_RAM) &&
            !tick)

            div_counter <= div_counter + 1'b1;

        else
            div_counter <= 0;
    end
end
```

El reloj SPI solamente conmuta durante los estados de transferencia.

Cuando no existe una transacción activa, `CLK` permanece en nivel bajo. El estado `START` proporciona además un intervalo final de mantenimiento de Chip Select.

Todos los registros internos continúan utilizando el reloj principal del sistema, evitando utilizar el reloj SPI generado como un nuevo dominio de reloj interno.

## 14. Corrección de la temporización SPI

En el controlador RAM original se utiliza la siguiente condición para realizar desplazamientos:

```verilog
if (CLK) begin
    // Desplazamiento de datos
end
```

Esta condición comprueba el nivel lógico del reloj SPI, pero no identifica una transición específica.

Cuando se utiliza un divisor de frecuencia mayor, `CLK` puede permanecer en nivel alto durante varios ciclos del reloj del sistema. Como consecuencia, los registros podrían desplazarse más de una vez durante el mismo periodo SPI.

En la implementación unificada se utiliza:

```verilog
if (tick && CLK) begin
    // Desplazamiento durante flanco descendente SPI
end
```

Para recibir datos:

```verilog
if (tick && !CLK && rbusy) begin
    shift_in <= {shift_in[30:0], MISO};
end
```

De esta manera:

- MOSI se actualiza en los flancos descendentes del reloj SPI.
- MISO se captura en los flancos ascendentes del reloj SPI.
- El reloj permanece en bajo cuando no existe una transacción.
- El contador solamente avanza una vez por bit transferido.

Esto corresponde al funcionamiento SPI modo 0, con `CPOL = 0` y `CPHA = 0`.

La señal `tick` actúa como una habilitación síncrona, evitando que los registros se actualicen repetidamente durante un mismo nivel del reloj SPI.

## 15. Selección de memoria y operación

El nuevo controlador utiliza dos señales provenientes del decodificador de direcciones:

```verilog
input wire chip_select_flash;
input wire chip_select_ram;
```

Las señales `rd` y `wr` determinan el tipo de operación solicitada.

| Flash | RAM | rd | wr | Operación |
| ---: | ---: | ---: | ---: | --- |
| 1 | 0 | 1 | 0 | Lectura Flash |
| 0 | 1 | 1 | 0 | Lectura RAM |
| 0 | 1 | 0 | 1 | Escritura RAM |
| 0 | 1 | 1 | 1 | Escritura RAM, por prioridad |
| 1 | 0 | 0 | 1 | No admitida |
| 1 | 1 | X | X | Selección inválida |
| 0 | 0 | X | X | Sin operación |

Flash se conserva como una memoria de solo lectura desde el procesador.

Para RAM, se establece prioridad de escritura cuando ambas solicitudes están activas. Esto difiere del controlador RAM original, que otorgaba prioridad a la lectura.

Las señales `rbusy` y `wbusy` se reutilizan para identificar internamente el tipo de transferencia, evitando incorporar un registro adicional dedicado exclusivamente a distinguir lectura y escritura.

## 16. Funcionamiento del estado START

```verilog
START: begin

    if ((CS_N_FLASH && CS_N_RAM) || tick) begin

        CS_N_FLASH <= 1'b1;
        CS_N_RAM <= 1'b1;

        rbusy <= 1'b0;
        wbusy <= 1'b0;

        bit_cnt <= 0;

        state <= WAIT_INST;

    end
end
```

Este estado realiza las siguientes operaciones:

1. Deshabilita ambas memorias.
2. Libera las señales de ocupación.
3. Reinicia el contador compartido.
4. Transfiere el control al estado `WAIT_INST`.

Al finalizar una transacción, mantiene Chip Select activo durante un intervalo adicional antes de liberarlo.

## 17. Funcionamiento del estado WAIT_INST

```verilog
WAIT_INST: begin

    if (chip_select_flash &&
        !chip_select_ram &&
        rd && !wr) begin

        CS_N_FLASH <= 1'b0;
        rbusy <= 1'b1;

        read_is_ram <= 1'b0;

        shift_out <= {8'h03, addr_reg};

        state <= SEND;

    end else if (chip_select_ram &&
                 !chip_select_flash &&
                 (rd || wr)) begin

        CS_N_RAM <= 1'b0;

        rbusy <= !wr;
        wbusy <= wr;

        if (wr) begin

            shift_out <= {8'h02, addr_reg};

            wdata_reg <= RAM_LITTLE_ENDIAN ?
                {wdata[7:0], wdata[15:8],
                 wdata[23:16], wdata[31:24]} :
                wdata;

        end else begin

            shift_out <= {8'h03, addr_reg};

            read_is_ram <= 1'b1;

        end

        state <= SEND;

    end
end
```

En este estado se determina:

- La memoria seleccionada.
- El comando SPI que se utilizará.
- El tipo de operación.
- La activación de Chip Select.
- Las señales de ocupación.
- La captura de los datos de escritura.

Una vez configurada la operación, la máquina de estados pasa a `SEND`.

## 18. Funcionamiento del estado SEND

El estado `SEND` transmite el encabezado de 32 bits, independientemente de la memoria seleccionada.

```verilog
SEND: begin

    if (tick && CLK) begin

        if (bit_cnt == 5'd31) begin

            bit_cnt <= 0;

            shift_out <= wbusy ?
                         wdata_reg : 32'd0;

            state <= RECEIVE;

        end else begin

            bit_cnt <= bit_cnt + 1'b1;

            shift_out <= {
                shift_out[30:0],
                1'b0
            };

        end
    end
end
```

El encabezado está compuesto por:

| Bits | Contenido |
| --- | --- |
| 31:24 | Comando SPI |
| 23:0 | Dirección de memoria |

Los comandos implementados son:

| Comando | Operación |
| --- | --- |
| `8'h03` | Lectura |
| `8'h02` | Escritura |

Al finalizar el encabezado, el contador se reinicia y el registro de transmisión se prepara para la fase de datos.

## 19. Funcionamiento del estado RECEIVE

El estado `RECEIVE` se reutiliza para ambas operaciones.

```verilog
RECEIVE: begin

    if (tick && !CLK && rbusy)

        shift_in <= {
            shift_in[30:0],
            MISO
        };

    if (tick && CLK) begin

        if (bit_cnt == 5'd31) begin

            bit_cnt <= 0;

            state <= START;

        end else begin

            bit_cnt <= bit_cnt + 1'b1;

            if (wbusy)

                shift_out <= {
                    shift_out[30:0],
                    1'b0
                };

        end
    end
end
```

Durante una lectura:

- Se captura un bit de MISO en cada flanco ascendente SPI.
- Los datos recibidos se almacenan en `shift_in`.
- MOSI transmite ceros durante la fase de datos.

Durante una escritura:

- Los datos previamente almacenados se desplazan por MOSI.
- No se utiliza la información recibida por MISO.
- El mismo contador determina el final de la transferencia.

Al completar los 32 bits, la máquina de estados regresa a `START`.

## 20. Registro de recepción y orden de bytes

Los controladores originales utilizan registros de recepción independientes:

```verilog
reg [31:0] rcv_data;
```

El nuevo controlador utiliza un único registro compartido:

```verilog
reg [31:0] shift_in;
```

Los datos recibidos se almacenan mediante:

```verilog
shift_in <= {shift_in[30:0], MISO};
```

En el controlador Flash original, los bytes se reorganizan antes de entregarse al procesador.

Esta funcionalidad se conserva para Flash y se hace configurable para RAM.

```verilog
reg read_is_ram;

assign rdata =
    (!read_is_ram || RAM_LITTLE_ENDIAN) ?
    {
        shift_in[7:0],
        shift_in[15:8],
        shift_in[23:16],
        shift_in[31:24]
    } :
    shift_in;
```

```mermaid
flowchart LR
    SHIFT["shift_in"]
    SWAP["Byte Reordering"]
    DIRECT["Direct Data"]
    MUX["Read Data Multiplexer"]
    RDATA["rdata"]

    SHIFT --> SWAP
    SHIFT --> DIRECT

    SWAP --> MUX
    DIRECT --> MUX

    SELECT["read_is_ram / RAM_LITTLE_ENDIAN"] --> MUX

    MUX --> RDATA
```

La señal `read_is_ram` conserva la identificación de la memoria correspondiente al último dato leído, incluso después de liberar Chip Select.

### Ejemplo de reorganización

Si el registro de recepción contiene:

```text
shift_in = 0x78563412
```

Después de invertir el orden de los bytes:

```text
rdata = 0x12345678
```

El parámetro `RAM_LITTLE_ENDIAN` permite adaptar la reorganización de bytes al modelo de memoria RAM utilizado.

| Configuración | Recepción RAM | Transmisión RAM |
| --- | --- | --- |
| `RAM_LITTLE_ENDIAN = 0` | Orden directo | Orden directo |
| `RAM_LITTLE_ENDIAN = 1` | Inversión de bytes | Inversión de bytes |

La reorganización de bytes de Flash permanece habilitada independientemente de este parámetro.

## 21. Formato de las transacciones SPI

### Lectura Flash

```text
CS_N_FLASH = 0
CS_N_RAM   = 1

+----------+----------------------+----------------------+
| Comando  | Dirección            | Datos recibidos      |
| 0x03     | 24 bits              | 32 bits              |
+----------+----------------------+----------------------+
     8                24                     32

Total: 64 bits de reloj SPI
```

### Lectura RAM

```text
CS_N_FLASH = 1
CS_N_RAM   = 0

+----------+----------------------+----------------------+
| Comando  | Dirección            | Datos recibidos      |
| 0x03     | 24 bits              | 32 bits              |
+----------+----------------------+----------------------+
     8                24                     32

Total: 64 bits de reloj SPI
```

### Escritura RAM

```text
CS_N_FLASH = 1
CS_N_RAM   = 0

+----------+----------------------+----------------------+
| Comando  | Dirección            | Datos transmitidos   |
| 0x02     | 24 bits              | 32 bits              |
+----------+----------------------+----------------------+
     8                24                     32

Total: 64 bits de reloj SPI
```

### Comparación con los controladores originales

| Operación | Original | Unificado |
| --- | --- | --- |
| Lectura Flash | Encabezado de 32 bits + datos de 32 bits | Encabezado de 32 bits + datos de 32 bits |
| Lectura RAM | Encabezado de 24 bits + datos de 32 bits | Encabezado de 32 bits + datos de 32 bits |
| Escritura RAM | Comando de 8 bits + dirección de 16 bits + datos de 8 bits | Encabezado de 32 bits + datos de 32 bits |

La unificación conserva la estructura de control original, pero modifica el formato de las transacciones RAM.

Por tanto, la implementación no constituye únicamente una combinación de módulos equivalentes: también normaliza el protocolo de comunicación de ambas memorias.

Los modelos SPI RAM utilizados en simulación y los dispositivos físicos deben ser compatibles con el nuevo formato.

## 22. Integración con el procesador FemtoRV32

La conexión con el procesador se realiza mediante su bus de memoria original.

```verilog
wire [31:0] mem_address;
wire [31:0] mem_rdata;
wire [31:0] mem_wdata;

wire [3:0] mem_wmask;
wire mem_rstrb;

wire wr = |mem_wmask;
wire rd = mem_rstrb;
```

No se modifica la arquitectura interna del procesador ni su conjunto de instrucciones RV32I.

### Decodificador de direcciones

Se utilizan los 16 bits superiores de la dirección para seleccionar el dispositivo correspondiente.

```verilog
localparam [15:0] FLASH_REGION = 16'h0000;
localparam [15:0] RAM_REGION   = 16'h0001;
localparam [15:0] UART_REGION  = 16'h0040;
localparam [15:0] I2C_REGION   = 16'h0041;
```

```verilog
assign cs_flash =
    (mem_address[31:16] == FLASH_REGION);

assign cs_ram =
    (mem_address[31:16] == RAM_REGION);

assign cs_uart =
    (mem_address[31:16] == UART_REGION);

assign cs_i2c =
    (mem_address[31:16] == I2C_REGION);
```

### Mapa de memoria

| Dispositivo | Dirección base | Región |
| --- | --- | --- |
| Flash | `0x00000000` | `0x0000` |
| RAM | `0x00010000` | `0x0001` |
| UART | `0x00400000` | `0x0040` |
| I²C | `0x00410000` | `0x0041` |

Las regiones corresponden a ventanas de decodificación del procesador y no necesariamente a la capacidad física de las memorias.

### Instancia del controlador unificado

```verilog
MappedSPI #(

    .FLASH_HALF_PERIOD(1),
    .RAM_HALF_PERIOD(5),
    .RAM_LITTLE_ENDIAN(0)

) mapped_spi (

    .clk(clk),
    .reset(resetn),

    .chip_select_flash(cs_flash),
    .chip_select_ram(cs_ram),

    .rd(rd),
    .wr(wr),

    .mem_addr(mem_address[23:0]),
    .wdata(mem_wdata),

    .rdata(spi_rdata),
    .rbusy(spi_rbusy),
    .wbusy(spi_wbusy),

    .CLK(spi_clk),
    .CS_N_FLASH(spi_cs_n),
    .CS_N_RAM(spi_cs_n_ram),

    .MOSI(spi_mosi),
    .MISO(spi_miso)

);
```

### Multiplexor de lectura del SoC

Los controladores originales entregaban datos de lectura por caminos independientes.

Con la arquitectura unificada, ambas memorias utilizan una única salida `spi_rdata`.

```verilog
assign mem_rdata =
    (cs_flash | cs_ram) ? spi_rdata :
    cs_uart            ? uart_dout :
    cs_i2c             ? i2c_dout :
                         32'b0;
```

Las señales de ocupación se conectan directamente al procesador:

```verilog
.mem_rbusy(spi_rbusy),
.mem_wbusy(spi_wbusy)
```

Esto permite que el procesador espere a que el controlador SPI complete una operación de lectura o escritura antes de continuar su ejecución.

## 23. Cambios en los pines externos

La unificación permite compartir tres señales SPI entre ambas memorias.

La asignación dentro del módulo `tt_um_femto` es:

| Pin | Señal |
| --- | --- |
| `ui_in[0]` | SPI MISO |
| `uo_out[0]` | SPI MOSI |
| `uo_out[2]` | SPI Chip Select Flash |
| `uo_out[3]` | SPI Chip Select RAM |
| `uo_out[5]` | SPI CLK |

```mermaid
flowchart LR
    MOSI["uo_out[0] - MOSI"]
    MISO["ui_in[0] - MISO"]
    CLK["uo_out[5] - CLK"]
    CSF["uo_out[2] - CS Flash"]
    CSR["uo_out[3] - CS RAM"]

    FLASH["SPI Flash"]
    RAM["SPI RAM"]

    MOSI --> FLASH
    MOSI --> RAM

    FLASH --> MISO
    RAM --> MISO

    CLK --> FLASH
    CLK --> RAM

    CSF --> FLASH
    CSR --> RAM
```

La arquitectura utiliza cinco señales SPI externas frente a las ocho que serían necesarias si ambos buses fueran completamente independientes.

Esto permite reducir el número de pines utilizados por el subsistema SPI y reservar recursos de entrada y salida para otros periféricos, como I²C.

## 24. Registros internos del controlador unificado

La implementación de referencia utiliza los siguientes registros:

```verilog
reg [1:0] state;

reg [4:0] bit_cnt;

reg [DIV_WIDTH-1:0] div_counter;

reg [31:0] shift_out;
reg [31:0] shift_in;

reg [31:0] wdata_reg;

reg read_is_ram;
```

Además, utiliza dos señales combinacionales internas:

```verilog
wire [23:0] addr_reg;
wire tick;
```

| Registro | Función |
| --- | --- |
| `state` | Estado actual de la FSM |
| `bit_cnt` | Contador compartido de transferencia |
| `div_counter` | Divisor de frecuencia SPI |
| `shift_out` | Registro de desplazamiento TX |
| `shift_in` | Registro de desplazamiento RX |
| `wdata_reg` | Almacenamiento temporal de escritura |
| `read_is_ram` | Selección del orden de bytes de recepción |

Los registros de salida correspondientes a Chip Select, reloj y señales de ocupación complementan estos elementos.

No se requieren registros independientes para almacenar `next_state`, selección del divisor, selección del multiplexor de salida o tipo de operación.

## 25. Cambios principales en los archivos Verilog

| Archivo | Modificación |
| --- | --- |
| `MappedSPIFlash.v` | Su funcionalidad se incorpora a `MappedSPI.v` |
| `MappedSPIRAM.v` | Su funcionalidad se incorpora a `MappedSPI.v` |
| `MappedSPI.v` | Nuevo controlador compartido |
| `femto.v` | Instancia del controlador unificado y decodificador |
| `tb_cocotb.v` | Conexión compartida de los modelos SPI Flash y RAM |
| `Makefile` | Sustitución de los controladores independientes por `MappedSPI.v` |

Los módulos originales pueden conservarse en el repositorio como referencia para futuras comparaciones, pero no necesitan incluirse en la lista de fuentes de síntesis de la arquitectura unificada.

### Actualización de fuentes RTL

```makefile
VERILOG_SOURCES = $(abspath tb_cocotb.v) \
    $(abspath $(ROOT)/OpenLane/src/femto.v) \
    $(abspath $(ROOT)/OpenLane/src/femtorv32_quark_un_irq.v) \
    $(abspath $(ROOT)/OpenLane/src/perip_uart.v) \
    $(abspath $(ROOT)/OpenLane/src/perip_i2c.v) \
    $(abspath $(ROOT)/OpenLane/src/uart.v) \
    $(abspath $(ROOT)/OpenLane/src/MappedSPI.v) \
    $(abspath $(ROOT)/cores/sim_spi_flash/spiflash.v) \
    $(abspath $(ROOT)/cores/sim_spi_ram/spiram.v)
```

## 26. Verificación funcional mediante Cocotb

La arquitectura unificada se verifica mediante un programa Assembly RV32I almacenado en la memoria Flash simulada.

El procesador ejecuta instrucciones aritméticas, lógicas, de acceso a memoria y de control de flujo.

```mermaid
flowchart TD
    ASM["program.S"]
    COMPILER["Clang / LLVM"]
    ELF["program.elf"]
    BIN["program.bin"]
    HEX["firmware_flash.hex"]
    FLASH["SPI Flash Model"]
    SPI["MappedSPI"]
    CPU["FemtoRV32"]
    RAM["SPI RAM Model"]
    TEST["Cocotb"]

    ASM --> COMPILER
    COMPILER --> ELF
    ELF --> BIN
    BIN --> HEX
    HEX --> FLASH

    FLASH <--> SPI
    SPI <--> CPU
    SPI <--> RAM

    CPU -->|"mem_wdata"| TEST
```

### Instrucciones verificadas

| Categoría | Instrucciones |
| --- | --- |
| Aritmética | ADD, SUB |
| Lógica | AND, OR, XOR |
| Desplazamiento | SLL, SRL, SRA |
| Comparación | SLT, SLTU |
| Inmediatos | ADDI, ANDI, ORI, XORI |
| Desplazamientos inmediatos | SLLI, SRLI, SRAI |
| Comparaciones inmediatas | SLTI, SLTIU |
| Carga de inmediatos superiores | LUI, AUIPC |
| Acceso a RAM | SW, LW, SB, LBU |
| Saltos condicionales | BEQ, BNE, BLT, BGE, BLTU, BGEU |
| Saltos incondicionales | JAL, JALR |

La ejecución satisfactoria de estas instrucciones permite comprobar funcionalmente:

- La lectura de instrucciones desde SPI Flash.
- La selección correcta de memoria.
- El direccionamiento de Flash y RAM.
- La escritura y lectura de palabras en RAM.
- Los casos concretos de escritura y lectura de byte incluidos en el firmware.
- La sincronización entre el procesador y el controlador.
- La finalización de las transacciones SPI.
- La reorganización de los bytes recibidos.
- La ejecución de saltos que modifican la dirección de lectura de Flash.

Estas pruebas no constituyen una validación exhaustiva de todas las instrucciones RV32I ni de todas las posibles transacciones SPI.

## 27. Compilación del firmware

Desde la carpeta `cocotb`:

```bash
make firmware
```

Alternativamente, el firmware puede compilarse manualmente:

```bash
clang \
    --target=riscv32-unknown-elf \
    -march=rv32i \
    -mabi=ilp32 \
    -nostdlib \
    -fuse-ld=lld \
    -Wl,--image-base=0 \
    -Wl,-Ttext=0 \
    -Wl,--no-relax \
    -o program.elf program.S
```

Convertir el archivo ELF a binario:

```bash
llvm-objcopy \
    -O binary \
    program.elf \
    program.bin
```

Generar la imagen hexadecimal para la memoria Flash:

```bash
python3 bin_to_hex.py \
    program.bin \
    firmware_flash.hex
```

El archivo hexadecimal es utilizado por el modelo de memoria SPI Flash mediante `$readmemh`.

Los resultados esperados de Cocotb deben corresponder exactamente al firmware compilado, incluyendo los operandos y la dirección de la instrucción AUIPC.

## 28. Ejecución de la simulación RTL

Activar el entorno virtual:

```bash
cd cocotb

source .venv/bin/activate
```

Limpiar archivos de simulación anteriores:

```bash
make clean
```

Ejecutar la prueba funcional:

```bash
make sim \
    COCOTB_TEST_MODULES=test_rv32i \
    IMAGE=firmware_flash.hex
```

Si `firmware_flash.hex` contiene temporalmente el firmware UART, utilizar el respaldo correspondiente a la prueba RV32I:

```bash
make sim \
    COCOTB_TEST_MODULES=test_rv32i \
    IMAGE=firmware_flash.rv32i.hex
```

El resultado esperado es la aprobación de las 27 comprobaciones funcionales del programa.

También pueden ejecutarse las pruebas de los demás periféricos para verificar que el controlador SPI continúa funcionando como mecanismo de acceso al firmware.

```bash
make sim \
    COCOTB_TEST_MODULES=test_uart \
    IMAGE=firmware_uart.hex
```

```bash
make sim \
    COCOTB_TEST_MODULES=test_i2c \
    IMAGE=firmware_i2c.hex
```

Las pruebas RV32I, UART TX e I²C fueron reportadas como aprobadas durante el desarrollo. La regresión de los tres ensayos sobre una misma revisión del RTL debe conservarse como evidencia de la versión final.

## 29. Visualización de señales mediante GTKWave

La simulación genera un archivo de formas de onda:

```text
cocotb_femto.vcd
```

Para visualizarlo:

```bash
gtkwave cocotb_femto.vcd
```

### Señales recomendadas

| Grupo | Señales |
| --- | --- |
| Procesador | `PC`, `instr` |
| Bus de memoria | `mem_address`, `mem_wdata`, `mem_rdata`, `mem_wmask` |
| Decodificador | `cs_flash`, `cs_ram` |
| Máquina de estados | `state` |
| Contador compartido | `bit_cnt` |
| Divisor de frecuencia | `div_counter`, `tick` |
| Registro TX | `shift_out` |
| Registro RX | `shift_in` |
| Buffer de escritura | `wdata_reg` |
| Dirección SPI | `addr_reg` |
| Selección de memoria | `CS_N_FLASH`, `CS_N_RAM` |
| Bus SPI | `CLK`, `MOSI`, `MISO` |
| Ocupación | `rbusy`, `wbusy` |

### Comprobaciones visuales

1. Solamente una memoria debe estar seleccionada durante una transacción.
2. El reloj SPI debe permanecer en nivel bajo fuera de las transferencias.
3. La frecuencia SPI debe cambiar según la memoria seleccionada.
4. El comando de lectura debe corresponder a `0x03`.
5. El comando de escritura debe corresponder a `0x02`.
6. El contador debe completar 32 bits durante el encabezado.
7. El contador debe reiniciarse al iniciar la fase de datos.
8. MOSI debe desplazarse en los flancos descendentes SPI.
9. MISO debe capturarse en los flancos ascendentes SPI.
10. Las señales de ocupación deben liberarse al finalizar la transacción.
11. Los datos recibidos deben coincidir con los esperados por el procesador.

## 30. Consideraciones sobre escrituras parciales

El procesador FemtoRV genera una máscara de escritura de cuatro bits:

```verilog
wire [3:0] mem_wmask;
```

Esta máscara permite identificar los bytes que deben modificarse durante instrucciones como:

- `SB`: Store Byte.
- `SH`: Store Halfword.
- `SW`: Store Word.

En la implementación de referencia del controlador unificado, la solicitud de escritura se obtiene mediante:

```verilog
wire wr = |mem_wmask;
```

Sin embargo, `MappedSPI` no recibe directamente `mem_wmask` y transmite una palabra completa de 32 bits durante la fase de escritura.

Además, la dirección SPI se alinea a cuatro bytes.

Por esta razón, aunque determinados casos de `SB/LBU` pueden superar las pruebas funcionales, esto no garantiza la implementación completa de escrituras parciales.

Para verificar esta funcionalidad se recomienda comprobar:

- Escritura de un byte en cada posición de una palabra.
- Escritura de media palabra en posiciones alineadas.
- Conservación de los bytes vecinos.
- Lectura posterior de la palabra completa.
- Correspondencia entre `mem_wmask`, dirección y datos transmitidos.

Una futura extensión podría incorporar la máscara de escritura al controlador o implementar un mecanismo de lectura, modificación y escritura.

## 31. Evaluación mediante síntesis lógica

La unificación busca reducir el área mediante la eliminación de recursos duplicados.

Para evaluar cuantitativamente la optimización se propone sintetizar ambas arquitecturas utilizando:

- Yosys.
- Biblioteca de celdas estándar SKY130.
- Las mismas restricciones de síntesis.
- La misma configuración tecnológica.
- El mismo nivel de integración de periféricos.

```mermaid
flowchart LR
    ORIGINAL["Arquitectura SPI original"]
    UNIFIED["Arquitectura SPI unificada"]

    SYNTH1["Síntesis Yosys"]
    SYNTH2["Síntesis Yosys"]

    NET1["Netlist original"]
    NET2["Netlist unificada"]

    COMP["Comparación de área y recursos"]

    ORIGINAL --> SYNTH1
    UNIFIED --> SYNTH2

    SYNTH1 --> NET1
    SYNTH2 --> NET2

    NET1 --> COMP
    NET2 --> COMP
```

### Métricas de comparación

| Métrica | Arquitectura original | Arquitectura unificada |
| --- | --- | --- |
| Número de celdas | Pendiente | Pendiente |
| Número de flip-flops | Pendiente | Pendiente |
| Número de multiplexores | Pendiente | Pendiente |
| Área de silicio | Pendiente | Pendiente |
| Frecuencia máxima | Pendiente | Pendiente |
| Camino crítico | Pendiente | Pendiente |
| Consumo estimado | Pendiente | Pendiente |

El porcentaje de reducción de área se calculará mediante:

$$
R_A=\frac{A_{original}-A_{unificado}}{A_{original}}\times100\%
$$

Donde:

- $A_{original}$ representa el área de la arquitectura original.
- $A_{unificado}$ representa el área de la arquitectura con el controlador SPI compartido.

No se debe comparar directamente una arquitectura original sin I²C contra una arquitectura unificada con I²C para atribuir toda la diferencia de área a la optimización SPI.

La comparación debe realizarse sobre configuraciones equivalentes o sintetizando los controladores SPI de manera independiente.

## 32. Ventajas de la arquitectura unificada

### Reducción de recursos

La arquitectura elimina la duplicación de máquinas de estados, registros de desplazamiento, contadores y divisores de frecuencia.

### Simplificación del camino de datos

Flash y RAM comparten una única interfaz de lectura hacia el procesador.

### Reducción de pines

Las dos memorias comparten MOSI, MISO y CLK, conservando únicamente señales Chip Select independientes.

### Configuración independiente de frecuencia

Cada memoria puede funcionar a una frecuencia SPI diferente sin requerir dos divisores de frecuencia físicos.

### Conservación de la estructura original

Se mantienen los cuatro estados fundamentales y el estilo secuencial de control mediante `always` y `case`.

### Mayor flexibilidad

El parámetro `RAM_LITTLE_ENDIAN` permite adaptar el orden de bytes de la RAM sin modificar la máquina de estados.

### Facilidad de integración

El controlador mantiene la interfaz de memoria del procesador, permitiendo incorporar otros periféricos mapeados en memoria, como UART e I²C.

## 33. Limitaciones y trabajo futuro

- No se permiten accesos simultáneos a Flash y RAM.
- Flash únicamente admite operaciones de lectura.
- Las transacciones utilizan un encabezado fijo de 32 bits.
- Las transferencias de datos son de 32 bits.
- No se implementan otros modos SPI distintos del modo 0.
- No se implementa DMA.
- No se implementan buffers FIFO.
- No se contemplan ciclos dummy adicionales para otros comandos de Flash.
- Las direcciones se alinean a palabras de cuatro bytes.
- Las escrituras parciales requieren validación y posiblemente modificaciones adicionales.
- Se debe comprobar la compatibilidad del protocolo RAM con dispositivos físicos.
- Se debe cuantificar la reducción efectiva del área mediante síntesis.
- Se debe verificar el comportamiento temporal de la netlist sintetizada.

## 35. Conclusiones

La unificación de los módulos `MappedSPIFlash` y `MappedSPIRAM` permite obtener una arquitectura SPI compartida que conserva la estructura fundamental de control de los módulos originales.

Mediante la reutilización de una única máquina de estados, un contador de transferencia, un divisor de frecuencia y registros de desplazamiento comunes, se reduce la duplicación de recursos y se simplifica la comunicación entre el procesador FemtoRV32 y las memorias externas.

La implementación mantiene señales Chip Select independientes y permite configurar diferentes frecuencias de comunicación para Flash y RAM.

Asimismo, la normalización de los encabezados SPI y de las transferencias de datos facilita la reutilización del camino de transmisión y recepción, aunque introduce cambios respecto al protocolo RAM original.

La verificación funcional mediante Cocotb permite comprobar la ejecución de programas RV32I y el acceso a las memorias SPI, proporcionando una base para la integración de otros periféricos.

Finalmente, la síntesis lógica permitirá determinar el impacto real de la optimización sobre el área de silicio, mientras que la simulación postsíntesis y la implementación en FPGA permitirán evaluar el funcionamiento de la arquitectura en etapas posteriores del diseño.

## 36. Referencias

- [FemtoRV — Learn FPGA](https://github.com/BrunoLevy/learn-fpga)
- [Repositorio VLSI](https://github.com/mperezvar/VLSI)
- [Cocotb Documentation](https://docs.cocotb.org/)
- [Icarus Verilog](https://steveicarus.github.io/iverilog/)
- [Yosys Documentation](https://yosyshq.readthedocs.io/)
- [SkyWater SKY130 PDK](https://skywater-pdk.readthedocs.io/)
- [Tiny Tapeout](https://tinytapeout.com/)
- [RISC-V Specifications](https://riscv.org/technical/specifications/)
