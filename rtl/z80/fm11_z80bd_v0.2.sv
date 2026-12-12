// fm11_z80bd_v0.2.sv  版: 0.2（v0.1 から: メールボックス m2s・s2m をレジスタに固定（syn_ramstyle = "registers"）。v0.1 は合成で DPB（WRITE_MODE0=2'b10、未対応）に推定され配置が止まった）  作成: 2026-12-12  ライセンス: MIT
// FM-11 拡張ボード「Matenro 方式 Z80 ボード」（案 Z2、設計: docs/FM11AD2P_z80bd_s1_design_v0.1.md）。
//   - Z80 は TV80（hutch31/tv80、MIT。tv80s_cen は tools/mk_tv80s_cen_v0.1.sh で生成）。クロック = clk / CLKDIV（54 MHz / 7 ≒ 7.7 MHz）。
//   - Z80 の 64KB はボード内のメモリ（mem_* ポート。ワンボードでは SDRAM の空き領域）。6809 のメモリ空間には現れない。
//   - 6809 からは 16 バイトのレジスタ（$FC80-$FC8F を想定。デコードは上位側）だけが見える: 制御・状態・ドアベル・窓・メールボックス。
//   - Z80 から見えるのは、自分の 64KB と I/O ポート $00-$0F。
// Z80 のバス周期の扱い（クロック・イネーブル、upd、読みの開始で要求・書きの終わりで要求、応答までクロックを止める）は
// Matenro（kaya-z/matenro、MIT）の fpga/rtl/z80_sub.v と同じ考え方で、SystemVerilog で書き直した。
module fm11_z80bd #(
    parameter int CLKDIV = 7                 // Z80 クロック = clk / CLKDIV（7 以上）
) (
    input  wire        clk,
    input  wire        rst_n,                // 同期、負論理（ボード全体）
    // ---- 6809 側（レジスタ 16 バイト。m_we / m_re は 1 クロックの合図）
    input  wire [3:0]  m_a,
    input  wire        m_we,
    input  wire        m_re,
    input  wire [7:0]  m_wd,
    output logic [7:0] m_rd,                 // 組み合わせ（m_a で選ぶ）
    output wire        irq_o,                // 6809 への割り込み要求（正論理、レベル）
    // ---- ボード内メモリ（64KB。要求は mem_ack まで保持、応答は 1 クロック）
    output logic       mem_req,
    output logic       mem_we,
    output logic [15:0] mem_a,
    output logic [7:0] mem_wd,
    input  wire        mem_ack,
    input  wire [7:0]  mem_rd,
    // ---- デバッグ
    output logic       con_we,               // Z80 のポート $0E への書き込み（コンソール）
    output logic [7:0] con_d,
    output wire        z_halt,
    output logic [15:0] z_pc                 // 最後の命令取り出しの番地
);
    localparam int UPD = 4;
    initial if (CLKDIV < 7) $error("CLKDIV must be 7 or more");

    // ================================================================ 6809 側のレジスタ
    logic       run, hold, ien, rst_pulse;
    logic       m2s_pend, s2m_pend, nmi_req;
    logic [7:0] m2s [4] /* synthesis syn_ramstyle = "registers" */;
    logic [7:0] s2m [4] /* synthesis syn_ramstyle = "registers" */;
    logic [15:0] wa;                         // 窓の番地（ボード内）
    logic [7:0] wbuf;                        // 窓の先読みデータ（wa の内容）
    logic       w_wr_pend, w_pf_pend;        // 窓の書き込み待ち、先読み待ち
    logic [15:0] w_wr_a; logic [7:0] w_wr_d;
    logic       own_w, own_z, busy;          // メモリ・ポートの使用者
    wire        wbusy = w_wr_pend | w_pf_pend | own_w;

    // ================================================================ Z80 のクロック・イネーブル
    logic [7:0] cnt;
    (* syn_maxfan = 32 *) logic cen_raw;
    (* syn_maxfan = 32 *) logic zstall;
    wire        upd = (cnt == UPD[7:0]);
    always_ff @(posedge clk) begin
        if (!rst_n) begin cnt <= 0; cen_raw <= 0; end
        else begin
            cnt     <= cen_raw ? 8'd0 : cnt + 8'd1;
            cen_raw <= !cen_raw && (cnt == CLKDIV[7:0] - 8'd2);
        end
    end
    wire cen = cen_raw & ~zstall;

    // ================================================================ Z80（TV80）
    wire        m1_n, mreq_n, iorq_n, rd_n, wr_n, rfsh_n, halt_n, busak_n;
    wire [15:0] A;
    wire [7:0]  dout;
    logic [7:0] di, di_q;
    logic       nmi_n, nmi_pend;
    logic       z_rst_n;                     // TV80 の非同期リセットへ入るので、グリッチのないレジスタにする
    always_ff @(posedge clk) z_rst_n <= rst_n & run & ~rst_pulse;
    always_ff @(posedge clk) di_q <= di;

    tv80s_cen #(.Mode(0), .T2Write(1), .IOWait(1)) cpu (
        .reset_n(z_rst_n), .clk(clk), .cen_i(cen), .upd_i(upd), .wait_n(1'b1), .int_n(~m2s_pend), .nmi_n(nmi_n), .busrq_n(~hold),
        .m1_n(m1_n), .mreq_n(mreq_n), .iorq_n(iorq_n), .rd_n(rd_n), .wr_n(wr_n), .rfsh_n(rfsh_n),
        .halt_n(halt_n), .busak_n(busak_n), .A(A), .di(di_q), .dout(dout));
    assign z_halt = ~halt_n;
    always_ff @(posedge clk) if (~m1_n & ~mreq_n) z_pc <= A;

    // NMI: 6809 のドアベル（bit7 = 1）で 1 回。コアは cen のときだけ見るので、それまで保持
    always_ff @(posedge clk) begin
        if (!z_rst_n) nmi_pend <= 0;
        else if (nmi_req) nmi_pend <= 1;
        else if (cen) nmi_pend <= 0;
        nmi_n <= ~nmi_pend;
    end

    // ---- バス周期の判定
    wire io_cycle = ~iorq_n;
    wire int_ack  = io_cycle & ~m1_n;
    wire io_rd    = io_cycle &  m1_n & ~rd_n;
    wire io_wr    = io_cycle & ~wr_n;
    wire mem_rdc  = ~mreq_n & ~rd_n;
    wire mem_wrc  = ~mreq_n & ~wr_n;
    logic mem_rd_q, mem_wr_q, io_wr_q;
    always_ff @(posedge clk) begin mem_rd_q <= mem_rdc; mem_wr_q <= mem_wrc; io_wr_q <= io_wr; end
    wire rd_start = mem_rdc & ~mem_rd_q;     // 読みの開始（番地が有効）
    wire wr_end   = mem_wr_q & ~mem_wrc;     // 書きの終わり（番地・データは最後のクロックの値）

    // ---- I/O ポート $00-$0F
    logic [7:0] io_d_q, io_a_q;
    always_ff @(posedge clk) if (io_wr) begin io_d_q <= dout; io_a_q <= A[7:0]; end
    logic s_we;
    always_ff @(posedge clk) s_we <= rst_n & io_wr_q & ~io_wr;      // 書きの終わりの次のクロック
    logic [7:0] s_rd, s_rd_q;
    always_comb begin
        if (A[7:4] != 4'h0) s_rd = 8'hFF;
        else case (A[3:0])
            4'h0: s_rd = {6'd0, s2m_pend, m2s_pend};
            4'h2: s_rd = 8'h01;                                     // ID: Z80 ボード
            4'h4, 4'h5, 4'h6, 4'h7: s_rd = m2s[A[1:0]];
            4'h8, 4'h9, 4'hA, 4'hB: s_rd = s2m[A[1:0]];
            default: s_rd = 8'hFF;
        endcase
    end
    always_ff @(posedge clk) s_rd_q <= s_rd;

    // ---- Z80 のメモリ要求（読みの開始・書きの終わりで 1 件。応答までクロックを止める）
    logic        z_req, z_we; logic [15:0] z_a, z_wr_a; logic [7:0] z_wd, z_wr_d, zdat; logic [2:0] zrel;
    always_ff @(posedge clk) if (mem_wrc) begin z_wr_a <= A; z_wr_d <= dout; end

    // ---- di の選択（周期の始めに決め、次の周期の始めまで保持）
    logic sel_io, sel_ack;
    always_ff @(posedge clk) begin
        if (mem_rdc | mem_wrc | io_wr) begin sel_io <= 0; sel_ack <= 0; end
        else if (int_ack)              begin sel_io <= 0; sel_ack <= 1; end
        else if (io_rd)                begin sel_io <= 1; sel_ack <= 0; end
    end
    always_comb begin
        if (int_ack | sel_ack)   di = 8'hFF;                         // 割り込みの応答: RST 38H（IM 0）。IM 1 では使わない
        else if (io_rd | sel_io) di = s_rd_q;
        else                     di = zdat;
    end

    // ================================================================ 6809 のレジスタの読み出し
    always_comb begin
        case (m_a)
            4'h0: m_rd = {3'd0, ien, 2'd0, hold, run};
            4'h1: m_rd = {3'd0, wbusy, run & ~hold, z_halt, m2s_pend, s2m_pend};
            4'h2: m_rd = 8'h01;
            4'h3: m_rd = wa[15:8];
            4'h4: m_rd = wa[7:0];
            4'h5: m_rd = wbuf;
            4'h8, 4'h9, 4'hA, 4'hB: m_rd = m2s[m_a[1:0]];
            4'hC, 4'hD, 4'hE, 4'hF: m_rd = s2m[m_a[1:0]];
            default: m_rd = 8'hFF;
        endcase
    end
    assign irq_o = s2m_pend & ien;

    // ================================================================ 状態の更新
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            run <= 0; hold <= 0; ien <= 0; rst_pulse <= 0; m2s_pend <= 0; s2m_pend <= 0; nmi_req <= 0;
            for (int i = 0; i < 4; i++) begin m2s[i] <= 0; s2m[i] <= 0; end
            wa <= 0; wbuf <= 8'hFF; w_wr_pend <= 0; w_pf_pend <= 1; w_wr_a <= 0; w_wr_d <= 0;
            own_w <= 0; own_z <= 0; busy <= 0; mem_req <= 0; mem_we <= 0; mem_a <= 0; mem_wd <= 0;
            z_req <= 0; z_we <= 0; z_a <= 0; z_wd <= 0; zdat <= 8'hFF; zrel <= 0; zstall <= 0;
            con_we <= 0; con_d <= 0;
        end else begin
            rst_pulse <= 0; nmi_req <= 0; con_we <= 0;
            // ---- 6809 の書き込み
            if (m_we) begin
                case (m_a)
                    4'h0: begin run <= m_wd[0]; hold <= m_wd[1]; ien <= m_wd[4]; if (m_wd[7]) rst_pulse <= 1; end
                    4'h1: s2m_pend <= 0;                                   // ACK
                    4'h2: if (m_wd[7]) nmi_req <= 1; else m2s_pend <= 1;   // ドアベル
                    4'h3: begin wa[15:8] <= m_wd; w_pf_pend <= 1; end
                    4'h4: begin wa[7:0]  <= m_wd; w_pf_pend <= 1; end
                    4'h5: begin w_wr_pend <= 1; w_wr_a <= wa; w_wr_d <= m_wd; wa <= wa + 16'd1; w_pf_pend <= 1; end
                    4'h8, 4'h9, 4'hA, 4'hB: m2s[m_a[1:0]] <= m_wd;
                    default: ;
                endcase
            end
            if (m_re && m_a == 4'h5) begin wa <= wa + 16'd1; w_pf_pend <= 1; end   // 窓の読み: 次の番地を先読み
            // ---- Z80 の I/O 書き込み
            if (s_we && io_a_q[7:4] == 4'h0) begin
                case (io_a_q[3:0])
                    4'h0: m2s_pend <= 0;                                   // 6809 からのドアベルの ACK
                    4'h1: s2m_pend <= 1;                                   // 6809 のドアベルを鳴らす
                    4'h8, 4'h9, 4'hA, 4'hB: s2m[io_a_q[1:0]] <= io_d_q;
                    4'hE: begin con_we <= 1; con_d <= io_d_q; end
                    default: ;
                endcase
            end
            // ---- Z80 のメモリ要求の受け付け
            if (z_rst_n && rd_start)    begin z_req <= 1; z_we <= 0; z_a <= A;      zstall <= 1; end
            else if (z_rst_n && wr_end) begin z_req <= 1; z_we <= 1; z_a <= z_wr_a; z_wd <= z_wr_d; zstall <= 1; end
            if (!z_rst_n) begin zstall <= 0; zrel <= 0; z_req <= 0; end
            else if (zrel != 0) begin zrel <= zrel - 3'd1; if (zrel == 3'd1) zstall <= 0; end
            // ---- メモリ・ポートの調停（窓を優先。1 件ずつ）
            if (!busy) begin
                if (w_wr_pend) begin
                    busy <= 1; own_w <= 1; mem_req <= 1; mem_we <= 1; mem_a <= w_wr_a; mem_wd <= w_wr_d; w_wr_pend <= 0;
                end else if (w_pf_pend && !(m_we && (m_a == 4'h3 || m_a == 4'h4 || m_a == 4'h5)) && !(m_re && m_a == 4'h5)) begin
                    busy <= 1; own_w <= 1; mem_req <= 1; mem_we <= 0; mem_a <= wa; w_pf_pend <= 0;
                end else if (z_req) begin
                    busy <= 1; own_z <= 1; mem_req <= 1; mem_we <= z_we; mem_a <= z_a; mem_wd <= z_wd; z_req <= 0;
                end
            end else if (mem_ack) begin
                busy <= 0; mem_req <= 0;
                if (own_w) begin own_w <= 0; if (!mem_we) wbuf <= mem_rd; end
                if (own_z) begin own_z <= 0; if (!mem_we) zdat <= mem_rd; zrel <= 3'd5; end
            end
        end
    end
endmodule
