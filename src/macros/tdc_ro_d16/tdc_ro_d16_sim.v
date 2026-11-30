// E6: functional simulation model of the RO D16 hard macro (NOT a timing model, simulation only).
// EN=1: OUT toggles every HALF_PS (default = pre-layout estimate 2*(16*53 ps + 40 ps) / 2); EN=0: OUT returns to 1
// (NAND output high -> non-inverting delay chain). Gate-level tests (GL_TEST) use a 10x slower ring, because the
// PDK functional cell models have a unit delay of 1 ns. Ports follow custom/tdc/ro/macro/verilog/tdc_ro_d16.v.
`timescale 1ns/1ps
module tdc_ro_d16 (input wire EN, output reg OUT, inout wire VDD, inout wire VSS);
`ifdef GL_TEST
  localparam real HALF_NS = 888.0 / 100.0;
`else
  localparam real HALF_NS = 888.0 / 1000.0;
`endif
  initial OUT = 1'b1;
  always begin
    @(posedge EN);
    while (EN === 1'b1) #(HALF_NS) OUT = (EN === 1'b1) ? ~OUT : 1'b1;
    #(HALF_NS) OUT = 1'b1;
  end
endmodule
