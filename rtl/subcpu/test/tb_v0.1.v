// tb_v0.1.v  版: 0.1  作成: 2026-12-06  ライセンス: MIT   ref_trace_v0.1.c と同じ書式でトレースを出す
`timescale 1ns/1ps
module tb;
  parameter PROG = "prog_v0.1.hex";
  parameter NCYC = 100;
  parameter PERIOD = 64;
  parameter PINS = "";
  parameter ROMLO = 65536;
  reg [7:0] pinv [0:1048575];
  integer pj;
  integer cyc = 0;
  reg clk = 0; always #5 clk = ~clk;
  reg ce = 0; reg [7:0] din = 8'hFF;
  wire [15:0] addr; wire [7:0] dout; wire rw, vma, lic, bs, ba, busy, unimpl;
  wire [15:0] upc, pc, x, y, u, s; wire [7:0] a, b, dp, cc;
  mc6809u #(.UCODE_FILE("../ucode_v0.1.hex"), .ENTRY_FILE("../entry_v0.1.hex"), .ROUTES_FILE("../routes_v0.1.hex")) dut (
    .clk(clk), .ce(ce), .din(din), .irq_n(pinv[cyc][0]), .firq_n(pinv[cyc][1]), .nmi_n(pinv[cyc][2]), .halt_n(pinv[cyc][3]), .reset_n(pinv[cyc][4]),
    .addr(addr), .dout(dout), .rw(rw), .vma(vma), .lic(lic), .bs(bs), .ba(ba), .busy(busy), .unimpl(unimpl),
    .o_upc(upc), .o_pc(pc), .o_x(x), .o_y(y), .o_u(u), .o_s(s), .o_a(a), .o_b(b), .o_dp(dp), .o_cc(cc));
  reg [7:0] mem [0:65535];
  integer i, k, maxbusy;
  initial begin
    for (pj = 0; pj < 1048576; pj = pj + 1) pinv[pj] = 8'h1F;
    if (PINS != "") $readmemh(PINS, pinv);
    cyc = 0;
    $readmemh(PROG, mem);
    maxbusy = 0;
    repeat (4) @(posedge clk);
    #1;
    for (i = 0; i < NCYC; i = i + 1) begin
      if (!rw && addr < ROMLO) mem[addr] = dout;
      din = rw ? mem[addr] : dout;
      cyc = i;
      ce = 1; @(posedge clk); #1 ce = 0;
      k = 1;
      while (busy && k < PERIOD) begin @(posedge clk); #1 k = k + 1; end
      if (busy) begin $display("ERROR: busy at cycle %0d", i); $finish; end
      if (k > maxbusy) maxbusy = k;
      $display("%04x %0d %02x %0d %0d %0d %0d %02x %02x %02x %02x %04x %04x %04x %04x %04x %04x", addr, rw, dout, vma, lic, ba, bs, a, b, dp, cc, x, y, u, s, pc, upc);
      repeat (PERIOD - k) @(posedge clk);
      #1;
    end
    $display("MAXBUSY %0d UNIMPL %0d", maxbusy, unimpl);
    $finish;
  end
endmodule
