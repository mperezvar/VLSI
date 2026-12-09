// Shared SPI controller, mode 0, active-low synchronous reset.
// Original four-state control: START, WAIT_INST, SEND, RECEIVE.
// Interface and 32-bit transaction format follow MappedSPI(1).v.
// mem_addr is a byte address; full aligned 32-bit accesses only.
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
    localparam START     = 2'b00;
    localparam WAIT_INST = 2'b01;
    localparam SEND      = 2'b10;
    localparam RECEIVE   = 2'b11;

    localparam integer MAX_HALF = (FLASH_HALF_PERIOD > RAM_HALF_PERIOD) ?
                                  FLASH_HALF_PERIOD : RAM_HALF_PERIOD;
    localparam integer DIV_WIDTH = (MAX_HALF > 1) ? $clog2(MAX_HALF) : 1;
    localparam [DIV_WIDTH-1:0] FLASH_LAST = FLASH_HALF_PERIOD - 1;
    localparam [DIV_WIDTH-1:0] RAM_LAST = RAM_HALF_PERIOD - 1;

    reg [1:0] state;
    reg [4:0] bit_cnt;
    reg [DIV_WIDTH-1:0] div_counter;
    reg [31:0] shift_out;
    reg [31:0] shift_in;
    reg [31:0] wdata_reg;
    reg read_is_ram;

    // Address MUX (diagram): no additional storage.
    wire [23:0] addr_reg;
    assign addr_reg = {chip_select_flash ? mem_addr[23:16] : 8'h00,
                       mem_addr[15:2], 2'b00};

    // The registered chip select holds the divider choice during a transfer.
    wire tick;
    assign tick = (div_counter == (CS_N_RAM ? FLASH_LAST : RAM_LAST));

    assign MOSI = shift_out[31];
    assign rdata = (!read_is_ram || RAM_LITTLE_ENDIAN) ?
                   {shift_in[7:0], shift_in[15:8], shift_in[23:16], shift_in[31:24]} :
                   shift_in;

    // Shared clock divider. Both half-period parameters must be >= 1.
    // Internal registers always use the system clock, never SPI CLK.
    always @(negedge clk) begin
        if (!reset) begin
            div_counter <= 0;
            CLK <= 1'b0;
        end else if (state == SEND || state == RECEIVE) begin
            if (tick) begin
                div_counter <= 0;
                CLK <= ~CLK;
            end else begin
                div_counter <= div_counter + 1'b1;
            end
        end else begin
            CLK <= 1'b0;
            // START also supplies the final chip-select hold interval.
            if (state == START && (!CS_N_FLASH || !CS_N_RAM) && !tick)
                div_counter <= div_counter + 1'b1;
            else
                div_counter <= 0;
        end
    end

    // Original sequential case-based control, with a shared datapath.
    always @(negedge clk) begin
        if (!reset) begin
            state <= START;
            CS_N_FLASH <= 1'b1;
            CS_N_RAM <= 1'b1;
            rbusy <= 1'b0;
            wbusy <= 1'b0;
            bit_cnt <= 0;
            shift_out <= 0;
            shift_in <= 0;
            wdata_reg <= 0;
            read_is_ram <= 1'b0;
        end else begin
            case (state)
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

                WAIT_INST: begin
                    // Accept exactly one device. Flash is read-only.
                    if (chip_select_flash && !chip_select_ram && rd && !wr) begin
                        CS_N_FLASH <= 1'b0;
                        rbusy <= 1'b1;
                        read_is_ram <= 1'b0;
                        shift_out <= {8'h03, addr_reg};
                        state <= SEND;
                    end else if (chip_select_ram && !chip_select_flash && (rd || wr)) begin
                        CS_N_RAM <= 1'b0;
                        // RAM write priority, as in the supplied unified module.
                        rbusy <= !wr;
                        wbusy <= wr;
                        if (wr) begin
                            shift_out <= {8'h02, addr_reg};
                            wdata_reg <= RAM_LITTLE_ENDIAN ?
                                {wdata[7:0], wdata[15:8], wdata[23:16], wdata[31:24]} : wdata;
                        end else begin
                            shift_out <= {8'h03, addr_reg};
                            read_is_ram <= 1'b1;
                        end
                        state <= SEND;
                    end
                end

                SEND: begin
                    // Change MOSI on falling SPI edges only.
                    if (tick && CLK) begin
                        if (bit_cnt == 5'd31) begin
                            bit_cnt <= 0;
                            shift_out <= wbusy ? wdata_reg : 32'd0;
                            state <= RECEIVE;
                        end else begin
                            bit_cnt <= bit_cnt + 1'b1;
                            shift_out <= {shift_out[30:0], 1'b0};
                        end
                    end
                end

                RECEIVE: begin
                    // Same data phase for both operations; no fifth state.
                    if (tick && !CLK && rbusy)
                        shift_in <= {shift_in[30:0], MISO};

                    if (tick && CLK) begin
                        if (bit_cnt == 5'd31) begin
                            bit_cnt <= 0;
                            state <= START;
                        end else begin
                            bit_cnt <= bit_cnt + 1'b1;
                            if (wbusy)
                                shift_out <= {shift_out[30:0], 1'b0};
                        end
                    end
                end

                default: state <= START;
            endcase
        end
    end
endmodule
