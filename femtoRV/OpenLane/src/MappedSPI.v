// Shared memory-mapped SPI controller: SPI mode 0 (CPOL=0, CPHA=0).
// Active-low synchronous reset; all registers use negedge clk.
// Requests are one-clock strobes; only one transaction can be outstanding.
// mem_addr is a BYTE address; only aligned full 32-bit transfers.
// Verilog-2005 RTL. All submodules are defined in this file.

module MappedSPI #(
    parameter integer FLASH_HALF_PERIOD = 1,
    parameter integer RAM_HALF_PERIOD   = 5,
    parameter RAM_LITTLE_ENDIAN = 1'b0
)(
    input  wire        clk,
    input  wire        reset,
    input  wire        chip_select_flash,
    input  wire        chip_select_ram,
    input  wire        rd,
    input  wire        wr,
    input  wire [23:0] mem_addr,
    input  wire [31:0] wdata,
    output wire [31:0] rdata,
    output wire        rbusy,
    output wire        wbusy,
    output wire        CLK,
    output wire        CS_N_FLASH,
    output wire        CS_N_RAM,
    output wire        MOSI,
    input  wire        MISO
);
    // Interconnect only: no storage or procedural logic in the top level.
    wire        tick, rise_spi, fall_spi;
    wire        last_bit;
    wire        clock_enable, transfer;
    wire        inc, rst;
    wire        addr_sel;
    wire [2:0]  sel_out;
    wire        ld, sh_out, shi_in, ld_wdata;
    wire        is_write_op, read_is_ram;

    SPI_Control u_control (
        .clk(clk), .reset(reset),
        .chip_select_flash(chip_select_flash),
        .chip_select_ram(chip_select_ram),
        .rd(rd), .wr(wr),
        .tick(tick), .rise_spi(rise_spi), .fall_spi(fall_spi),
        .last_bit(last_bit),
        .clock_enable(clock_enable), .transfer(transfer),
        .inc(inc), .rst(rst), .addr_sel(addr_sel),
        .sel_out(sel_out), .ld(ld), .sh_out(sh_out), .shi_in(shi_in),
        .ld_wdata(ld_wdata), .is_write_op(is_write_op),
        .read_is_ram(read_is_ram),
        .CS_N_FLASH(CS_N_FLASH), .CS_N_RAM(CS_N_RAM),
        .rbusy(rbusy), .wbusy(wbusy)
    );

    SPI_BitCounter u_bitcounter (
        .clk(clk), .reset(reset), .inc(inc), .rst(rst),
        .last_bit(last_bit)
    );

    SPI_Datapath #(.RAM_LITTLE_ENDIAN(RAM_LITTLE_ENDIAN)) u_datapath (
        .clk(clk), .reset(reset),
        .mem_addr(mem_addr), .wdata(wdata), .rdata(rdata),
        .addr_sel(addr_sel), .sel_out(sel_out),
        .ld(ld), .sh_out(sh_out), .shi_in(shi_in), .ld_wdata(ld_wdata),
        .is_write_op(is_write_op), .read_is_ram(read_is_ram),
        .MOSI(MOSI), .MISO(MISO)
    );

    SPI_ClockDivider #(
        .FLASH_HALF_PERIOD(FLASH_HALF_PERIOD),
        .RAM_HALF_PERIOD(RAM_HALF_PERIOD)
    ) u_clockdivider (
        .clk(clk), .reset(reset),
        .clock_enable(clock_enable), .transfer(transfer),
        .CS_N_RAM(CS_N_RAM), .CLK(CLK), .tick(tick),
        .rise_spi(rise_spi), .fall_spi(fall_spi)
    );
endmodule

// =====================================================================
// CONTROL UNIT: state register, next-state logic, control output decode.
// =====================================================================
module SPI_Control (
    input  wire       clk,
    input  wire       reset,
    input  wire       chip_select_flash,
    input  wire       chip_select_ram,
    input  wire       rd,
    input  wire       wr,
    input  wire       tick,
    input  wire       rise_spi,
    input  wire       fall_spi,
    input  wire       last_bit,
    output wire       clock_enable,
    output wire       transfer,
    output wire       inc,
    output wire       rst,
    output wire       addr_sel,
    output wire [2:0] sel_out,
    output wire       ld,
    output wire       sh_out,
    output wire       shi_in,
    output wire       ld_wdata,
    output reg        is_write_op,
    output reg        read_is_ram,
    output reg        CS_N_FLASH,
    output reg        CS_N_RAM,
    output wire       rbusy,
    output wire       wbusy
);
    localparam [1:0] IDLE   = 2'd0,
                     HEADER = 2'd1,
                     DATA   = 2'd2,
                     HOLD   = 2'd3;
    localparam [1:0] SEL_DATA  = 2'b00,
                     SEL_READ  = 2'b10,
                     SEL_WRITE = 2'b11;

    reg [1:0] state;
    reg [1:0] next_state;

    // 1. Request decoder (combinational).
    // Reject simultaneous device selection and Flash write requests.
    // RAM write has priority if rd and wr are both asserted.
    wire start_flash, start_ram, start, request_write;
    wire phase_done, hold_done;
    assign start_flash   = chip_select_flash && !chip_select_ram && rd && !wr;
    assign start_ram     = chip_select_ram && !chip_select_flash && (rd || wr);
    assign start         = (state == IDLE) && (start_flash || start_ram);
    assign request_write = start_ram && wr;
    assign phase_done    = fall_spi && last_bit;
    assign hold_done     = (state == HOLD) && tick;

    // 2. State register (sequential only).
    always @(negedge clk) begin
        if (!reset)
            state <= IDLE;
        else
            state <= next_state;
    end

    // 3. Next-state logic (combinational only).
    // Default assignment covers every path; no latch is required.
    always @* begin
        next_state = state;
        case (state)
            IDLE:   if (start)      next_state = HEADER;
            HEADER: if (phase_done) next_state = DATA;
            DATA:   if (phase_done) next_state = HOLD;
            HOLD:   if (tick)       next_state = IDLE;
            default:               next_state = IDLE;
        endcase
    end

    // 4. Control output decoder (combinational only).
    // sel_out[2:1] controls the word MUX; sel_out[0] selects the address.
    assign clock_enable = (state != IDLE);
    assign transfer     = (state == HEADER) || (state == DATA);
    assign inc          = fall_spi && !last_bit;
    assign rst          = (state == IDLE) || phase_done;
    assign addr_sel     = start_flash;
    assign sel_out      = {start ? (request_write ? SEL_WRITE : SEL_READ) :
                                   SEL_DATA, addr_sel};
    assign ld           = start || ((state == HEADER) && phase_done);
    assign sh_out       = fall_spi && !last_bit;
    assign shi_in       = (state == DATA) && !is_write_op && rise_spi;
    assign ld_wdata     = start && request_write;
    assign rbusy        = (state != IDLE) && !is_write_op;
    assign wbusy        = (state != IDLE) && is_write_op;

    // 5. Registered chip select outputs (active low).
    // Keep the selected slave active for HEADER, DATA and HOLD.
    // Both selects are inactive between transactions.
    always @(negedge clk) begin
        if (!reset) begin
            CS_N_FLASH <= 1'b1;
            CS_N_RAM   <= 1'b1;
        end else if (start) begin
            CS_N_FLASH <= !start_flash;
            CS_N_RAM   <= !start_ram;
        end else if ((state == IDLE) || hold_done) begin
            CS_N_FLASH <= 1'b1;
            CS_N_RAM   <= 1'b1;
        end
    end

    // 6. Transaction metadata registers.
    // Keep the read byte-order selection across later write operations.
    always @(negedge clk) begin
        if (!reset)
            is_write_op <= 1'b0;
        else if (start)
            is_write_op <= request_write;
    end

    always @(negedge clk) begin
        if (!reset)
            read_is_ram <= 1'b0;
        else if (start && !request_write)
            read_is_ram <= start_ram;
    end
endmodule

// =====================================================================
// BIT COUNTER: one shared 5-bit counter, reused for header and payload.
// =====================================================================
module SPI_BitCounter (
    input  wire clk,
    input  wire reset,
    input  wire inc,
    input  wire rst,
    output wire last_bit
);
    reg [4:0] bit_cnt;
    wire [4:0] bit_cnt_inc;
    wire [4:0] bit_cnt_next;

    // Combinational arithmetic, comparator and input selection.
    assign bit_cnt_inc  = bit_cnt + 5'd1;
    assign last_bit     = (bit_cnt == 5'd31);
    assign bit_cnt_next = (!reset || rst) ? 5'd0 :
                          inc ? bit_cnt_inc : bit_cnt;

    // Counter register (sequential only).
    always @(negedge clk) begin
        bit_cnt <= bit_cnt_next;
    end
endmodule

// =====================================================================
// DATAPATH: address MUX, output MUX, TX/RX registers and write buffer.
// =====================================================================
module SPI_Datapath #(
    parameter RAM_LITTLE_ENDIAN = 1'b0
)(
    input  wire        clk,
    input  wire        reset,
    input  wire [23:0] mem_addr,
    input  wire [31:0] wdata,
    output wire [31:0] rdata,
    input  wire        addr_sel,
    input  wire [2:0]  sel_out,
    input  wire        ld,
    input  wire        sh_out,
    input  wire        shi_in,
    input  wire        ld_wdata,
    input  wire        is_write_op,
    input  wire        read_is_ram,
    output wire        MOSI,
    input  wire        MISO
);
    localparam [1:0] SEL_DATA  = 2'b00,
                     SEL_READ  = 2'b10,
                     SEL_WRITE = 2'b11;

    reg [31:0] shift_out;
    reg [31:0] shift_in;
    reg [31:0] wdata_reg;
    reg [31:0] mux_out;

    wire [7:0]  addr_hi;
    wire [23:0] addr_reg; // Combinational address bus, not an extra register.
    wire [31:0] read_header, write_header, payload;
    wire [31:0] wdata_swapped, wdata_formatted, rdata_swapped;
    wire [31:0] shift_out_shifted, shift_in_shifted;
    wire [31:0] shift_out_next, shift_in_next, wdata_next;

    // 1. Address MUX: RAM uses a 16-bit offset, Flash a 24-bit address.
    assign addr_hi = addr_sel ? mem_addr[23:16] : 8'h00;
    assign addr_reg = {addr_hi, mem_addr[15:2], 2'b00};

    // 2. Combinational header and data preparation.
    assign read_header  = {8'h03, addr_reg};
    assign write_header = {8'h02, addr_reg};
    assign payload      = is_write_op ? wdata_reg : 32'd0;

    // 3. Output word MUX. All selections, including unused 01, are defined.
    always @* begin
        case (sel_out[2:1])
            SEL_READ:  mux_out = read_header;
            SEL_WRITE: mux_out = write_header;
            SEL_DATA:  mux_out = payload;
            default:   mux_out = 32'd0;
        endcase
    end

    // 4. Byte ordering (combinational wiring).
    assign wdata_swapped = {wdata[7:0], wdata[15:8], wdata[23:16], wdata[31:24]};
    assign wdata_formatted = RAM_LITTLE_ENDIAN ? wdata_swapped : wdata;
    assign rdata_swapped = {shift_in[7:0], shift_in[15:8],
                            shift_in[23:16], shift_in[31:24]};
    assign rdata = (!read_is_ram || RAM_LITTLE_ENDIAN) ? rdata_swapped : shift_in;

    // 5. Shift operations and next-value MUXes (combinational only).
    assign shift_out_shifted = {shift_out[30:0], 1'b0};
    assign shift_in_shifted  = {shift_in[30:0], MISO};
    assign shift_out_next = !reset ? 32'd0 :
                            ld ? mux_out :
                            sh_out ? shift_out_shifted : shift_out;
    assign shift_in_next  = !reset ? 32'd0 :
                            shi_in ? shift_in_shifted : shift_in;
    assign wdata_next     = !reset ? 32'd0 :
                            ld_wdata ? wdata_formatted : wdata_reg;

    // 6. Sequential storage. Each block drives exactly one register.
    always @(negedge clk) begin
        shift_out <= shift_out_next;
    end

    always @(negedge clk) begin
        shift_in <= shift_in_next;
    end

    always @(negedge clk) begin
        wdata_reg <= wdata_next;
    end

    assign MOSI = shift_out[31];
endmodule

// =====================================================================
// SHARED CLOCK DIVIDER: no generated clock used for internal registers.
// HALF_PERIOD parameters must be positive integers (>= 1).
// =====================================================================
module SPI_ClockDivider #(
    parameter integer FLASH_HALF_PERIOD = 1,
    parameter integer RAM_HALF_PERIOD   = 5
)(
    input  wire clk,
    input  wire reset,
    input  wire clock_enable,
    input  wire transfer,
    input  wire CS_N_RAM,
    output reg  CLK,
    output wire tick,
    output wire rise_spi,
    output wire fall_spi
);
    localparam integer MAX_HALF = (FLASH_HALF_PERIOD > RAM_HALF_PERIOD) ?
                                  FLASH_HALF_PERIOD : RAM_HALF_PERIOD;
    localparam integer DIV_WIDTH = (MAX_HALF > 1) ? $clog2(MAX_HALF) : 1;
    localparam [DIV_WIDTH-1:0] FLASH_LAST = FLASH_HALF_PERIOD - 1;
    localparam [DIV_WIDTH-1:0] RAM_LAST   = RAM_HALF_PERIOD - 1;

    reg [DIV_WIDTH-1:0] div_counter;
    wire [DIV_WIDTH-1:0] div_limit, div_counter_inc, div_counter_next;
    wire clk_next;

    // 1. Combinational limit MUX, comparator, increment and next values.
    assign div_limit = CS_N_RAM ? FLASH_LAST : RAM_LAST;
    assign tick = (div_counter == div_limit);
    assign div_counter_inc = div_counter + 1'b1;
    assign div_counter_next = (!reset || !clock_enable || tick) ?
                              {DIV_WIDTH{1'b0}} : div_counter_inc;
    assign clk_next = (!reset || !transfer) ? 1'b0 : tick ? !CLK : CLK;

    // Internal clock enables predict the corresponding SPI edge.
    assign rise_spi = transfer && tick && !CLK;
    assign fall_spi = transfer && tick && CLK;

    // 2. Sequential registers: system clock only.
    always @(negedge clk) begin
        div_counter <= div_counter_next;
    end

    always @(negedge clk) begin
        CLK <= clk_next;
    end
endmodule
