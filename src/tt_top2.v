// tt_um_tskurata354_serv4_tdc (integration v6, 2026-11-29): SERV4 RF4 + TDC (D16 hard macro) + calibration ring
// oscillators (RO D8 / RO D16 hard macros, shared 22-bit ripple counter), TT 1x2, Pmod-safe IO.
// v6 vs v5: only additions (RO block, MMIO 0x18/0x24, uo_out ADDR 4/5, STATUS bit5). TDC/CPU/flash paths unchanged.
`default_nettype none

// S2-flash: real SPI NOR compatible single-bit READ (0x03), SPI mode 0, no dummy cycles.
// fetch = CS#=L, 8-bit cmd, 24-bit byte address {FLASH_BASE[23:ABITS+2], pc[ABITS+1:2], 2'b00}, 32 data bits
// (first byte -> rdt[7:0], each byte MSB first), CS#=H. MOSI changes after SCLK falling, MISO sampled on SCLK rising.
// SCLK = clk/(2*HALF). CS# high time >= 2 clk before every new command.
// SEQ=1: if the next fetch is pc+4, CS# stays low with SCLK stopped and only 32 more data bits are clocked.
module ifetch_s2flash #(parameter HALF = 1, parameter ABITS = 11, parameter SEQ = 0, parameter [23:0] FLASH_BASE = 24'd0) (
  input wire clk, rst, input wire cyc, input wire [31:0] adr, output reg ack, output reg [31:0] rdt,
  output reg cs_n, output reg sclk, output reg mosi, input wire miso);
  localparam IDLE = 3'd0, CSH = 3'd1, CMD = 3'd2, DATA = 3'd3, DONE = 3'd4;
  reg [2:0] st; reg [30:0] osh; reg [4:0] cnt; reg [1:0] hold; reg [6:0] bsh;
  reg [ABITS-1:0] nxt; reg open;
  wire [23:0] badr = {FLASH_BASE[23:ABITS+2], adr[ABITS+1:2], 2'b00};
  wire [31:0] cmd = {8'h03, badr};
  wire tick;
  generate if (HALF == 1) begin : g_nodiv
    assign tick = 1'b1;
  end else begin : g_div
    reg [7:0] div;
    always @(posedge clk) div <= (rst || st == IDLE || st == CSH || tick) ? 8'd0 : div + 8'd1;
    assign tick = (div == HALF - 1);
  end endgenerate
  always @(posedge clk) begin
    ack <= 1'b0;
    if (rst) begin st <= IDLE; cs_n <= 1'b1; sclk <= 1'b0; mosi <= 1'b0; cnt <= 0; hold <= 0; open <= 1'b0; end
    else case (st)
      IDLE: if (cyc && !ack) begin
              cnt <= 0; sclk <= 1'b0;
              if (SEQ != 0 && open && adr[ABITS+1:2] == nxt) st <= DATA;
              else begin st <= CSH; cs_n <= 1'b1; hold <= 2'd1; end
            end
      CSH:  if (hold != 0) hold <= hold - 2'd1;
            else begin st <= CMD; cs_n <= 1'b0; mosi <= cmd[31]; osh <= cmd[30:0]; end
      CMD, DATA: if (tick) begin
              sclk <= ~sclk;
              if (!sclk) begin                                  // rising: sample
                if (st == DATA) begin
                  bsh <= {bsh[5:0], miso};
                  if (cnt[2:0] == 3'd7) rdt <= {bsh, miso, rdt[31:8]};
                end
              end else begin                                    // falling: shift / count
                cnt <= cnt + 5'd1;
                if (st == CMD) begin
                  mosi <= osh[30]; osh <= {osh[29:0], 1'b0};
                  if (cnt == 5'd31) st <= DATA;
                end else if (cnt == 5'd31) st <= DONE;
              end
            end
      DONE: begin
              ack <= 1'b1; st <= IDLE; nxt <= adr[ABITS+1:2] + 1'b1;
              if (SEQ != 0) open <= 1'b1; else cs_n <= 1'b1;
            end
      default: st <= IDLE;
    endcase
  end
endmodule

// TDC tap placeholder for R4: the 16 sampled taps live in the hard macro (its own DFFs, held until re-arm).
// Here 16 kept buffers stand in for the macro outputs so that the encoder/readout are not optimised away.
module tdc_taps_placeholder (input wire start, output wire [15:0] taps);
  // v3: 2-level buffer tree (fanout 4) instead of 16 loads on START (E2 fanout violation); the macro replaces this.
  // A chain was tried first and rejected: it created an artificial 16-stage START->uo_out combinational path.
  wire [3:0] l1;
  genvar i;
  for (i = 0; i < 4; i = i + 1) begin : g1
`ifdef SKY130_CELLS
    (* keep *) sky130_fd_sc_hd__buf_1 u_t (.A(start), .X(l1[i]));
`else
    assign l1[i] = start;
`endif
  end
  for (i = 0; i < 16; i = i + 1) begin : g
`ifdef SKY130_CELLS
    (* keep *) sky130_fd_sc_hd__buf_1 u_t (.A(l1[i/4]), .X(taps[i]));
`else
    assign taps[i] = l1[i/4];
`endif
  end
endmodule

module tie_bit #(parameter V = 0) (output wire y);
`ifdef SKY130_CELLS
  wire hi, lo;
  (* keep *) sky130_fd_sc_hd__conb_1 u_tie (.HI(hi), .LO(lo));
  assign y = V ? hi : lo;
`else
  assign y = V;
`endif
endmodule

// INSN_SRC: 0 = ROM64 (ifetch_rom, generated), 1 = S2-lite, 2 = S2-flash.
// Area-study switches: RLATCH (1 = latch RAW/ENC at done; 0 = R1, read taps/popcount live from the macro),
// RDFULL (1 = 32-bit MMIO read mux with RAW/INPUTS; 0 = R2, 8-bit STATUS/ENC only),
// STUB (1 = clk-domain shift-register stub; 0 = R4, macro-output placeholder buffers).
module tt_um_tskurata354_serv4_tdc #(parameter INSN_SRC = 2, parameter HALF = 1, parameter DUMMY = 0,
    parameter ABITS = 11, parameter SEQ = 0, parameter RLATCH = 0, parameter RDFULL = 0, parameter STUB = 0,
    parameter OE_RST = 1, parameter TDC_HARD = 1) (
  input  wire [7:0] ui_in, output wire [7:0] uo_out,
  input  wire [7:0] uio_in, output wire [7:0] uio_out, output wire [7:0] uio_oe,
  input  wire ena, input wire clk, input wire rst_n);

  wire rst;
  sync2 #(.W(1), .INIT(1'b1)) u_rst (.clk(clk), .rst(1'b0), .d(~rst_n), .q(rst));
  wire [2:0] ctl_s;   // {ARM, MODE[1], MODE[0]}  (ui_in[7:5]); START/STOP_ext and ADDR are not synchronised
  sync2 #(.W(3)) u_ctl (.clk(clk), .rst(rst), .d(ui_in[7:5]), .q(ctl_s));
  wire [1:0] mode = ctl_s[1:0];
  wire [2:0] addr = ui_in[4:2];

  // CPU (always runs after reset; MAN removed)
  wire [31:0] ia, irdt, da, dd; wire ic, iack, dc, dwe; wire [3:0] dsel; wire fault;
  wire [3:0] pst, ptp;
  reg [31:0] drdt;
  serv_rf_small_top #(.N(4), .LATCH(0), .BASE(10)) cpu (
    .clk(clk), .i_rst(rst), .i_timer_irq(1'b0),
    .o_ibus_adr(ia), .o_ibus_cyc(ic), .i_ibus_rdt(irdt), .i_ibus_ack(iack),
    .o_dbus_adr(da), .o_dbus_dat(dd), .o_dbus_sel(dsel), .o_dbus_we(dwe), .o_dbus_cyc(dc),
    .i_dbus_rdt(drdt), .i_dbus_ack(dc), .i_ext_rd(32'b0), .i_ext_ready(1'b0), .o_rf_fault(fault),
    .o_probe_start(pst), .o_probe_stop(ptp));

  wire f_cs_n, f_sclk, f_mosi;
  wire f_miso = uio_in[2];
  generate
    if (INSN_SRC == 0) begin : g_rom
      ifetch_rom u_if (.adr(ia), .rdt(irdt));
      assign iack = ic;
      assign f_cs_n = 1'b1; assign f_sclk = 1'b0; assign f_mosi = 1'b0;
    end else if (INSN_SRC == 1) begin : g_s2lite
      ifetch_s2lite #(.HALF(HALF), .DUMMY(DUMMY), .ABITS(ABITS)) u_if (.clk(clk), .rst(rst), .cyc(ic), .adr(ia), .ack(iack),
        .rdt(irdt), .cs_n(f_cs_n), .sclk(f_sclk), .mosi(f_mosi), .miso(f_miso));
    end else begin : g_s2flash
      ifetch_s2flash #(.HALF(HALF), .ABITS(ABITS), .SEQ(SEQ)) u_if (.clk(clk), .rst(rst), .cyc(ic), .adr(ia), .ack(iack),
        .rdt(irdt), .cs_n(f_cs_n), .sclk(f_sclk), .mosi(f_mosi), .miso(f_miso));
    end
  endgenerate

  // MMIO: 0x1C CPU_OUT (W, 16 bit), 0x20 CTRL (W: [0] arm pulse, [2:1] PSEL, [3] pol START, [4] pol STOP,
  //       [5] v4: START coarse delay ON), 0x04 STATUS (R), 0x0C ENC (R); RDFULL adds 0x08 RAW and 0x14 INPUTS.
  wire mmio = (da[31:7] == 25'd0);
  wire wr = dc && dwe && mmio;
  reg [15:0] cpu_out; reg [4:0] ctrl;
  wire arm_wr = wr && da[6:2] == 5'h08 && dd[0];
  always @(posedge clk) begin
    if (rst) begin cpu_out <= 16'd0; ctrl <= 5'd0; end       // safe reset: PSEL=0, no inversion, no delay, TDC idle
    else if (wr) begin
      if (da[6:2] == 5'h07) cpu_out <= dd[15:0];
      if (da[6:2] == 5'h08) ctrl <= dd[5:1];
    end
  end
  wire [1:0] psel = ctrl[1:0]; wire pol_s = ctrl[2], pol_t = ctrl[3], cdly = ctrl[4];

  // TDC control
  reg arm_d; always @(posedge clk) arm_d <= rst ? 1'b0 : ctl_s[2];
  wire arm_req = (ctl_s[2] & ~arm_d) | arm_wr;
  reg launch; always @(posedge clk) if (rst) launch <= 1'b0; else if (arm_req && mode == 2'b01) launch <= ~launch;
  wire fx_s, fx_l;
  tdc_fixed_delay #(.N(4))  u_fs (.a(launch), .x(fx_s));
  tdc_fixed_delay #(.N(12)) u_fl (.a(launch), .x(fx_l));
  // v4: symmetric START/STOP source selection (same function as v3: MODE 00 ext, 01 launch vs fixed[psel[0]],
  //     10 CPU probe pair [psel], 11 zero; then polarity). START adds the switchable coarse delay (CTRL[5]).
  wire tdc_start_m, tdc_stop_m, k_nodly;
  tie_bit #(0) t13 (k_nodly);
  tdc_src_sel u_ssel (.p(pst), .psel(psel), .ext(ui_in[0]), .fa(launch), .fb(launch), .mode(mode), .pol(pol_s),
                      .dly(cdly), .y(tdc_start_m));
  tdc_src_sel u_tsel (.p(ptp), .psel(psel), .ext(ui_in[1]), .fa(fx_s), .fb(fx_l), .mode(mode), .pol(pol_t),
                      .dly(k_nodly), .y(tdc_stop_m));
  // v3: named stand-ins for the macro START/STOP input pins (STA measurement points for P1-P4)
  wire tdc_start, tdc_stop;
  // v5: same driver cell on both macro pins (STOP fans out to 16 DFF clocks inside the macro)
  tdc_pin_drv u_mstart (.a(tdc_start_m), .x(tdc_start));
  tdc_pin_drv u_mstop  (.a(tdc_stop_m),  .x(tdc_stop));
  wire stop_s; reg stop_q;
  sync2 #(.W(1)) u_stop (.clk(clk), .rst(rst), .d(tdc_stop), .q(stop_s));
  always @(posedge clk) stop_q <= rst ? 1'b0 : stop_s;
  reg armed, done;
  wire stop_evt = armed & stop_s & ~stop_q;
  wire [15:0] taps; wire [4:0] cnt;
  // three independent generate blocks (no else-if chain), so the macro instance name is exactly g_mac.u_tdc
  generate if (STUB) begin : g_stub
    tdc_line_stub u_line (.clk(clk), .rst(rst), .start(tdc_start), .stop_evt(stop_evt), .taps(taps));
  end endgenerate
  generate if (!STUB && TDC_HARD) begin : g_mac
    // v5: D16 hard macro (16 custom delay cells + 16 dfxtp sampled by STOP). VDD/VSS are connected by the PDN
    // (PDN_MACRO_CONNECTIONS); they are intentionally left unconnected in RTL.
    tdc_core_d16 u_tdc (.START(tdc_start), .STOP(tdc_stop),
      .Q0(taps[0]), .Q1(taps[1]), .Q2(taps[2]), .Q3(taps[3]), .Q4(taps[4]), .Q5(taps[5]), .Q6(taps[6]), .Q7(taps[7]),
      .Q8(taps[8]), .Q9(taps[9]), .Q10(taps[10]), .Q11(taps[11]), .Q12(taps[12]), .Q13(taps[13]), .Q14(taps[14]),
      .Q15(taps[15]));
  end endgenerate
  generate if (!STUB && !TDC_HARD) begin : g_ph
    tdc_taps_placeholder u_line (.start(tdc_start), .taps(taps));
  end endgenerate
  tdc_popcount16 u_pc (.t(taps), .n(cnt));
  reg evt_q; always @(posedge clk) evt_q <= rst ? 1'b0 : stop_evt;
  always @(posedge clk) begin
    if (rst) begin armed <= 1'b0; done <= 1'b0; end
    else begin
      if (arm_req) begin armed <= 1'b1; done <= 1'b0; end
      else if (stop_evt) armed <= 1'b0;
      if (evt_q) done <= 1'b1;
    end
  end
  wire [15:0] raw; wire [4:0] enc; wire ovf;
  generate if (RLATCH) begin : g_latch
    reg [15:0] raw_q; reg [4:0] enc_q; reg ovf_q;
    always @(posedge clk) if (rst) begin raw_q <= 0; enc_q <= 0; ovf_q <= 0; end
      else if (evt_q) begin raw_q <= taps; enc_q <= cnt; ovf_q <= &taps; end
    assign raw = raw_q; assign enc = enc_q; assign ovf = ovf_q;
  end else begin : g_live
    assign raw = taps; assign enc = cnt; assign ovf = &taps;   // R1: macro DFFs hold the sample until re-arm
  end endgenerate
  // ---------------------------------------------------------------- v6: RO calibration block
  // Trigger: (a) MODE=11 + ARM rising edge (no CPU needed): ui_in[0] = RO select (0 D8, 1 D16),
  //              ui_in[1] = window (0: 2^8 clk, read CNT[15:0]; 1: 2^12 clk, read CNT[19:4]);
  // (plan B, area: no CPU access to the RO block; the CPU path 0x24/0x18 of E6_d was removed.)
  // Sequence: CLR (counter async reset, RO off) -> RUN (exactly 2^W clk with the selected EN=1) -> SETTLE -> done.
  // The count is only read after the RO has stopped (static), so no CDC is needed while counting.
  wire [1:0] rsel_s;
  sync2 #(.W(2)) u_rsel (.clk(clk), .rst(rst), .d(ui_in[1:0]), .q(rsel_s));
  wire ro_go_ext = ctl_s[2] & ~arm_d & (mode == 2'b11);
  localparam R_IDLE = 2'd0, R_CLR = 2'd1, R_RUN = 2'd2, R_SET = 2'd3;
  reg [1:0] ro_st; reg ro_sel, ro_sh, ro_done, ro_en8, ro_en16, ro_clr; reg [11:0] ro_t;
  wire [11:0] ro_last = ro_sh ? 12'd4095 : 12'd255;
  always @(posedge clk) begin
    if (rst) begin
      ro_st <= R_IDLE; ro_sel <= 1'b0; ro_sh <= 1'b0; ro_done <= 1'b0;
      ro_en8 <= 1'b0; ro_en16 <= 1'b0; ro_clr <= 1'b1; ro_t <= 12'd0;
    end else case (ro_st)
      R_IDLE: if (ro_go_ext) begin
                ro_st <= R_CLR; ro_done <= 1'b0; ro_clr <= 1'b1; ro_t <= 12'd0;
                ro_sel <= rsel_s[0]; ro_sh <= rsel_s[1];
              end
      R_CLR:  begin
                ro_t <= ro_t + 12'd1;
                if (ro_t == 12'd3) ro_clr <= 1'b0;                     // release the counter reset (RO still off)
                if (ro_t == 12'd7) begin ro_st <= R_RUN; ro_t <= 12'd0; ro_en8 <= ~ro_sel; ro_en16 <= ro_sel; end
              end
      R_RUN:  begin
                ro_t <= ro_t + 12'd1;
                if (ro_t == ro_last) begin ro_st <= R_SET; ro_t <= 12'd0; ro_en8 <= 1'b0; ro_en16 <= 1'b0; end
              end
      default: begin                                                 // R_SET: RO stopped, ripple counter settles
                ro_t <= ro_t + 12'd1;
                if (ro_t == 12'd7) begin ro_st <= R_IDLE; ro_done <= 1'b1; end
              end
    endcase
  end
  wire ro_busy = (ro_st != R_IDLE);
  // Hard macros (instance names u_ro8 / u_ro16 are referenced by src/config.json MACROS and PDN_MACRO_CONNECTIONS).
  // A stopped RO holds OUT = 1 (NAND output high -> non-inverting chain), so a NAND2 passes only the running RO.
  wire ro8_o, ro16_o, ro_mix; wire [19:0] ro_cnt; wire ro_ovf;
  tdc_ro_d8  u_ro8  (.EN(ro_en8),  .OUT(ro8_o));
  tdc_ro_d16 u_ro16 (.EN(ro_en16), .OUT(ro16_o));
  ro_nand2 u_rmx (.a(ro8_o), .b(ro16_o), .y(ro_mix));
  ro_ripple #(.N(20)) u_rc (.ck(ro_mix), .clr(ro_clr), .q(ro_cnt), .ovf(ro_ovf));
  wire [15:0] ro_rd = ro_sh ? ro_cnt[19:4] : ro_cnt[15:0];

  wire [7:0] status = {mode, ro_done, fault, armed, ovf, done & ~ovf, done};

  always @* begin
    drdt = 32'd0;
    if (mmio) case (da[6:2])
      5'h01: drdt[7:0] = status;
      5'h03: drdt[4:0] = enc;
      5'h02: if (RDFULL) drdt[15:0] = raw;
      5'h05: if (RDFULL) drdt[7:0] = ui_in;
      default: ;
    endcase
  end

  reg [7:0] rd;
  always @* case (addr)
    3'd0: rd = status;  3'd1: rd = raw[7:0];   3'd2: rd = raw[15:8];  3'd3: rd = {3'd0, enc};
    3'd4: rd = ro_rd[7:0]; 3'd5: rd = ro_rd[15:8]; 3'd6: rd = cpu_out[7:0]; default: rd = cpu_out[15:8];
  endcase
  assign uo_out = rd;
  // uio: [0] CS# out, [1] MOSI/SD0 out, [2] MISO/SD1 in, [3] SCK out, [5:4] SD2/SD3 (WP#/HOLD#) driven High,
  //      [7:6] PSRAM CS# driven High.
  // Constant outputs: one tie cell per bit, so that ports are never merged onto one net (LVS pin matching).
  wire [12:0] k;   // {uio_out[7:4]=1, uio_out[2]=0, uio_oe[7:3]=1, uio_oe[2]=0, uio_oe[1:0]=1} (13 bits)
  tie_bit #(1) t0 (k[0]);  tie_bit #(1) t1 (k[1]);  tie_bit #(1) t2 (k[2]);  tie_bit #(1) t3 (k[3]);
  tie_bit #(0) t4 (k[4]);
  tie_bit #(0) t10 (k[10]);
  assign uio_out = {k[3:0], f_sclk, k[4], f_mosi, f_cs_n};
  // v4 TB4 (OE_RST=1): uio_oe = rst_n ? 8'hFB : 8'h00 (all uio are inputs while rst_n is low, no clock needed).
  // OE_RST=0 keeps the v3 constant 8'hFB.
  genvar ob;
  generate if (OE_RST) begin : g_oe_rst
    for (ob = 0; ob < 8; ob = ob + 1) begin : g_b
      if (ob == 2) begin : g_in
        assign uio_oe[ob] = k[10];
      end else begin : g_out
        oe_bit u_oe (.en(rst_n), .y(uio_oe[ob]));
      end
    end
  end else begin : g_oe_const
    tie_bit #(1) t5 (k[5]);  tie_bit #(1) t6 (k[6]);  tie_bit #(1) t7 (k[7]);  tie_bit #(1) t8 (k[8]);  tie_bit #(1) t9 (k[9]);
    tie_bit #(1) t11 (k[11]); tie_bit #(1) t12 (k[12]);
    assign uio_oe  = {k[9:5], k[10], k[12:11]};
  end endgenerate
  wire _unused = &{ena, uio_in[7:3], uio_in[1:0], dsel, ro_busy, ro_ovf, 1'b0};
endmodule
`default_nettype wire
