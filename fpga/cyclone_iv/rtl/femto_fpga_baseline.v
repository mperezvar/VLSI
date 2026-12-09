module femto_fpga_baseline (
    input wire clk,
    input wire resetn,

    input wire spi_miso,
    output wire spi_mosi,
    output wire spi_clk,
    output wire spi_cs_n,
    output wire spi_cs_n_ram,

    input wire uart_rx,
    output wire uart_tx,
    output wire led,

    input wire i2c_sda_in,
    input wire i2c_scl_in,
    output wire i2c_sda_drive_low,
    output wire i2c_scl_drive_low
);

    femto #(
        .CLK_FREQ(25000000),
        .UART_BAUD(115200),
        .I2C_FREQ(100000)
    ) soc (
        .clk(clk),
        .resetn(resetn),

        .spi_miso(spi_miso),
        .spi_mosi(spi_mosi),
        .spi_clk(spi_clk),
        .spi_cs_n(spi_cs_n),
        .spi_cs_n_ram(spi_cs_n_ram),

        .RXD(uart_rx),
        .TXD(uart_tx),
        .LEDS(led),

        .i2c_sda_in(i2c_sda_in),
        .i2c_scl_in(i2c_scl_in),
        .i2c_sda_drive_low(i2c_sda_drive_low),
        .i2c_scl_drive_low(i2c_scl_drive_low)
    );

endmodule
