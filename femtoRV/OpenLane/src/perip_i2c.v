// Memory-mapped single-master I2C, 7-bit addressing in firmware.
// Open drain: drive_low=1 sinks the line, 0 releases it.
// Commands are write strobes, accepted only while BUSY=0.
module peripheral_i2c #(
    parameter integer CLK_FREQ = 27000000,
    parameter integer I2C_FREQ = 100000
)(
    input wire clk, input wire resetn,
    input wire cs, input wire wr,
    input wire [15:0] addr,
    input wire [7:0] d_in,
    output reg [31:0] d_out,
    input wire sda_in, input wire scl_in,
    output reg sda_drive_low, output reg scl_drive_low
);
    localparam [2:0] IDLE=0, START=1, TRANSFER=2, ACK=3, STOP=4;
    localparam [15:0] DATA_ADDR=16'h0000, CTRL_ADDR=16'h0004,
                      STATUS_ADDR=16'h0008;
    // Ceiling division: do not exceed requested SCL frequency.
    localparam integer QUARTER = (CLK_FREQ + 4*I2C_FREQ - 1)/(4*I2C_FREQ);
    localparam integer DIV_W = QUARTER > 1 ? $clog2(QUARTER) : 1;
    localparam [DIV_W-1:0] DIV_LAST = QUARTER-1;
    reg [2:0] state, phase, bit_count;
    reg [DIV_W-1:0] div_counter;
    reg [7:0] data_reg; // TX and RX share the same shift register
    reg is_read, read_nack, nack, done, error, active;
    reg [1:0] sda_sync, scl_sync;
    wire busy = (state != IDLE);
    // Phases 2 and 3 count only once SCL actually goes high.
    wire wait_scl = busy && (phase == 3'd2 || phase == 3'd3) && !scl_sync[1];
    wire tick = (div_counter == DIV_LAST);

    always @(posedge clk) begin
        if (!resetn) begin
            sda_sync <= 2'b11;
            scl_sync <= 2'b11;
        end else begin
            sda_sync <= {sda_sync[0], sda_in};
            scl_sync <= {scl_sync[0], scl_in};
        end
    end

    always @* begin
        d_out = 32'b0;
        if (cs) begin
            case (addr)
                DATA_ADDR: d_out = {24'b0, data_reg};
                STATUS_ADDR: d_out = {27'b0, active, error, done, nack, busy};
                default: d_out = 32'b0;
            endcase
        end
    end

    always @(posedge clk) begin
        if (!resetn) begin
            state <= IDLE; phase <= 0; bit_count <= 0; div_counter <= 0;
            data_reg <= 0; is_read <= 0; read_nack <= 0;
            nack <= 0; done <= 0; error <= 0; active <= 0;
            sda_drive_low <= 0; scl_drive_low <= 0;
        end else if (state == IDLE) begin
            div_counter <= 0;
            phase <= 0;
            bit_count <= 0;
            if (cs && wr) begin
                case (addr)
                    DATA_ADDR: data_reg <= d_in;
                    CTRL_ADDR: begin
                        done <= 0; nack <= 0; error <= 0;
                        case (d_in)
                            8'h01: state <= START; // START / repeated START
                            8'h02: begin
                                if (active) state <= STOP;
                                else begin error <= 1; done <= 1; end
                            end
                            8'h04, 8'h08, 8'h18: begin
                                if (active) begin
                                    is_read <= (d_in != 8'h04);
                                    read_nack <= (d_in == 8'h18);
                                    state <= TRANSFER;
                                end else begin error <= 1; done <= 1; end
                            end
                            default: begin error <= 1; done <= 1; end
                        endcase
                    end
                    default: ;
                endcase
            end
        end else if (wait_scl) begin
            div_counter <= 0; // clock stretching: wait indefinitely for release
        end else if (!tick) begin
            div_counter <= div_counter + 1'b1;
        end else begin
            div_counter <= 0;
            phase <= phase + 1'b1;
            case (state)
                START: case (phase)
                    0: sda_drive_low <= 0; // release SDA with SCL low for repeated START
                    1: scl_drive_low <= 0;
                    3: sda_drive_low <= 1; // SDA falling while SCL high
                    5: begin
                        scl_drive_low <= 1;
                        active <= 1; done <= 1; state <= IDLE; phase <= 0;
                    end
                    default: ;
                endcase
                TRANSFER: case (phase)
                    0: sda_drive_low <= is_read ? 1'b0 : ~data_reg[7];
                    1: scl_drive_low <= 0;
                    2: begin
                        if (is_read) data_reg <= {data_reg[6:0], sda_sync[1]};
                    end
                    3: begin
                        scl_drive_low <= 1; phase <= 0;
                        if (!is_read) data_reg <= {data_reg[6:0], 1'b0};
                        if (bit_count == 3'd7) state <= ACK;
                        else bit_count <= bit_count + 1'b1;
                    end
                    default: ;
                endcase
                ACK: case (phase)
                    0: sda_drive_low <= is_read && !read_nack;
                    1: scl_drive_low <= 0;
                    2: if (!is_read) nack <= sda_sync[1];
                    3: begin
                        scl_drive_low <= 1; done <= 1; state <= IDLE; phase <= 0;
                        // Hold SDA until the following low-phase setup, to preserve hold time.
                    end
                    default: ;
                endcase
                STOP: case (phase)
                    0: sda_drive_low <= 1;
                    1: scl_drive_low <= 0;
                    3: sda_drive_low <= 0; // SDA rising while SCL high
                    5: begin active <= 0; done <= 1; state <= IDLE; phase <= 0; end
                    default: ;
                endcase
                default: begin
                    state <= IDLE; active <= 0; error <= 1; done <= 1;
                    sda_drive_low <= 0; scl_drive_low <= 0;
                end
            endcase
        end
    end
endmodule
