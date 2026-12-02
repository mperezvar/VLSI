`timescale 1ns/1ps
// Self-checking unit test using an ideal SPI mode-0 slave.
// Does not require the original Flash or RAM simulation models.
module tb_MappedSPI;
    reg clk = 0;
    always #5 clk = ~clk;
    reg reset = 0;
    reg chip_select_flash = 0, chip_select_ram = 0, rd = 0, wr = 0;
    reg [23:0] mem_addr = 0;
    reg [31:0] wdata = 0;
    wire [31:0] rdata;
    wire rbusy, wbusy, CLK, CS_N_FLASH, CS_N_RAM, MOSI;
    reg [31:0] reply = 32'h123456A7;
    integer nbits = 0;
    reg [63:0] received = 0;
    wire MISO = ((nbits >= 32) && (nbits < 64)) ? reply[63-nbits] : 1'b0;

    MappedSPI #(.FLASH_HALF_PERIOD(1), .RAM_HALF_PERIOD(5)) dut (
        .clk(clk), .reset(reset), .chip_select_flash(chip_select_flash),
        .chip_select_ram(chip_select_ram), .rd(rd), .wr(wr),
        .mem_addr(mem_addr), .wdata(wdata), .rdata(rdata),
        .rbusy(rbusy), .wbusy(wbusy), .CLK(CLK),
        .CS_N_FLASH(CS_N_FLASH), .CS_N_RAM(CS_N_RAM), .MOSI(MOSI), .MISO(MISO)
    );

    always @(posedge CLK) begin
        if (reset) begin
            if (CS_N_FLASH && CS_N_RAM) $fatal(1, "Clock with no slave selected");
            // Capture MOSI on rising SPI edge. Advance reply on falling edge.
            received = {received[62:0], MOSI};
        end
    end
    always @(negedge CLK) if (reset && (!CS_N_FLASH || !CS_N_RAM)) nbits = nbits + 1;
    always @(CS_N_FLASH or CS_N_RAM) begin
        if (reset && !CS_N_FLASH && !CS_N_RAM) $fatal(1, "Both slaves selected");
    end

    task transaction;
        input ram;
        input write_op;
        input [23:0] addr;
        input [31:0] payload;
        input [63:0] expected_stream;
        input [31:0] expected_data;
        begin
            @(posedge clk);
            nbits = 0; received = 0;
            chip_select_flash = !ram; chip_select_ram = ram;
            rd = !write_op; wr = write_op; mem_addr = addr; wdata = payload;
            @(posedge clk);
            if (rbusy !== !write_op || wbusy !== write_op)
                $fatal(1, "Wrong busy flags");
            if (CS_N_FLASH !== ram || CS_N_RAM !== !ram)
                $fatal(1, "Wrong chip select");
            // Change all live bus inputs while busy: the transaction must survive.
            rd = 0; wr = 0; chip_select_flash = 0; chip_select_ram = 0;
            mem_addr = 24'hffffff; wdata = 32'hdeadbeef;
            wait (!rbusy && !wbusy);
            @(posedge clk);
            if (nbits != 64) $fatal(1, "Expected 64 SPI clocks, got %0d", nbits);
            if (received !== expected_stream)
                $fatal(1, "SPI stream: got %h expected %h", received, expected_stream);
            if (!write_op && rdata !== expected_data)
                $fatal(1, "Read: got %h expected %h", rdata, expected_data);
            if (CS_N_FLASH !== 1'b1 || CS_N_RAM !== 1'b1 || CLK !== 1'b0)
                $fatal(1, "Wrong idle levels");
            $display("PASS RAM=%b WRITE=%b stream=%h data=%h", ram, write_op, received, rdata);
        end
    endtask

    initial begin
        repeat (3) @(posedge clk);
        reset = 1;
        transaction(0, 0, 24'h123454, 0, 64'h0312345400000000, 32'hA7563412);
        transaction(1, 0, 24'h010004, 0, 64'h0300000400000000, 32'h123456A7);
        transaction(1, 1, 24'h010008, 32'h11223344, 64'h0200000811223344, 0);
        // Verify that invalid Flash write and simultaneous selects stay idle.
        @(posedge clk); chip_select_flash=1; wr=1;
        repeat (3) @(posedge clk);
        if (rbusy || wbusy || !CS_N_FLASH || !CS_N_RAM) $fatal(1, "Flash write accepted");
        wr=0; rd=1; chip_select_ram=1;
        repeat (3) @(posedge clk);
        if (rbusy || wbusy || !CS_N_FLASH || !CS_N_RAM) $fatal(1, "Both selects accepted");
        rd=0; chip_select_flash=0; chip_select_ram=0;
        $display("All MappedSPI tests passed");
        $finish;
    end
    initial begin
        $dumpfile("MappedSPI.vcd");
        $dumpvars(0, tb_MappedSPI);
        #100000 $fatal(1, "Timeout");
    end
endmodule
