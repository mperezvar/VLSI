/* verilator lint_off SYNCASYNCNET */
module tt_um_femto(
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // always 1 when the design is powered, so you can ignore it
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

  // Register the reset on the negative edge of clock for safety.
  // This also allows the option of async reset in the design, which might be preferable in some cases
  
  reg resetn;
  /* verilator lint_on SYNCASYNCNET */
  always @(negedge clk) begin
      resetn <= rst_n;
   end
  /* verilator lint_off UNDRIVEN */
	
	femto femto0(
      .clk          (clk),
      .resetn       (resetn),

      // Shared SPI bus
      .spi_mosi     (uo_out[0]),
      .spi_miso     (ui_in[0]),
      .spi_clk      (uo_out[5]),

      // Chip Select
      .spi_cs_n     (uo_out[2]),
      .spi_cs_n_ram (uo_out[3]),

      // UART and LED
      .LEDS         (uo_out[6]),
      .TXD          (uo_out[7]),
      .RXD          (ui_in[2]),
      .i2c_sda_in   (uio_in[0]),
      .i2c_scl_in   (uio_in[1]),
      .i2c_sda_drive_low (uio_oe[0]),
      .i2c_scl_drive_low (uio_oe[1])
    );
	
   // Unused outputs
    assign uo_out[1] = 1'b0;
    assign uo_out[4] = 1'b0;

    // I2C open drain: output data always zero; OE sinks the line.
    assign uio_out = 8'b0;
    assign uio_oe[7:2] = 6'b0;

    wire unused_inputs = &{
        1'b0, ena, uio_in[7:2], ui_in[7:3], ui_in[1]
    };	
/* verilator lint_on UNDRIVEN */
endmodule

module femto #(
    parameter integer CLK_FREQ = 27000000,
    parameter integer UART_BAUD = 115200,
    parameter integer FLASH_HALF_PERIOD = 1,
    parameter integer RAM_HALF_PERIOD = 5,
    parameter RAM_LITTLE_ENDIAN = 1'b0,
    parameter integer I2C_FREQ = 100000
)(
    input wire clk,
    input wire resetn,

    // Shared SPI bus
    output wire spi_mosi,
    input  wire spi_miso,
    output wire spi_clk,

    // Chip Select
    output wire spi_cs_n,
    output wire spi_cs_n_ram,

    // UART
    output wire LEDS,
    input  wire RXD,
    output wire TXD,

    // I2C open-drain interface
    input wire i2c_sda_in,
    input wire i2c_scl_in,
    output wire i2c_sda_drive_low,
    output wire i2c_scl_drive_low
);

// ======================================================
// CPU Memory Bus
// ======================================================

wire [31:0] mem_address;
wire [31:0] mem_rdata;
wire [31:0] mem_wdata;
wire [3:0]  mem_wmask;
wire        mem_rstrb;

wire wr = |mem_wmask;
wire rd = mem_rstrb;

// ======================================================
// Address Decoder
// ======================================================

wire cs_flash;
wire cs_ram;
wire cs_uart;
wire cs_i2c;

localparam [15:0] FLASH_REGION = 16'h0000;
localparam [15:0] RAM_REGION   = 16'h0001;
localparam [15:0] UART_REGION  = 16'h0040;
localparam [15:0] I2C_REGION   = 16'h0041;

assign cs_flash = (mem_address[31:16] == FLASH_REGION);
assign cs_ram   = (mem_address[31:16] == RAM_REGION);
assign cs_uart  = (mem_address[31:16] == UART_REGION);
assign cs_i2c   = (mem_address[31:16] == I2C_REGION);

// ======================================================
// Peripheral Signals
// ======================================================

wire [31:0] spi_rdata;
wire [31:0] uart_dout;
wire [31:0] i2c_dout;

wire spi_rbusy;
wire spi_wbusy;

// ======================================================
// CPU Instance
// ======================================================
   

   FemtoRV32 CPU(
      .clk(clk),
      .reset(resetn),
      .interrupt_request(1'b0),
      .mem_addr(mem_address),
      .mem_rdata(mem_rdata),
      .mem_rstrb(mem_rstrb),
      .mem_wdata(mem_wdata),
      .mem_wmask(mem_wmask),
      .mem_rbusy(spi_rbusy),
      .mem_wbusy(spi_wbusy)
   ); 

   // ======================================================
// Unified SPI controller: FLASH + RAM
// ======================================================

MappedSPI #(
    .FLASH_HALF_PERIOD(1),
    .RAM_HALF_PERIOD(5),
    .RAM_LITTLE_ENDIAN(0)
   ) mapped_spi (
      .clk(clk),
      .reset(resetn),

      // Memory selection
      .chip_select_flash(cs_flash),
      .chip_select_ram(cs_ram),

      // CPU memory interface
      .rd(rd),
      .wr(wr),
      .mem_addr(mem_address[23:0]),
      .wdata(mem_wdata),
      .rdata(spi_rdata),
      .rbusy(spi_rbusy),
      .wbusy(spi_wbusy),

      // SPI interface
      .CLK(spi_clk),
      .CS_N_FLASH(spi_cs_n),
      .CS_N_RAM(spi_cs_n_ram),
      .MOSI(spi_mosi),
      .MISO(spi_miso)
   );


  peripheral_uart #(
     .clk_freq(27000000),    // 27000000 for gowin
     .baud(115200)            // 57600 for gowin
   ) per_uart(
     .clk(clk), 
     .rst(!resetn), 
     .d_in(mem_wdata[7:0]), 
     .cs(cs_uart), 
     .addr(mem_address[4:0]), 
     .wr(wr), 
     .d_out(uart_dout), 
     .uart_tx(TXD), 
     .uart_rx(RXD), 
     .ledout(LEDS)
   ); 


// ======================================================
// I2C master (independent memory-mapped peripheral)
// ======================================================
peripheral_i2c #(.CLK_FREQ(CLK_FREQ), .I2C_FREQ(I2C_FREQ)) per_i2c (
    .clk(clk), .resetn(resetn), .cs(cs_i2c), .wr(wr),
    .addr(mem_address[15:0]), .d_in(mem_wdata[7:0]), .d_out(i2c_dout),
    .sda_in(i2c_sda_in), .scl_in(i2c_scl_in),
    .sda_drive_low(i2c_sda_drive_low), .scl_drive_low(i2c_scl_drive_low)
);

// ======================================================
// Read Data Multiplexer
// ======================================================

assign mem_rdata = (cs_flash | cs_ram) ? spi_rdata :
                    cs_uart            ? uart_dout :
                    cs_i2c             ? i2c_dout : 32'b0;
 // ============== MUX ========================  // 

`ifdef BENCH
   always @(posedge clk) begin
      if(cs_uart & wr) begin
	 $write("%c", mem_wdata[7:0] );
	 $fflush(32'h8000_0001);
      end
   end
`endif

endmodule