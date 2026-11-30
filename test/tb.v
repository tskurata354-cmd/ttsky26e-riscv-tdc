`default_nettype none
`timescale 1ns / 1ps

/* Testbench for tt_um_tskurata354_serv4_tdc (cocotb drives clk/rst_n/ui_in; see test.py).
   An SPI NOR flash model (READ 0x03) is wired to the QSPI Pmod pins and preloaded with a3_x0.flash.hex
   (program: writes 0x00A5 to CPU_OUT). The TDC hard macro is simulated by its functional model.
*/
module tb ();

  initial begin
    $dumpfile("tb.fst");
    $dumpvars(0, tb);
    #1;
  end

  reg clk;
  reg rst_n;
  reg ena;
  reg [7:0] ui_in;
  wire [7:0] uio_in;
  wire [7:0] uo_out;
  wire [7:0] uio_out;
  wire [7:0] uio_oe;
`ifdef GL_TEST
  wire VPWR = 1'b1;
  wire VGND = 1'b0;
`endif

  tt_um_tskurata354_serv4_tdc user_project (
`ifdef GL_TEST
      .VPWR(VPWR),
      .VGND(VGND),
`endif
      .ui_in  (ui_in),
      .uo_out (uo_out),
      .uio_in (uio_in),
      .uio_out(uio_out),
      .uio_oe (uio_oe),
      .ena    (ena),
      .clk    (clk),
      .rst_n  (rst_n)
  );

  // QSPI Pmod: uio[0] CS#, uio[1] MOSI, uio[2] MISO (input), uio[3] SCK
  wire miso;
  spi_nor_beh #(.BYTES(16384)) flash (.cs_n(uio_out[0]), .sclk(uio_out[3]), .mosi(uio_out[1]), .miso(miso));
  assign uio_in = {5'b00000, miso, 2'b00};
  initial flash.load("a3_x0.flash.hex");

endmodule
