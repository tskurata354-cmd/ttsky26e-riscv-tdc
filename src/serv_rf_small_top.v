// Local RF integration study. No CSR/interrupt/MDU/compressed support.
`default_nettype none
module serv_rf_small_top #(parameter N=5, parameter LATCH=0, parameter BASE=1) (
 input wire clk,i_rst,i_timer_irq,
 output wire [31:0] o_ibus_adr,
 output wire o_ibus_cyc,
 input wire [31:0] i_ibus_rdt,
 input wire i_ibus_ack,
 output wire [31:0] o_dbus_adr,o_dbus_dat,
 output wire [3:0] o_dbus_sel,
 output wire o_dbus_we,o_dbus_cyc,
 input wire [31:0] i_dbus_rdt,
 input wire i_dbus_ack,
 input wire [31:0] i_ext_rd,
 input wire i_ext_ready,
 output reg o_rf_fault,
 // TDC probes (integration copy). Pairs: 0=P1 RF shift stage, 1=P2 phase[0] self-toggle (STOP pre-inverted),
 // 2=P3 ALU carry Q->D, 3=zero reference (P1 START on both inputs).
 output wire [3:0] o_probe_start,
 output wire [3:0] o_probe_stop
);
 wire rreq,wreq,ready,active;
 wire [4:0] rd,rs1,rs2;
 wire we;
 wire [3:0] wd,qa,qb;
 wire [31:0] raw_ia,raw_da,raw_dd;
 wire raw_ic,raw_dc,raw_dw;
 wire [3:0] raw_sel;
 wire [6:0] op=i_ibus_rdt[6:0];
 wire use_a=(op==7'h33)||(op==7'h13)||(op==7'h03)||(op==7'h23)||(op==7'h63)||(op==7'h67);
 wire use_b=(op==7'h33)||(op==7'h23)||(op==7'h63);
 wire use_d=(op==7'h33)||(op==7'h13)||(op==7'h03)||(op==7'h67)||(op==7'h6f)||(op==7'h37)||(op==7'h17);
 // Implemented numbers: x0 and x[BASE]..x[BASE+N-1]. BASE=1 is the original x1..xN map.
 function nok(input [4:0] r); nok=(r!=0)&&((r<BASE)||(r>BASE+N-1)); endfunction
 wire bad=(use_a && nok(i_ibus_rdt[19:15]))||(use_b && nok(i_ibus_rdt[24:20]))||(use_d && nok(i_ibus_rdt[11:7]))||(op==7'h73);
 reg db_done;
 wire data_accept=i_dbus_ack && raw_dc && !db_done && !o_rf_fault;
 always @(posedge clk)
   if(i_rst) db_done<=0;
   else if(!raw_dc) db_done<=0;
   else if(data_accept) db_done<=1;
 wire accept=i_ibus_ack && raw_ic && !o_rf_fault && !bad;
 always @(posedge clk)
   if(i_rst) o_rf_fault<=0;
   else if(raw_ic && i_ibus_ack && bad) o_rf_fault<=1;
 assign o_ibus_adr=raw_ia;
 assign o_ibus_cyc=raw_ic && !o_rf_fault;
 assign o_dbus_adr=raw_da;
 assign o_dbus_dat=raw_dd;
 assign o_dbus_sel=raw_sel;
 assign o_dbus_we=raw_dw;
 assign o_dbus_cyc=raw_dc && !db_done && !o_rf_fault;
 wire [1:0] alu_cy;
 wire p1_s, p1_t, p2_s, p2_t;
 wire p3_s, p3_t;   // v3: named tap buffers on the ALU carry Q (START) and D (STOP) nets for STA tracing
 tdc_probe_buf u_p3s (.a(alu_cy[0]), .x(p3_s));
 tdc_probe_buf u_p3t (.a(alu_cy[1]), .x(p3_t));
 assign o_probe_start = {p1_s, p3_s, p2_s, p1_s};
 assign o_probe_stop  = {p1_s, p3_t, p2_t, p1_t};
 serv_top #(.W(4),.WITH_CSR(0)) cpu (
 .o_alu_cy(alu_cy),
 .clk(clk),.i_rst(i_rst),.i_timer_irq(1'b0),
 .o_rf_active(active),.o_rf_rreq(rreq),.o_rf_wreq(wreq),.i_rf_ready(ready && !o_rf_fault),
 .o_wreg0(rd),.o_wreg1(),.o_wen0(we),.o_wen1(),.o_wdata0(wd),.o_wdata1(),
 .o_rreg0(rs1),.o_rreg1(rs2),.i_rdata0(qa),.i_rdata1(qb),
 .o_ibus_adr(raw_ia),.o_ibus_cyc(raw_ic),.i_ibus_rdt(i_ibus_rdt),.i_ibus_ack(accept),
 .o_dbus_adr(raw_da),.o_dbus_dat(raw_dd),.o_dbus_sel(raw_sel),.o_dbus_we(raw_dw),.o_dbus_cyc(raw_dc),
 .i_dbus_rdt(i_dbus_rdt),.i_dbus_ack(data_accept),
 .i_ext_rd(32'b0),.i_ext_ready(1'b0),.o_ext_rs1(),.o_ext_rs2(),.o_ext_funct3(),.o_mdu_valid());
 serv_small_rf #(.N(N),.LATCH(LATCH),.BASE(BASE)) rf (
 .p1_start(p1_s),.p1_stop(p1_t),.p2_start(p2_s),.p2_stop(p2_t),
 .clk(clk),.rst(i_rst),.rreq(rreq),.wreq(wreq),.active(active),.ready(ready),
 .rd(rd),.rs1(rs1),.rs2(rs2),.we(we),.wd(wd),.qa(qa),.qb(qb));
endmodule

module serv_small_rf #(parameter N=5,parameter LATCH=0,parameter BASE=1) (
 input wire clk,rst,rreq,wreq,active,
 output wire ready,
 input wire [4:0] rd,rs1,rs2,
 input wire we,
 input wire [3:0] wd,
 output wire [3:0] qa,qb,
 output wire p1_start,p1_stop,p2_start,p2_stop
);
 reg [2:0] phase;
 // P2: phase[0] toggles every clk while !rst. Its D net is exposed; STOP is inverted so both edges rise together.
 (* keep *) wire phase0_nxt;
 assign phase0_nxt = ~phase[0];
 assign p2_start = phase[0];
 wire p2_inv;
 tdc_probe_inv u_p2inv (.a(phase0_nxt), .y(p2_inv));    // explicit cell so ~~x is not collapsed
 tdc_p2_delay u_p2dly (.a(p2_inv), .x(p2_stop));         // v3: explicit delay so the P2 interval is several LSB
 reg pending;
 // The grant edge advances phase 7 -> 0 and starts CPU slice zero.
 assign ready=!rst && phase==7 && (wreq || (pending && !active));
 always @(posedge clk) begin
   phase<={phase[2:1]+phase[0], phase0_nxt};
   if(ready) pending<=0;
   else if(rreq || wreq) pending<=1;
   if(rst) begin phase<=0;pending<=0;end
 end
 wire [3:0] head [0:N];
 assign head[0]=0;
 genvar g,k;
 generate if(!LATCH) begin : rotate_rf
   for(g=1;g<=N;g=g+1) begin : bank
     reg [31:0] q;
     if (g == 1) begin : p1
       // P1: explicit delay element on bank1 q[4] -> q[0] (intended structure, not a PNR hold artifact)
       wire q4_dly;
       tdc_p1_delay u_dly (.a(q[4]), .x(q4_dly));
       assign p1_start = q[4];
       assign p1_stop  = q4_dly;
       always @(posedge clk)
         q<={(we && rd==BASE-1+g && !rst)?wd:q[3:0],q[31:5],q4_dly};
     end else begin : plain
       always @(posedge clk)
         q<={(we && rd==BASE-1+g && !rst)?wd:q[3:0],q[31:4]};
     end
     assign head[g]=q[3:0];
   end
 end else begin : latch_rf
   // Capture data while read slice is still old. Write that slice in the
   // following low phase, while CPU reads the next distinct nibble.
   reg [3:0] data_q;
   reg [4:0] addr_q;
   reg [2:0] slice_q;
   reg write_q;
   always @(posedge clk) begin
     data_q<=wd;addr_q<=rd;slice_q<=phase;
     write_q<=we && !rst;
     if(rst) write_q<=0;
   end
   for(g=1;g<=N;g=g+1) begin : bank
     reg [31:0] q;
     for(k=0;k<8;k=k+1) begin : nibble
       if(LATCH==1) begin : intentional_latch
         always @* begin
           if(!clk && write_q && !rst && addr_q==BASE-1+g && slice_q==k)
             q[k*4+:4]<=data_q;
         end
       end else begin : static_dff
         always @(posedge clk)
           if(write_q && !rst && addr_q==BASE-1+g && slice_q==k)
             q[k*4+:4]<=data_q;
       end
     end
     assign head[g]=(q >> (phase*4));
   end
 end endgenerate
 // Physical slot: 0 for x0 or an unimplemented number (read as zero), else 1..N.
 function [4:0] slot(input [4:0] r); slot=(r>=BASE && r<=BASE+N-1)?r-(BASE-1):5'd0; endfunction
 assign qa=head[slot(rs1)];
 assign qb=head[slot(rs2)];
endmodule
`default_nettype wire
