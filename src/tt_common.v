// Shared blocks for integration v2 (copied from build/integ_20261125/rtl/periph/tt_periph.v, unchanged).
`default_nettype none
module tdc_p1_delay (input wire a, output wire x);
`ifdef SKY130_CELLS
  (* keep *) sky130_fd_sc_hd__dlygate4sd3_1 u_dly (.A(a), .X(x));
`else
  assign x = a;
`endif
endmodule

module tdc_p2_delay (input wire a, output wire x);
`ifdef SKY130_CELLS
  (* keep *) sky130_fd_sc_hd__dlygate4sd1_1 u_dly (.A(a), .X(x));
`else
  assign x = a;
`endif
endmodule

module tdc_probe_buf (input wire a, output wire x);
`ifdef SKY130_CELLS
  (* keep *) sky130_fd_sc_hd__buf_1 u_buf (.A(a), .X(x));
`else
  assign x = a;
`endif
endmodule

// v5: driver of the TDC macro START/STOP pins (identical cell on both pins)
module tdc_pin_drv (input wire a, output wire x);
`ifdef SKY130_CELLS
  (* keep *) sky130_fd_sc_hd__clkbuf_4 u_buf (.A(a), .X(x));
`else
  assign x = a;
`endif
endmodule

module tdc_probe_inv (input wire a, output wire y);
`ifdef SKY130_CELLS
  (* keep *) sky130_fd_sc_hd__inv_1 u_inv (.A(a), .Y(y));
`else
  assign y = ~a;
`endif
endmodule

// v4 (E4 TB3): TDC source selector, one instance per side (START, STOP) with identical explicit cells, so that the
// START and STOP paths from a common source have the same cell sequence (P4 zero reference).
// p[psel] (mux4) -> {ext, fixed, probe, 0}[mode] (mux2 + mux4) -> ^pol (xor2) -> coarse delay bypass (mux2) -> y
// The coarse delay (dlygate4sd3 + dlygate4sd2) exists on both sides; only the START side drives `dly` from CTRL.
module tdc_src_sel (input wire [3:0] p, input wire [1:0] psel, input wire ext, input wire fa, input wire fb,
                    input wire [1:0] mode, input wire pol, input wire dly, output wire y);
`ifdef SKY130_CELLS
  wire pm, fm, mm, px, c0, c1, zero, one_nc;
  (* keep *) sky130_fd_sc_hd__mux4_1 u_mx0 (.A0(p[0]), .A1(p[1]), .A2(p[2]), .A3(p[3]), .S0(psel[0]), .S1(psel[1]), .X(pm));
  (* keep *) sky130_fd_sc_hd__mux2_1 u_mx1 (.A0(fa), .A1(fb), .S(psel[0]), .X(fm));
  (* keep *) sky130_fd_sc_hd__conb_1 u_tie (.HI(one_nc), .LO(zero));
  (* keep *) sky130_fd_sc_hd__mux4_1 u_mx2 (.A0(ext), .A1(fm), .A2(pm), .A3(zero), .S0(mode[0]), .S1(mode[1]), .X(mm));
  (* keep *) sky130_fd_sc_hd__xor2_1 u_mx3 (.A(mm), .B(pol), .X(px));
  (* keep *) sky130_fd_sc_hd__dlygate4sd3_1 u_cd0 (.A(px), .X(c0));
  (* keep *) sky130_fd_sc_hd__dlygate4sd2_1 u_cd1 (.A(c0), .X(c1));
  (* keep *) sky130_fd_sc_hd__mux2_1 u_mx4 (.A0(px), .A1(c1), .S(dly), .X(y));
`else
  wire [3:0] f4 = {1'b0, p[psel], psel[0] ? fb : fa, ext};   // index = mode: 0 ext, 1 fixed, 2 probe, 3 zero
  assign y = f4[mode] ^ pol;
`endif
endmodule

// v4 (E4 TB4): one kept buffer per uio_oe bit, so that the outputs driven from rst_n stay distinct nets (LVS pins).
module oe_bit (input wire en, output wire y);
`ifdef SKY130_CELLS
  (* keep *) sky130_fd_sc_hd__buf_2 u_buf (.A(en), .X(y));
`else
  assign y = en;
`endif
endmodule

// Fixed reference delay (MODE=01). In the real design this belongs inside the TDC macro (custom cells).
module tdc_fixed_delay #(parameter N = 4) (input wire a, output wire x);
`ifdef SKY130_CELLS
  wire [N:0] c;
  assign c[0] = a;
  genvar i;
  for (i = 0; i < N; i = i + 1) begin : g
    (* keep *) sky130_fd_sc_hd__buf_1 u_b (.A(c[i]), .X(c[i+1]));
  end
  assign x = c[N];
`else
  assign x = a;
`endif
endmodule

// ---------------------------------------------------------------- small blocks
module sync2 #(parameter W = 1, parameter [W-1:0] INIT = 0) (input wire clk, rst, input wire [W-1:0] d, output reg [W-1:0] q);
  reg [W-1:0] m;
  always @(posedge clk) if (rst) begin m <= INIT; q <= INIT; end else begin m <= d; q <= m; end
endmodule

module tdc_popcount16 (input wire [15:0] t, output wire [4:0] n);
  integer i; reg [4:0] s;
  always @* begin s = 5'd0; for (i = 0; i < 16; i = i + 1) s = s + {4'd0, t[i]}; end
  assign n = s;
endmodule

// TDC line placeholder. The real block is a hard macro (16 custom delay cells + 16 sampling DFFs clocked by STOP,
// LEF/GDS). This stub only keeps the digital interface alive for area/PNR: taps are a clk-domain shift of START.
// The macro area is reserved separately (placement obstruction) in PNR.
module tdc_line_stub (input wire clk, rst, start, stop_evt, output reg [15:0] taps);
  always @(posedge clk) if (rst) taps <= 16'd0; else if (stop_evt) taps <= {taps[14:0], start};
endmodule

module ifetch_s2lite #(parameter HALF = 1, parameter DUMMY = 0, parameter ABITS = 11) (
  input wire clk, rst, input wire cyc, input wire [31:0] adr, output reg ack, output reg [31:0] rdt,
  output reg cs_n, output reg sclk, output reg mosi, input wire miso);
  localparam IDLE = 2'd0, ADDR = 2'd1, DATA = 2'd2, DONE = 2'd3;
  reg [1:0] st; reg [ABITS-1:0] ash; reg [5:0] cnt; reg [7:0] div;
  wire tick = (div == HALF - 1);
  always @(posedge clk) begin
    ack <= 1'b0;
    if (rst) begin st <= IDLE; cs_n <= 1'b1; sclk <= 1'b0; mosi <= 1'b0; div <= 0; cnt <= 0; end
    else case (st)
      IDLE: if (cyc && !ack) begin
              st <= ADDR; cs_n <= 1'b0; ash <= {adr[ABITS:2], 1'b0}; mosi <= adr[ABITS+1]; cnt <= 0; div <= 0; sclk <= 1'b0;
            end
      ADDR, DATA: begin
              div <= tick ? 8'd0 : div + 8'd1;
              if (tick) begin
                sclk <= ~sclk;
                if (sclk) begin                       // falling edge: sample (DATA), then shift / count
                  if (st == DATA && cnt >= DUMMY) rdt <= {miso, rdt[31:1]};
                  cnt <= cnt + 6'd1;
                  if (st == ADDR) begin
                    mosi <= ash[ABITS-1]; ash <= {ash[ABITS-2:0], 1'b0};
                    if (cnt == ABITS - 1) begin st <= DATA; cnt <= 0; end
                  end else if (cnt == DUMMY + 31) st <= DONE;
                end
              end
            end
      DONE: begin cs_n <= 1'b1; sclk <= 1'b0; ack <= 1'b1; st <= IDLE; end
    endcase
  end
endmodule

// ---------------------------------------------------------------- v6: RO calibration blocks
// RO combiner: a stopped RO holds OUT = 1, so y = ~(a & b) toggles only with the running RO (only one EN at a time).
// One explicit kept NAND2 so both RO OUT pins see the same input-pin load.
module ro_nand2 (input wire a, input wire b, output wire y);
`ifdef SKY130_CELLS
  (* keep *) sky130_fd_sc_hd__nand2_1 u_mx5 (.A(a), .B(b), .Y(y));
`else
  assign y = ~(a & b);
`endif
endmodule

// Asynchronous ripple up-counter on the RO signal (stage i clocks on Q_N of stage i-1, D = own Q_N), async clear.
// It only runs while the RO is enabled; it is read after the RO has stopped (static value, no CDC while counting).
// dfrbp_1 CLK->Q_N (Liberty): tt 0.37-0.43 ns, ss 0.76-0.89 ns, ff 0.23-0.27 ns, so the first stage toggles well
// above the pre-layout D8 RO frequency in each corner. ovf: sticky, set when q wraps from all-ones to zero.
// Instance names (u_rff/u_rov/u_rbn) deliberately do NOT match RSZ_DONT_TOUCH_RX, so the resizer may buffer the
// reset/fanout nets (E6_a stopped with RSZ-3006 on the reset net when the flops were dont_touch).
module ro_ripple #(parameter N = 22) (input wire ck, input wire clr, output wire [N-1:0] q, output wire ovf);
`ifdef SKY130_CELLS
  wire [N:0] c; wire [N-1:0] qn; wire rb, hi, lo_nc, ovf_n;
  assign c[0] = ck;
  (* keep *) sky130_fd_sc_hd__inv_2 u_rbn (.A(clr), .Y(rb));
  (* keep *) sky130_fd_sc_hd__conb_1 u_tie (.HI(hi), .LO(lo_nc));
  genvar i;
  for (i = 0; i < N; i = i + 1) begin : g
    (* keep *) sky130_fd_sc_hd__dfrbp_1 u_rff (.D(qn[i]), .CLK(c[i]), .RESET_B(rb), .Q(q[i]), .Q_N(qn[i]));
    assign c[i + 1] = qn[i];
  end
  (* keep *) sky130_fd_sc_hd__dfrbp_1 u_rov (.D(hi), .CLK(c[N]), .RESET_B(rb), .Q(ovf), .Q_N(ovf_n));
`else
  reg [N-1:0] r; reg o;
  always @(posedge ck or posedge clr) if (clr) r <= {N{1'b0}}; else r <= r + 1'b1;
  always @(negedge r[N-1] or posedge clr) if (clr) o <= 1'b0; else o <= 1'b1;
  assign q = r; assign ovf = o;
`endif
endmodule
`default_nettype wire
