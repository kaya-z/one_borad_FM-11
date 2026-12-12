// fm11_z80bd_v0.3.sv  版: 0.3（v0.2 から: 拡張 I/O に合わせ、Z80 側を別クロック zclk（別の発振器を想定）の領域に分けた。
//   本体側（clk）とボード側（zclk）の間はすべて CDC（rtl/z80/fm11_cdc_v0.1.sv）。設計: docs/FM11AD2P_z80bd_async_design_v0.1.md）
//   作成: 2026-12-12  ライセンス: MIT
// FM-11 拡張ボード「Matenro 方式 Z80 ボード」（案 Z2。v0.1 の設計: docs/FM11AD2P_z80bd_s1_design_v0.1.md）。
//   - Z80 は TV80（hutch31/tv80、MIT。tv80s_cen は tools/mk_tv80s_cen_v0.1.sh で生成）。クロック = zclk / CLKDIV。
//   - Z80 の 64KB はボード上の RAM（mem_* ポート。ワンボードでは SDRAM の空き領域。ポートは clk 側で出す）。6809 のメモリ空間には現れない。
//   - 6809 からは 16 バイトのレジスタ（$FDB0-$FDBF。デコードは上位側）だけが見える。意味は v0.2 と同じ。
//   - Z80 から見えるのは、自分の 64KB と I/O ポート $00-$0F。意味は v0.2 と同じ。
//   - irq_o はマザーバスの *IRQ9 に当たる（上位側でつなぐ）。
// Z80 のバス周期の扱いは Matenro（kaya-z/matenro、MIT）の fpga/rtl/z80_sub.v と同じ考え方。
module fm11_z80bd #(
    parameter int CLKDIV = 7                 // Z80 クロック = zclk / CLKDIV（7 以上）
) (
    input  wire        clk,                  // 本体側（6809 のレジスタ、SDRAM のポート）
    input  wire        rst_n,                // clk に同期、負論理（ボード全体）
    input  wire        zclk,                 // ボード側（Z80）。clk と無関係でよい
    // ---- 6809 側（clk。m_we / m_re は 1 クロックの合図）
    input  wire [3:0]  m_a,
    input  wire        m_we,
    input  wire        m_re,
    input  wire [7:0]  m_wd,
    output logic [7:0] m_rd,                 // 組み合わせ（m_a で選ぶ）
    output wire        irq_o,                // 6809 への割り込み要求（正論理、レベル）。*IRQ9
    // ---- ボード上の RAM（clk。要求は mem_ack まで保持、応答は 1 クロック）
    output logic       mem_req,
    output logic       mem_we,
    output logic [15:0] mem_a,
    output logic [7:0] mem_wd,
    input  wire        mem_ack,
    input  wire [7:0]  mem_rd,
    // ---- デバッグ（zclk）
    output logic       con_we,
    output logic [7:0] con_d,
    output wire        z_halt,
    output logic [15:0] z_pc
);
    localparam int UPD = 4;
    initial if (CLKDIV < 7) $error("CLKDIV must be 7 or more");

    wire zrst_n;
    cdc_sync u_zrst (.clk(zclk), .d(rst_n), .q(zrst_n));

    // ################################################################ 本体側（clk）
    logic       run, hold, ien, s2m_pend;
    logic [7:0] m2s_b [4] /* synthesis syn_ramstyle = "registers" */;   // 6809 が書いた値（6809 の読み用）
    logic [7:0] s2m_b [4] /* synthesis syn_ramstyle = "registers" */;   // Z80 が書いた値の写し
    logic [9:0] m2s_x;                       // {番号, データ}: ボード側へ渡す（次の書き込みまで保持）
    logic       m2s_wp, rst_p, bell_p, nmi_p;
    logic [15:0] wa; logic [7:0] wbuf;
    logic       w_wr_pend, w_pf_pend; logic [15:0] w_wr_a; logic [7:0] w_wr_d;
    wire        w_idle, w_done; wire [7:0] w_res; logic w_go; logic [24:0] w_q; logic w_rd_own;
    wire        wbusy = w_wr_pend | w_pf_pend | !w_idle | w_go;
    // ボード側からの信号
    wire        s2m_set_b, s2m_wp_b; wire [9:0] s2m_x_z;
    wire        m2s_pend_b, halt_b;
    logic       m2s_pend, halt_z;
    cdc_sync #(2) u_st (.clk(clk), .d({m2s_pend, halt_z}), .q({m2s_pend_b, halt_b}));

    always_comb begin
        case (m_a)
            4'h0: m_rd = {3'd0, ien, 2'd0, hold, run};
            4'h1: m_rd = {3'd0, wbusy, run & ~hold, halt_b, m2s_pend_b, s2m_pend};
            4'h2: m_rd = 8'h01;
            4'h3: m_rd = wa[15:8];
            4'h4: m_rd = wa[7:0];
            4'h5: m_rd = wbuf;
            4'h8, 4'h9, 4'hA, 4'hB: m_rd = m2s_b[m_a[1:0]];
            4'hC, 4'hD, 4'hE, 4'hF: m_rd = s2m_b[m_a[1:0]];
            default: m_rd = 8'hFF;
        endcase
    end
    assign irq_o = s2m_pend & ien;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            run <= 0; hold <= 0; ien <= 0; s2m_pend <= 0; m2s_x <= 0; m2s_wp <= 0; rst_p <= 0; bell_p <= 0; nmi_p <= 0;
            for (int i = 0; i < 4; i++) begin m2s_b[i] <= 0; s2m_b[i] <= 0; end
            wa <= 0; wbuf <= 8'hFF; w_wr_pend <= 0; w_pf_pend <= 1; w_wr_a <= 0; w_wr_d <= 0; w_go <= 0; w_q <= 0; w_rd_own <= 0;
        end else begin
            m2s_wp <= 0; rst_p <= 0; bell_p <= 0; nmi_p <= 0; w_go <= 0;
            if (m_we) begin
                case (m_a)
                    4'h0: begin run <= m_wd[0]; hold <= m_wd[1]; ien <= m_wd[4]; if (m_wd[7]) rst_p <= 1; end
                    4'h1: s2m_pend <= 0;                                   // ACK
                    4'h2: if (m_wd[7]) nmi_p <= 1; else bell_p <= 1;       // ドアベル
                    4'h3: begin wa[15:8] <= m_wd; w_pf_pend <= 1; end
                    4'h4: begin wa[7:0]  <= m_wd; w_pf_pend <= 1; end
                    4'h5: begin w_wr_pend <= 1; w_wr_a <= wa; w_wr_d <= m_wd; wa <= wa + 16'd1; w_pf_pend <= 1; end
                    4'h8, 4'h9, 4'hA, 4'hB: begin m2s_b[m_a[1:0]] <= m_wd; m2s_x <= {m_a[1:0], m_wd}; m2s_wp <= 1; end
                    default: ;
                endcase
            end
            if (m_re && m_a == 4'h5) begin wa <= wa + 16'd1; w_pf_pend <= 1; end
            if (s2m_set_b) s2m_pend <= 1;
            if (s2m_wp_b) s2m_b[s2m_x_z[9:8]] <= s2m_x_z[7:0];
            // ---- 窓の要求（1 件ずつ、ボード側へ）
            if (w_idle && !w_go) begin
                if (w_wr_pend) begin
                    w_go <= 1; w_q <= {1'b1, w_wr_a, w_wr_d}; w_rd_own <= 0; w_wr_pend <= 0;
                end else if (w_pf_pend && !(m_we && (m_a == 4'h3 || m_a == 4'h4 || m_a == 4'h5)) && !(m_re && m_a == 4'h5)) begin
                    w_go <= 1; w_q <= {1'b0, wa, 8'h00}; w_rd_own <= 1; w_pf_pend <= 0;
                end
            end
            if (w_done && w_rd_own) wbuf <= w_res;
        end
    end

    // ---- 本体 → ボード
    wire run_z, hold_z, s2m_pend_z;
    cdc_sync #(3) u_ctl (.clk(zclk), .d({run, hold, s2m_pend}), .q({run_z, hold_z, s2m_pend_z}));
    wire rst_pz, bell_pz, nmi_pz, m2s_wpz;
    cdc_pulse u_p1 (.sclk(clk), .srst_n(rst_n), .sp(rst_p),  .dclk(zclk), .drst_n(zrst_n), .dp(rst_pz));
    cdc_pulse u_p2 (.sclk(clk), .srst_n(rst_n), .sp(bell_p), .dclk(zclk), .drst_n(zrst_n), .dp(bell_pz));
    cdc_pulse u_p3 (.sclk(clk), .srst_n(rst_n), .sp(nmi_p),  .dclk(zclk), .drst_n(zrst_n), .dp(nmi_pz));
    cdc_pulse u_p4 (.sclk(clk), .srst_n(rst_n), .sp(m2s_wp), .dclk(zclk), .drst_n(zrst_n), .dp(m2s_wpz));
    // 窓: 本体（送る側）→ ボード（受ける側）
    wire wv_z; wire [24:0] wq_z; logic wdone_z; logic [7:0] wres_z;
    cdc_hs #(.WQ(25), .WR(8)) u_win (.sclk(clk), .srst_n(rst_n), .s_go(w_go), .s_q(w_q), .s_idle(w_idle), .s_done(w_done), .s_r(w_res),
        .dclk(zclk), .drst_n(zrst_n), .d_valid(wv_z), .d_q(wq_z), .d_done(wdone_z), .d_r(wres_z));

    // ################################################################ ボード側（zclk）
    logic [7:0] m2s_z [4] /* synthesis syn_ramstyle = "registers" */;   // 6809 が書いた値の写し（Z80 が読む）
    logic [7:0] s2m_z [4] /* synthesis syn_ramstyle = "registers" */;   // Z80 が書いた値
    logic [9:0] s2m_x; logic s2m_wp, s2m_set;
    cdc_pulse u_p5 (.sclk(zclk), .srst_n(zrst_n), .sp(s2m_set), .dclk(clk), .drst_n(rst_n), .dp(s2m_set_b));
    cdc_pulse u_p6 (.sclk(zclk), .srst_n(zrst_n), .sp(s2m_wp),  .dclk(clk), .drst_n(rst_n), .dp(s2m_wp_b));
    assign s2m_x_z = s2m_x;                  // s2m_wp_b のときは、次の書き込みまで変わらない

    // ---- Z80 のクロック・イネーブル
    logic [7:0] cnt;
    (* syn_maxfan = 32 *) logic cen_raw;
    (* syn_maxfan = 32 *) logic zstall;
    wire upd = (cnt == UPD[7:0]);
    always_ff @(posedge zclk) begin
        if (!zrst_n) begin cnt <= 0; cen_raw <= 0; end
        else begin
            cnt     <= cen_raw ? 8'd0 : cnt + 8'd1;
            cen_raw <= !cen_raw && (cnt == CLKDIV[7:0] - 8'd2);
        end
    end
    wire cen = cen_raw & ~zstall;

    // ---- Z80（TV80）
    wire        m1_n, mreq_n, iorq_n, rd_n, wr_n, rfsh_n, halt_n, busak_n;
    wire [15:0] A; wire [7:0] dout;
    logic [7:0] di, di_q;
    logic       nmi_n, nmi_pend, z_rst_n;
    always_ff @(posedge zclk) z_rst_n <= zrst_n & run_z & ~rst_pz;
    always_ff @(posedge zclk) di_q <= di;
    tv80s_cen #(.Mode(0), .T2Write(1), .IOWait(1)) cpu (
        .reset_n(z_rst_n), .clk(zclk), .cen_i(cen), .upd_i(upd), .wait_n(1'b1), .int_n(~m2s_pend), .nmi_n(nmi_n), .busrq_n(~hold_z),
        .m1_n(m1_n), .mreq_n(mreq_n), .iorq_n(iorq_n), .rd_n(rd_n), .wr_n(wr_n), .rfsh_n(rfsh_n),
        .halt_n(halt_n), .busak_n(busak_n), .A(A), .di(di_q), .dout(dout));
    assign z_halt = ~halt_n;
    always_ff @(posedge zclk) begin halt_z <= ~halt_n; if (~m1_n & ~mreq_n) z_pc <= A; end
    always_ff @(posedge zclk) begin
        if (!z_rst_n) nmi_pend <= 0; else if (nmi_pz) nmi_pend <= 1; else if (cen) nmi_pend <= 0;
        nmi_n <= ~nmi_pend;
    end

    wire io_cycle = ~iorq_n;
    wire int_ack  = io_cycle & ~m1_n;
    wire io_rdc   = io_cycle &  m1_n & ~rd_n;
    wire io_wr    = io_cycle & ~wr_n;
    wire mem_rdc  = ~mreq_n & ~rd_n;
    wire mem_wrc  = ~mreq_n & ~wr_n;
    logic mem_rd_q, mem_wr_q, io_wr_q;
    always_ff @(posedge zclk) begin mem_rd_q <= mem_rdc; mem_wr_q <= mem_wrc; io_wr_q <= io_wr; end
    wire rd_start = mem_rdc & ~mem_rd_q;
    wire wr_end   = mem_wr_q & ~mem_wrc;

    logic [7:0] io_d_q, io_a_q;
    always_ff @(posedge zclk) if (io_wr) begin io_d_q <= dout; io_a_q <= A[7:0]; end
    logic s_we;
    always_ff @(posedge zclk) s_we <= zrst_n & io_wr_q & ~io_wr;
    logic [7:0] s_rd, s_rd_q;
    always_comb begin
        if (A[7:4] != 4'h0) s_rd = 8'hFF;
        else case (A[3:0])
            4'h0: s_rd = {6'd0, s2m_pend_z, m2s_pend};
            4'h2: s_rd = 8'h01;
            4'h4, 4'h5, 4'h6, 4'h7: s_rd = m2s_z[A[1:0]];
            4'h8, 4'h9, 4'hA, 4'hB: s_rd = s2m_z[A[1:0]];
            default: s_rd = 8'hFF;
        endcase
    end
    always_ff @(posedge zclk) s_rd_q <= s_rd;

    logic        z_req, z_we; logic [15:0] z_a, z_wr_a; logic [7:0] z_wd, z_wr_d, zdat; logic [2:0] zrel;
    always_ff @(posedge zclk) if (mem_wrc) begin z_wr_a <= A; z_wr_d <= dout; end
    logic sel_io, sel_ack;
    always_ff @(posedge zclk) begin
        if (mem_rdc | mem_wrc | io_wr) begin sel_io <= 0; sel_ack <= 0; end
        else if (int_ack)              begin sel_io <= 0; sel_ack <= 1; end
        else if (io_rdc)               begin sel_io <= 1; sel_ack <= 0; end
    end
    always_comb begin
        if (int_ack | sel_ack)    di = 8'hFF;
        else if (io_rdc | sel_io) di = s_rd_q;
        else                      di = zdat;
    end

    // ---- ボード上の RAM: ボード（送る側）→ SDRAM（clk、受ける側）
    logic mq_go; logic [24:0] mq_q; wire mq_idle, mq_done; wire [7:0] mq_res;
    wire mv_c; wire [24:0] mq_c; logic mdone_c; logic [7:0] mres_c;
    cdc_hs #(.WQ(25), .WR(8)) u_mem (.sclk(zclk), .srst_n(zrst_n), .s_go(mq_go), .s_q(mq_q), .s_idle(mq_idle), .s_done(mq_done), .s_r(mq_res),
        .dclk(clk), .drst_n(rst_n), .d_valid(mv_c), .d_q(mq_c), .d_done(mdone_c), .d_r(mres_c));
    always_ff @(posedge clk) begin
        if (!rst_n) begin mem_req <= 0; mem_we <= 0; mem_a <= 0; mem_wd <= 0; mdone_c <= 0; mres_c <= 0; end
        else begin
            mdone_c <= 0;
            if (mv_c) begin mem_req <= 1; mem_we <= mq_c[24]; mem_a <= mq_c[23:8]; mem_wd <= mq_c[7:0]; end
            else if (mem_req && mem_ack) begin mem_req <= 0; mdone_c <= 1; mres_c <= mem_rd; end
        end
    end

    // ---- ボード側の状態と、RAM の調停（窓を優先。1 件ずつ）
    logic w_pend_z, own_w, own_z, mbusy;
    always_ff @(posedge zclk) begin
        if (!zrst_n) begin
            m2s_pend <= 0; s2m_set <= 0; s2m_wp <= 0; s2m_x <= 0; con_we <= 0; con_d <= 0;
            for (int i = 0; i < 4; i++) begin m2s_z[i] <= 0; s2m_z[i] <= 0; end
            z_req <= 0; z_we <= 0; z_a <= 0; z_wd <= 0; zdat <= 8'hFF; zrel <= 0; zstall <= 0;
            w_pend_z <= 0; own_w <= 0; own_z <= 0; mbusy <= 0; mq_go <= 0; mq_q <= 0; wdone_z <= 0; wres_z <= 0;
        end else begin
            s2m_set <= 0; s2m_wp <= 0; con_we <= 0; mq_go <= 0; wdone_z <= 0;
            if (bell_pz) m2s_pend <= 1;
            if (m2s_wpz) m2s_z[m2s_x[9:8]] <= m2s_x[7:0];              // m2s_x は次の書き込みまで変わらない
            if (s_we && io_a_q[7:4] == 4'h0) begin
                case (io_a_q[3:0])
                    4'h0: m2s_pend <= 0;
                    4'h1: s2m_set <= 1;
                    4'h8, 4'h9, 4'hA, 4'hB: begin s2m_z[io_a_q[1:0]] <= io_d_q; s2m_x <= {io_a_q[1:0], io_d_q}; s2m_wp <= 1; end
                    4'hE: begin con_we <= 1; con_d <= io_d_q; end
                    default: ;
                endcase
            end
            if (z_rst_n && rd_start)    begin z_req <= 1; z_we <= 0; z_a <= A;      zstall <= 1; end
            else if (z_rst_n && wr_end) begin z_req <= 1; z_we <= 1; z_a <= z_wr_a; z_wd <= z_wr_d; zstall <= 1; end
            if (!z_rst_n) begin zstall <= 0; zrel <= 0; z_req <= 0; end
            else if (zrel != 0) begin zrel <= zrel - 3'd1; if (zrel == 3'd1) zstall <= 0; end
            if (wv_z) w_pend_z <= 1;
            if (!mbusy && mq_idle && !mq_go) begin
                if (w_pend_z) begin
                    mbusy <= 1; own_w <= 1; mq_go <= 1; mq_q <= wq_z; w_pend_z <= 0;
                end else if (z_req) begin
                    mbusy <= 1; own_z <= 1; mq_go <= 1; mq_q <= {z_we, z_a, z_wd}; z_req <= 0;
                end
            end else if (mq_done) begin
                mbusy <= 0;
                if (own_w) begin own_w <= 0; wdone_z <= 1; wres_z <= mq_res; end
                if (own_z) begin own_z <= 0; if (!mq_q[24]) zdat <= mq_res; zrel <= 3'd5; end
            end
        end
    end
endmodule
