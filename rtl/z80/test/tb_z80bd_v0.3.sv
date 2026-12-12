// tb_z80bd_v0.3.sv  版: 0.3（v0.1 から: ボード v0.3 用。zclk を clk と別の周期 +ZPS=<ps>（既定 18518）で動かし、乗り換えを確かめる。待ち時間を延長）  作成: 2026-12-12  ライセンス: MIT
// fm11_z80bd v0.3 の単体試験。6809 の役をタスクで行う:
//   1. 窓で Z80 のプログラムを 64KB メモリへ書く  2. メールボックス m2s[0] に $41  3. RUN
//   4. Z80: コンソールへ "OK"、m2s[0]+1 を $8000 へ書いて読み戻し、s2m[0] へ、ドアベル、HALT
//   5. 6809: irq_o を待つ → s2m[0] == $42、窓で $8000 を読む == $42、ACK で irq_o が落ちる
`timescale 1ns/1ps
module tb;
    logic clk = 0, rst_n = 0;
    always #9.259 clk = ~clk;                       // 54 MHz
    logic zclk = 0; int zps = 18518;
    initial begin if (!$value$plusargs("ZPS=%d", zps)) zps = 18518; $display("zclk period %0d ps", zps); forever begin #(zps/2000.0) zclk = ~zclk; end end
    logic [3:0] m_a = 0; logic m_we = 0, m_re = 0; logic [7:0] m_wd = 0; wire [7:0] m_rd; wire irq_o;
    wire mem_req, mem_we; wire [15:0] mem_a; wire [7:0] mem_wd; logic mem_ack = 0; logic [7:0] mem_rd = 0;
    wire con_we; wire [7:0] con_d; wire z_halt; wire [15:0] z_pc;
    fm11_z80bd #(.CLKDIV(7)) dut (.*);

    // ボード内メモリ 64KB（応答は要求から 4 クロック後、1 クロック）
    logic [7:0] mem [65536]; int lat = 0;
    always_ff @(posedge clk) begin
        mem_ack <= 0;
        if (mem_req && !mem_ack) begin
            if (lat == 3) begin
                lat <= 0; mem_ack <= 1;
                if (mem_we) mem[mem_a] <= mem_wd; else mem_rd <= mem[mem_a];
            end else lat <= lat + 1;
        end
    end
    string con = "";
    always_ff @(posedge zclk) if (con_we) con = {con, string'(con_d)};

    int errs = 0;
    task automatic wr(input [3:0] a, input [7:0] d); @(negedge clk); m_a = a; m_wd = d; m_we = 1; @(negedge clk); m_we = 0; endtask
    task automatic rd(input [3:0] a, output [7:0] d); @(negedge clk); m_a = a; #1 d = m_rd; m_re = 1; @(negedge clk); m_re = 0; endtask
    task automatic wwait(); logic [7:0] s; do rd(4'h1, s); while (s[4]); endtask   // 窓が空くまで
    task automatic chk(input string n, input [7:0] got, input [7:0] exp);
        if (got !== exp) begin $display("NG  %s: got %02x exp %02x", n, got, exp); errs++; end
        else $display("OK  %s = %02x", n, got);
    endtask

    byte prog [] = '{8'h31,8'h00,8'h00, 8'h3E,8'h4F, 8'hD3,8'h0E, 8'h3E,8'h4B, 8'hD3,8'h0E, 8'hDB,8'h04, 8'h3C,
                     8'h32,8'h00,8'h80, 8'h3A,8'h00,8'h80, 8'hD3,8'h08, 8'hD3,8'h01, 8'h76};
    logic [7:0] v;
    initial begin
        for (int i = 0; i < 65536; i++) mem[i] = 8'hFF;
        repeat (10) @(posedge clk); rst_n = 1; repeat (10) @(posedge clk);
        rd(4'h2, v); chk("ID", v, 8'h01);
        wr(4'h3, 8'h00); wr(4'h4, 8'h00);
        foreach (prog[i]) begin wwait(); wr(4'h5, prog[i]); end
        wwait();
        wr(4'h3, 8'h00); wr(4'h4, 8'h00); wwait();                 // 窓で読み戻し（先頭 3 バイト）
        for (int i = 0; i < 3; i++) begin rd(4'h5, v); chk($sformatf("readback[%0d]", i), v, prog[i]); wwait(); end
        wr(4'h8, 8'h41);
        wr(4'h0, 8'h11);                                            // RUN, IEN
        begin int n = 0; while (!irq_o && n < 400000) begin @(posedge clk); n++; end
              if (!irq_o) begin $display("NG  timeout (z_pc=%04x)", z_pc); errs++; end
              else $display("OK  irq after %0d clocks", n); end
        rd(4'hC, v); chk("s2m[0]", v, 8'h42);
        repeat (2000) @(posedge clk);
        if (!z_halt) begin $display("NG  z_halt=0 (z_pc=%04x)", z_pc); errs++; end else $display("OK  HALT (z_pc=%04x)", z_pc);
        if (con != "OK") begin $display("NG  console '%s'", con); errs++; end else $display("OK  console '%s'", con);
        wr(4'h3, 8'h80); wr(4'h4, 8'h00); wwait(); rd(4'h5, v); chk("win $8000", v, 8'h42);
        chk("mem[$8000]", mem[16'h8000], 8'h42);
        wr(4'h1, 8'h00); @(negedge clk); chk("irq after ACK", {7'd0, irq_o}, 8'h00);
        if (errs == 0) $display("RESULT PASS"); else $display("RESULT FAIL (%0d)", errs);
        $finish;
    end
endmodule
