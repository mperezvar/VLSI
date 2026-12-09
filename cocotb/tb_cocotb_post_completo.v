`timescale 1ns/1ps

module tb_cocotb;

    reg clk = 0;
    reg resetn = 0;
    reg RXD = 1;

    wire TXD;
    wire LEDS;

    // Shared SPI bus
    wire spi_mosi;
    wire spi_miso;
    wire spi_clk;

    // Chip Select
    wire spi_cs_n;
    wire spi_cs_n_ram;

    // I2C resolved bus with ideal pull-ups and external open-drain slave.
    tri1 i2c_sda;
    tri1 i2c_scl;
    reg slave_sda_low = 0;
    reg slave_scl_low = 0;
    wire i2c_sda_drive_low, i2c_scl_drive_low;
    assign i2c_sda = i2c_sda_drive_low ? 1'b0 : 1'bz;
    assign i2c_scl = i2c_scl_drive_low ? 1'b0 : 1'bz;
    assign i2c_sda = slave_sda_low ? 1'b0 : 1'bz;
    assign i2c_scl = slave_scl_low ? 1'b0 : 1'bz;

    // ==================================================
    // SoC
    // ==================================================

    // Parameters are already fixed by synthesis.
    femto uut (
        .clk(clk),
        .resetn(resetn),

        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .spi_clk(spi_clk),

        .spi_cs_n(spi_cs_n),
        .spi_cs_n_ram(spi_cs_n_ram),

        .RXD(RXD),
        .TXD(TXD),
        .LEDS(LEDS),
        .i2c_sda_in(i2c_sda),
        .i2c_scl_in(i2c_scl),
        .i2c_sda_drive_low(i2c_sda_drive_low),
        .i2c_scl_drive_low(i2c_scl_drive_low)
    );

    // ==================================================
    // SPI Flash
    // ==================================================

    spiflash flash0 (
        .csb(spi_cs_n),
        .clk(spi_clk),
        .io0(spi_mosi),
        .io1(spi_miso),
        .io2(),
        .io3()
    );

    // ==================================================
    // SPI RAM
    // ==================================================

    spiram flashram0 (
        .CS(spi_cs_n_ram),
        .SCK(spi_clk),
        .SI(spi_mosi),
        .SO(spi_miso)
    );

    // ==================================================
    // Verification signals
    // ==================================================

    // These three buses are preserved with keep in the Yosys script.
    wire [31:0] debug_mem_address = uut.mem_address;
    wire [3:0] debug_mem_wmask = uut.mem_wmask;
    wire [31:0] debug_mem_wdata = uut.mem_wdata;

    wire resultado_valido =
        (|debug_mem_wmask) &&
        (debug_mem_address == 32'h00400008);

    wire [31:0] resultado = debug_mem_wdata;

    // ==================================================
    // Waveform generation
    // ==================================================

    reg [8*256-1:0] vcd_path;
    initial begin
        if (!$value$plusargs("vcd=%s", vcd_path))
            vcd_path = "cocotb_femto_post_completo.vcd";
        $dumpfile(vcd_path);
        // External ports and debug aliases only, to limit waveform size.
        $dumpvars(1, tb_cocotb);
        if ($test$plusargs("dump_all"))
            $dumpvars(0, uut);
    end

endmodule
