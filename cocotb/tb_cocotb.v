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

    // ==================================================
    // SoC
    // ==================================================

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
        .LEDS(LEDS)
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

    wire resultado_valido =
        uut.wr &&
        (uut.mem_address == 32'h00400008);

    wire [31:0] resultado = uut.mem_wdata;

    // ==================================================
    // Waveform generation
    // ==================================================

    initial begin
        $dumpfile("cocotb_femto.vcd");
        $dumpvars(0, tb_cocotb);
    end

endmodule