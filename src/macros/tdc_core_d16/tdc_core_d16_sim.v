// E5: functional simulation model of the D16 TDC hard macro (NOT a timing model, simulation only).
// 16-stage non-inverting delay line from START (stage delay LSB_PS, default 53 ps = pre-layout tt), each tap sampled
// by its DFF on the rising edge of STOP: Q[i] <= START delayed by (i+1) stages.
// Port order/names follow custom/tdc/tdc_core/macro/d16/tdc_core_d16.v. VDD/VSS are ignored.
`timescale 1ns/1ps
module tdc_core_d16 #(parameter real LSB_PS = 53.0) (
  input wire START, input wire STOP,
  output reg Q0, Q1, Q2, Q3, Q4, Q5, Q6, Q7, Q8, Q9, Q10, Q11, Q12, Q13, Q14, Q15,
  inout wire VDD, inout wire VSS);
  wire [16:0] d;
  assign d[0] = START;
  genvar i;
  for (i = 0; i < 16; i = i + 1) begin : g
    assign #(LSB_PS / 1000.0) d[i + 1] = d[i];
  end
  initial {Q15, Q14, Q13, Q12, Q11, Q10, Q9, Q8, Q7, Q6, Q5, Q4, Q3, Q2, Q1, Q0} = 16'h0000;
  always @(posedge STOP) {Q15, Q14, Q13, Q12, Q11, Q10, Q9, Q8, Q7, Q6, Q5, Q4, Q3, Q2, Q1, Q0} <= d[16:1];
endmodule
