`timescale 1ns / 1ps

// Behavioral model of an external SPI RAM (not synthesizable SoC RTL).
// SPI mode 0: sample SI on rising SCK, prepare SO on falling SCK.
// Commands: 03 read, 02 write; 24-bit byte address, sequential byte access.
// Default capacity matches the 64 KiB RAM region in the refactored femto.
module spiram #(
    parameter integer MEM_BYTES = 65536
)(
    input  wire CS,
    input  wire SCK,
    input  wire SI,
    output wire SO
);
    localparam [2:0] CMD   = 3'd0,
                     ADDR2 = 3'd1,
                     ADDR1 = 3'd2,
                     ADDR0 = 3'd3,
                     READ  = 3'd4,
                     WRITE = 3'd5,
                     IGNORE = 3'd6;

    reg [7:0] mem [0:MEM_BYTES-1];
    reg [2:0] state = CMD;
    reg [2:0] bit_cnt = 3'd0;
    reg [7:0] shift_reg = 8'd0;
    reg [7:0] cmd = 8'd0;
    reg [23:0] addr = 24'd0;
    reg so_reg = 1'b0;
    wire [7:0] rx_byte = {shift_reg[6:0], SI};
    wire [7:0] read_byte = (addr < MEM_BYTES) ? mem[addr] : 8'hxx;
    integer i;
    initial begin
        for (i = 0; i < MEM_BYTES; i = i + 1)
            mem[i] = 8'd0;
    end

    // No bus contention: drive MISO only during a selected read.
    assign SO = (!CS && state == READ) ? so_reg : 1'bz;

    // Receive command, address, and write bytes; advance read byte pointer.
    // CS rising terminates the transaction without erasing memory.
    always @(posedge SCK or posedge CS) begin
        if (CS) begin
            state     <= CMD;
            bit_cnt   <= 3'd0;
            shift_reg <= 8'd0;
            cmd       <= 8'd0;
            addr      <= 24'd0;
        end else begin
            shift_reg <= rx_byte;
            bit_cnt   <= bit_cnt + 3'd1;
            if (bit_cnt == 3'd7) begin
                bit_cnt <= 3'd0;
                case (state)
                    CMD: begin
                        cmd <= rx_byte;
                        state <= ((rx_byte == 8'h03) || (rx_byte == 8'h02))
                                 ? ADDR2 : IGNORE;
                    end
                    ADDR2: begin
                        addr[23:16] <= rx_byte;
                        state <= ADDR1;
                    end
                    ADDR1: begin
                        addr[15:8] <= rx_byte;
                        state <= ADDR0;
                    end
                    ADDR0: begin
                        addr[7:0] <= rx_byte;
                        state <= (cmd == 8'h03) ? READ : WRITE;
                    end
                    READ: begin
                        addr <= addr + 24'd1;
                    end
                    WRITE: begin
                        if (addr < MEM_BYTES)
                            mem[addr] <= rx_byte;
                        addr <= addr + 24'd1;
                    end
                    default: state <= IGNORE;
                endcase
            end
        end
    end

    // The first data bit is prepared on the falling edge immediately
    // after the last address bit. Subsequent bytes use the updated addr.
    // so_reg has exactly one procedural driver.
    always @(negedge SCK or posedge CS) begin
        if (CS)
            so_reg <= 1'b0;
        else if (state == READ)
            so_reg <= read_byte[3'd7 - bit_cnt];
        else
            so_reg <= 1'b0;
    end
endmodule
