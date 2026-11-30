// Behavioural SPI NOR model (simulation only), mode 0, single-bit READ 0x03 only.
// - MOSI sampled on SCLK rising; MISO driven TV ns after SCLK falling (TV is an ASSUMPTION: the W25Q128JV
//   datasheet was not available, so tV/tCLQV and the max READ SCLK are unverified).
// - Continuous read: the byte address auto-increments while CS# stays low; SCLK may stop (held low) at any time.
// - CS# rising resets the command state; CS# low time / high time violations are only flagged (tSHSL_NS, assumption).
// - Memory: byte array loaded from a mkflash.py image (.flash.hex, one byte per line). Other commands are ignored.
`timescale 1ns/1ps
module spi_nor_beh #(parameter BYTES = 16384, parameter real TV = 8.0, parameter real TSHSL_NS = 50.0) (
  input wire cs_n, input wire sclk, input wire mosi, output reg miso);
  reg [7:0] mem [0:BYTES-1];
  integer i, nbit; reg [7:0] cmd; reg [23:0] adr; reg [7:0] cur; integer bi; reg rd;
  real t_rise_cs;
  initial begin for (i = 0; i < BYTES; i = i + 1) mem[i] = 8'hff; miso = 1'bz; nbit = 0; rd = 0; t_rise_cs = -1.0e9; end
  task load(input [1023:0] f); $readmemh(f, mem); endtask
  always @(posedge cs_n) begin nbit = 0; rd = 0; miso <= #(TV) 1'bz; t_rise_cs = $realtime; end
  always @(negedge cs_n) begin
    nbit = 0; rd = 0;
    if ($realtime - t_rise_cs < TSHSL_NS && t_rise_cs > 0) $display("FLASH_WARN tSHSL %0.1f ns < %0.1f", $realtime - t_rise_cs, TSHSL_NS);
  end
  always @(posedge sclk) if (!cs_n && !rd) begin
    if (nbit < 8) cmd = {cmd[6:0], mosi};
    else adr = {adr[22:0], mosi};
    nbit = nbit + 1;
  end
  always @(negedge sclk) if (!cs_n) begin
    if (!rd && nbit == 32) begin
      if (cmd == 8'h03) begin rd = 1; cur = mem[adr % BYTES]; bi = 7; miso <= #(TV) cur[7]; end
    end else if (rd) begin
      bi = bi - 1;
      if (bi < 0) begin adr = adr + 1; cur = mem[adr % BYTES]; bi = 7; end
      miso <= #(TV) cur[bi];
    end
  end
endmodule
