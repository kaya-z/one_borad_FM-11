// mc6809u_v0.4.v  版: 0.4 (v0.3 から: マイクロ ROM / エントリ ROM をコアの外へ出し（ポート ua_o/uop_q、en_addr_o/ent_q）、2 コアで共有できるようにした。
//   単独で使う mc6809u（v0.3 と同じ端子・パラメータ）は同じファイル末尾のラッパ。機能・クロック数は v0.3 と同じ。）
// mc6809u_v0.3.v  版: 0.3 (v0.2 から: 加算器の結果 res を 1 段レジスタ化。加算器を使う ACT の前に準備状態 S_P0/S_P1、バス出力の前に S_BP を置く。Fmax 改善が目的で、機能は不変)  作成: 2026-12-06  ライセンス: MIT
// サブ CPU 用 マイクロコード方式 MC6809 コア（S2: 骨格）。設計: docs/FM11AD2P_subcpu_core_design_v0.1.md
// 仕様の基準: RTL-sim の C モデル mc6809.c / mc6809_ucode.c（ユーザーの MIT 作品。cpu_step() と 1 対 1 に対応）。
// 動作: `ce` を 1 クロック与えるたびに、C モデルの E 立ち下がり 1 回分（1 バスサイクル）を、複数クロックの FSM で実行する。
//       処理中は busy=1。busy が 0 に戻った時点で、バス出力・レジスタが C モデルの Q と一致する。
// S2 で実装した ACT: NOP IR EA_DIR EA_H EA_L TMP_H TMP_L EA_FROM_TMP ALU8 ST8 JMP BRANCH LB_COND LB_ADD VEC_H VEC_L RESET_ENT。
//       それ以外は未実装（unimpl が立つ。S3 で実装）。
`include "ucode_defs_v0.1.vh"
module mc6809u_core #(
  parameter ROUTES_FILE = "routes_v0.1.hex"
)(
  input  wire        clk,
  input  wire        ce,          // 1 バスサイクルに 1 回（E 立ち下がり相当）。busy=0 のときだけ与えること
  input  wire [7:0]  din,
  input  wire        irq_n, firq_n, nmi_n, halt_n, reset_n,
  output reg  [15:0] addr,
  output reg  [7:0]  dout,
  output reg         rw,          // 1 = read
  output reg         vma, lic, bs, ba,
  output reg         busy,
  output reg         unimpl,      // 未実装 ACT を実行した（粘着。S3 で消える）
  // マイクロ ROM / エントリ ROM のポート（外部。読み出しは 1 クロック遅れの同期読み出し）
  output wire [10:0] ua_o, input wire [51:0] uop_q,
  output wire [9:0] en_addr_o, input wire [39:0] ent_q,
  // 観測用（テストベンチ）
  output wire [15:0] o_upc, o_pc, o_x, o_y, o_u, o_s,
  output wire [7:0]  o_a, o_b, o_dp, o_cc
);
  // ---------------- ROM ----------------
  reg [15:0] routes  [0:63];
  reg [15:0] upc;
  initial begin
    $readmemh(ROUTES_FILE, routes);
    upc = routes[40];
  end
  localparam RT_IDX5 = 32, RT_FETCH = 33, RT_FETCH2 = 34, RT_ILL = 35, RT_VEC = 36,
             RT_NMI = 37, RT_FIRQ = 38, RT_IRQ = 39, RT_RESET = 40, RT_HALT = 41;

  reg [10:0] ua;                 // マイクロ ROM アドレス
  assign ua_o = ua;
  reg [1:0] page;
  reg [7:0] d_eff;
  assign en_addr_o = {page, d_eff};

  wire [1:0]  u_kind  = uop_q[1:0];
  wire [3:0]  u_asel  = uop_q[5:2];
  wire [2:0]  u_wsel  = uop_q[8:6];
  wire        u_pcinc = uop_q[9];
  wire [5:0]  u_act0  = uop_q[15:10];
  wire [5:0]  u_act1  = uop_q[21:16];
  wire [2:0]  u_guard = uop_q[24:22];
  wire [2:0]  u_next  = uop_q[27:25];
  wire [4:0]  u_fn    = uop_q[32:28];
  wire [3:0]  u_reg   = uop_q[36:33];
  wire [1:0]  u_bsba  = uop_q[38:37];
  wire [11:0] u_tgt   = uop_q[50:39];

  // ---------------- フリップフロップ（C の McCore） ----------------
  reg [7:0]  a, b, dp, cc, pb, mask, slot;
  reg [15:0] x, y, u, s, pc, tmp, ea, vec, link;
  reg        br_taken, lds_seen, nmi_pend, nmi_prev_n, after_int;
  assign o_upc = upc; assign o_pc = pc; assign o_x = x; assign o_y = y; assign o_u = u; assign o_s = s;
  assign o_a = a; assign o_b = b; assign o_dp = dp; assign o_cc = cc;

  // ce 時に取り込む入力
  reg irq_l, firq_l, nmi_l, halt_l, reset_l;

  // ---------------- 関数 ----------------
  localparam CC_C = 8'h01, CC_V = 8'h02, CC_Z = 8'h04, CC_N = 8'h08, CC_I = 8'h10, CC_H = 8'h20, CC_F = 8'h40, CC_E = 8'h80;

  // MAME 流のフラグ計算。r は 17 ビット（8 ビット演算では bit8 が桁上げ/借り）
  function [7:0] setf(input [7:0] c, input [7:0] m, input [15:0] fa, input [15:0] fb, input [16:0] r, input is16);
    reg [7:0] o; reg [15:0] t; reg hn, zz, vv, cy;
    begin
      o = c & ~m;
      t = fa ^ fb ^ r[15:0] ^ r[16:1];
      hn = is16 ? r[15] : r[7];
      zz = is16 ? (r[15:0] == 16'd0) : (r[7:0] == 8'd0);
      vv = is16 ? t[15] : t[7];
      cy = is16 ? r[16] : r[8];
      if (m[5] && ((fa[4] ^ fb[4] ^ r[4]))) o = o | CC_H;
      if (m[3] && hn) o = o | CC_N;
      if (m[2] && zz) o = o | CC_Z;
      if (m[1] && vv) o = o | CC_V;
      if (m[0] && cy) o = o | CC_C;
      setf = o;
    end
  endfunction

  function cond_true(input [4:0] fn, input [7:0] c);
    reg C, V, Z, N;
    begin
      C = c[0]; V = c[1]; Z = c[2]; N = c[3];
      case (fn[3:0])
        4'h0: cond_true = 1'b1;
        4'h1: cond_true = 1'b0;
        4'h2: cond_true = ~(C | Z);
        4'h3: cond_true = C | Z;
        4'h4: cond_true = ~C;
        4'h5: cond_true = C;
        4'h6: cond_true = ~Z;
        4'h7: cond_true = Z;
        4'h8: cond_true = ~V;
        4'h9: cond_true = V;
        4'hA: cond_true = ~N;
        4'hB: cond_true = N;
        4'hC: cond_true = (N == V);
        4'hD: cond_true = (N != V);
        4'hE: cond_true = ~Z & (N == V);
        default: cond_true = Z | (N != V);
      endcase
    end
  endfunction

  // PSH/PUL バイトスロット表
  function [2:0] push_bit(input [3:0] sl);
    case (sl) 0,1: push_bit = 7; 2,3: push_bit = 6; 4,5: push_bit = 5; 6,7: push_bit = 4;
              8: push_bit = 3; 9: push_bit = 2; 10: push_bit = 1; default: push_bit = 0; endcase
  endfunction
  function [2:0] pull_bit(input [3:0] sl);
    case (sl) 0: pull_bit = 0; 1: pull_bit = 1; 2: pull_bit = 2; 3: pull_bit = 3; 4,5: pull_bit = 4;
              6,7: pull_bit = 5; 8,9: pull_bit = 6; default: pull_bit = 7; endcase
  endfunction
  function [3:0] find_slot(input is_push, input [7:0] m, input [7:0] sl);
    integer k; reg found; reg [2:0] bt;
    begin
      find_slot = 4'd12; found = 1'b0;
      for (k = 0; k < 12; k = k + 1)
        if (!found && k >= sl) begin
          bt = is_push ? push_bit(k) : pull_bit(k);
          if (m[bt]) begin find_slot = k; found = 1'b1; end
        end
    end
  endfunction

  // pending_irq: 0 = なし, 1 = NMI, 2 = FIRQ, 3 = IRQ
  function [1:0] pend_irq(input np, input [7:0] c, input fl, input il);
    begin
      if (np) pend_irq = 2'd1;
      else if (!c[6] && !fl) pend_irq = 2'd2;
      else if (!c[4] && !il) pend_irq = 2'd3;
      else pend_irq = 2'd0;
    end
  endfunction
  wire [1:0] irq_sel = pend_irq(nmi_pend, cc, firq_l, irq_l);
  wire any_line = nmi_pend | ~firq_l | ~irq_l;

  wire [3:0] fslot = find_slot(u_guard == G_PUSH, mask, slot);
  // ガード（true = 実行する。WAIT 系は true = 待ち続ける）
  wire guard_ok =
      (u_guard == G_ALWAYS)     ? 1'b1 :
      (u_guard == G_PUSH || u_guard == G_PULL) ? (fslot < 12) :
      (u_guard == G_TAKEN)      ? br_taken :
      (u_guard == G_WAIT_CWAI)  ? (irq_sel == 2'd0) :
      (u_guard == G_WAIT_SYNC)  ? ~any_line :
      (u_guard == G_WAIT_RESET) ? ~reset_l :
      (u_guard == G_WAIT_HALT)  ? ~halt_l : 1'b1;

  function [15:0] rd16(input [3:0] r);
    case (r)
      R_A: rd16 = {8'd0, a};   R_B: rd16 = {8'd0, b};  R_D: rd16 = {a, b};
      R_X: rd16 = x;           R_Y: rd16 = y;          R_U: rd16 = u;     R_S: rd16 = s;
      R_PC: rd16 = pc;         R_CC: rd16 = {8'd0, cc};
      default: rd16 = {8'd0, dp};
    endcase
  endfunction
  function [15:0] spv(input [3:0] r); spv = (r == R_U) ? u : s; endfunction


  // ---- インデックスレジスタ選択（ポストバイト bit6..5）----
  function [15:0] ireg_of(input [7:0] pbv);
    case (pbv[6:5]) 2'd0: ireg_of = x; 2'd1: ireg_of = y; 2'd2: ireg_of = u; default: ireg_of = s; endcase
  endfunction
  // ---------------- FSM ----------------
  localparam S_IDLE = 0, S_LDW = 1, S_LDX = 2, S_PCI = 3, S_A0 = 4, S_A1 = 5, S_RES = 6, S_EN1 = 7, S_EN2 = 8,
             S_LIC0 = 9, S_LCW = 10, S_LCX = 11, S_BUS = 12, S_BW = 13, S_BX = 14, S_P0 = 15, S_P1 = 16, S_BP = 17;
  reg [4:0] st;
  reg in_chain, lic_r;
  reg [3:0] lk;


  // =====================================================================
  //  データパス v0.2: 共有 16 ビット加減算器 1 個、読み出しポート 1 個、書き込みポート 2 個、フラグ計算 1 個
  // =====================================================================
  wire [5:0] act_sel = (st == S_A0 || st == S_P0) ? u_act0 : (st == S_A1 || st == S_P1) ? u_act1 : ACT_NOP;
  reg [15:0] rv;                                        // 共有読み出しポート（always @* で明示。関数内の参照は感度に入らないため）
  always @* case (u_reg)
    R_A: rv = {8'd0, a};   R_B: rv = {8'd0, b};  R_D: rv = {a, b};
    R_X: rv = x;           R_Y: rv = y;          R_U: rv = u;     R_S: rv = s;
    R_PC: rv = pc;         R_CC: rv = {8'd0, cc};
    default: rv = {8'd0, dp};
  endcase
  wire [7:0]  rv8 = rv[7:0];
  wire [15:0] spr = (u_reg == R_U) ? u : s;
  wire [7:0]  ivsel = (act_sel == ACT_IDX_PB) ? d_eff : pb;
  reg [15:0] iv;
  always @* case (ivsel[6:5]) 2'd0: iv = x; 2'd1: iv = y; 2'd2: iv = u; default: iv = s; endcase
  wire [15:0] t16 = {tmp[15:8], d_eff};
  wire        cnd = cond_true(u_fn, cc);
  wire [4:0]  fnr = (u_fn == F_XNC) ? (cc[0] ? F_COM : F_NEG) : u_fn;   // RMW の実効機能
  wire [7:0]  vin = (act_sel == ACT_RMW_RD) ? d_eff : rv8;               // RMW の入力バイト
  wire [7:0]  cfv = (((a[3:0] > 4'd9) || cc[5]) ? 8'h06 : 8'h00) |
                    ((a[7:4] > 4'h8 && a[3:0] > 4'd9) ? 8'h60 : 8'h00) |
                    ((a[7:4] > 4'h9 || cc[0]) ? 8'h60 : 8'h00);
  wire [15:0] sx_d  = {{8{d_eff[7]}}, d_eff};
  wire [15:0] sx_t  = {{8{tmp[7]}}, tmp[7:0]};
  wire [15:0] sx_b  = {{8{b[7]}}, b};
  wire [15:0] sx_a  = {{8{a[7]}}, a};
  wire [3:0]  pbc   = ivsel[3:0];

  // ---- 加減算器の入力選択 ----
  reg [15:0] opa, opb; reg sub, cin;
  always @* begin
    opa = 16'd0; opb = 16'd0; sub = 1'b0; cin = 1'b0;
    if (st == S_BP) begin                                // バスアドレスの +1/-1（S_BX で使う res を 1 段前に計算）
      case (u_asel)
        A_PC1:    begin opa = pc;  opb = 16'd1; end
        A_EA1:    begin opa = ea;  opb = 16'd1; end
        A_SP_DEC: begin opa = spr; opb = 16'hFFFF; end
        A_VEC1:   begin opa = vec; opb = 16'd1; end
        default: ;
      endcase
    end else case (act_sel)
      ACT_ALU8: begin
        opa = {8'd0, rv8}; opb = {8'd0, d_eff};
        sub = (u_fn == F_SUB) || (u_fn == F_CMP) || (u_fn == F_SBC);
        cin = ((u_fn == F_ADC) || (u_fn == F_SBC)) ? cc[0] : 1'b0;
      end
      ACT_RMW_RD, ACT_RMW_REG: begin
        case (fnr)
          F_NEG:  begin opa = 16'd0; opb = {8'd0, vin}; sub = 1'b1; end
          F_DEC, F_XDEC: begin opa = {8'd0, vin}; opb = 16'd1; sub = 1'b1; end
          F_INC:  begin opa = {8'd0, vin}; opb = 16'd1; end
          F_ASL:  begin opa = {8'd0, vin}; opb = {8'd0, vin}; end
          default: ;
        endcase
      end
      ACT_ALU16: begin opa = rv; opb = t16; sub = (u_fn != F_ADD); end
      ACT_IDX_PB: begin
        opa = iv;
        if (!d_eff[7]) opb = {{11{d_eff[4]}}, d_eff[4:0]};
        else case (pbc)
          4'h0: opb = 16'd1;  4'h1: opb = 16'd2;  4'h2: opb = 16'hFFFF;  4'h3: opb = 16'hFFFE;
          4'h5: opb = sx_b;   4'h6: opb = sx_a;   4'hB: opb = {a, b};
          default: ;
        endcase
      end
      ACT_IDX_OFF8:    begin opa = iv; opb = sx_d; end
      ACT_IDX_OFF16:   begin opa = iv; opb = t16; end
      ACT_IDX_PCREL8:  begin opa = pc; opb = sx_d; end
      ACT_IDX_PCREL16: begin opa = pc; opb = t16; end
      ACT_BRANCH, ACT_BSR_EA: begin opa = pc; opb = sx_t; end
      ACT_LB_ADD, ACT_LBSR_EA: begin opa = pc; opb = tmp; end
      ACT_SP_DEC, ACT_PUSH_STEP: begin opa = spr; opb = 16'hFFFF; end
      ACT_PULL_STEP: begin opa = spr; opb = 16'd1; end
      ACT_RTI_CC: begin opa = s; opb = 16'd1; end
      ACT_ABX: begin opa = x; opb = {8'd0, b}; end
      ACT_DAA: begin opa = {8'd0, a}; opb = {8'd0, cfv}; end
      default: ;
    endcase
  end
  wire [16:0] res_c = sub ? ({1'b0, opa} - {1'b0, opb} - {16'd0, cin}) : ({1'b0, opa} + {1'b0, opb} + {16'd0, cin});
  reg [16:0] res;                                       // 加算器の結果（S_P0/S_P1/S_BP で取り込む）
  always @(posedge clk) if (st == S_P0 || st == S_P1 || st == S_BP) res <= res_c;
  function uadd(input [5:0] ac);                        // 加算器を使う ACT
    case (ac)
      ACT_ALU8, ACT_RMW_RD, ACT_RMW_REG, ACT_ALU16, ACT_IDX_PB, ACT_IDX_OFF8, ACT_IDX_OFF16, ACT_IDX_PCREL8, ACT_IDX_PCREL16,
      ACT_BRANCH, ACT_BSR_EA, ACT_LB_ADD, ACT_LBSR_EA, ACT_SP_DEC, ACT_PUSH_STEP, ACT_PULL_STEP, ACT_RTI_CC, ACT_ABX, ACT_DAA: uadd = 1'b1;
      default: uadd = 1'b0;
    endcase
  endfunction

  // ---- 出力: 書き込みポート、フラグ、直接 CC ----
  reg        w1_en, w1_hi, w1_lo; reg [3:0] w1_sel; reg [15:0] w1_val;
  reg        w2_en, w2_hi, w2_lo; reg [3:0] w2_sel; reg [15:0] w2_val;
  reg        ea_hi_en, ea_lo_en; reg [15:0] ea_val;
  reg        tm_hi_en, tm_lo_en; reg [15:0] tm_val;
  reg        f_en, f_16; reg [7:0] f_cb, f_mask; reg [15:0] f_a, f_b; reg [16:0] f_r;
  reg        cd_en; reg [7:0] cd_val;
  reg [7:0]  lres;  reg [8:0] rr; reg rst_;
  reg [15:0] mulv;
  function [3:0] tfr_code(input [3:0] nib);               // TFR/EXG のレジスタ番号 -> R_*
    case (nib)
      4'd0: tfr_code = R_D; 4'd1: tfr_code = R_X; 4'd2: tfr_code = R_Y; 4'd3: tfr_code = R_U; 4'd4: tfr_code = R_S;
      4'd5: tfr_code = R_PC; 4'd8: tfr_code = R_A; 4'd9: tfr_code = R_B; 4'd10: tfr_code = R_CC; 4'd11: tfr_code = R_DP;
      default: tfr_code = 4'd15;                            // 書き込み先なし
    endcase
  endfunction
  function [15:0] tfr_read(input [3:0] nib, input alt);
    case (nib)
      4'd0: tfr_read = {a, b};  4'd1: tfr_read = x;  4'd2: tfr_read = y;  4'd3: tfr_read = u;
      4'd4: tfr_read = s;       4'd5: tfr_read = pc;
      4'd8: tfr_read = {8'hFF, a};  4'd9: tfr_read = {8'hFF, b};
      4'd10: tfr_read = alt ? {8'hFF, cc} : {cc, cc};
      4'd11: tfr_read = alt ? {8'hFF, dp} : {dp, dp};
      default: tfr_read = 16'hFFFF;
    endcase
  endfunction
  reg [15:0] tr1, tr2;
  wire alt1 = ~d_eff[7] & (act_sel == ACT_EXG), alt2 = ~d_eff[7];
  always @* case (d_eff[7:4])
    4'd0: tr1 = {a, b};  4'd1: tr1 = x;  4'd2: tr1 = y;  4'd3: tr1 = u;  4'd4: tr1 = s;  4'd5: tr1 = pc;
    4'd8: tr1 = {8'hFF, a};  4'd9: tr1 = {8'hFF, b};
    4'd10: tr1 = alt1 ? {8'hFF, cc} : {cc, cc};  4'd11: tr1 = alt1 ? {8'hFF, dp} : {dp, dp};
    default: tr1 = 16'hFFFF;
  endcase
  always @* case (d_eff[3:0])
    4'd0: tr2 = {a, b};  4'd1: tr2 = x;  4'd2: tr2 = y;  4'd3: tr2 = u;  4'd4: tr2 = s;  4'd5: tr2 = pc;
    4'd8: tr2 = {8'hFF, a};  4'd9: tr2 = {8'hFF, b};
    4'd10: tr2 = alt2 ? {8'hFF, cc} : {cc, cc};  4'd11: tr2 = alt2 ? {8'hFF, dp} : {dp, dp};
    default: tr2 = 16'hFFFF;
  endcase
  always @* begin
    w1_en = 0; w1_hi = 1; w1_lo = 1; w1_sel = 4'd0; w1_val = 16'd0;
    w2_en = 0; w2_hi = 1; w2_lo = 1; w2_sel = 4'd0; w2_val = 16'd0;
    ea_hi_en = 0; ea_lo_en = 0; ea_val = 16'd0; tm_hi_en = 0; tm_lo_en = 0; tm_val = 16'd0;
    f_en = 0; f_16 = 0; f_cb = cc; f_mask = 8'd0; f_a = 16'd0; f_b = 16'd0; f_r = 17'd0;
    cd_en = 0; cd_val = cc; lres = 8'd0; rr = 9'd0; rst_ = 1'b1; mulv = 16'd0;
    case (act_sel)
      ACT_EA_DIR: begin ea_hi_en = 1; ea_lo_en = 1; ea_val = {dp, d_eff}; end
      ACT_EA_H:   begin ea_hi_en = 1; ea_val = {d_eff, 8'd0}; end
      ACT_EA_L:   begin ea_lo_en = 1; ea_val = {8'd0, d_eff}; end
      ACT_TMP_H:  begin tm_hi_en = 1; tm_val = {d_eff, 8'd0}; end
      ACT_TMP_L:  begin tm_lo_en = 1; tm_val = {8'd0, d_eff}; end
      ACT_EA_FROM_TMP: begin ea_hi_en = 1; ea_lo_en = 1; ea_val = tmp; end
      ACT_ALU8: begin
        case (u_fn)
          F_AND, F_BIT: lres = rv8 & d_eff;
          F_EOR: lres = rv8 ^ d_eff;
          F_OR:  lres = rv8 | d_eff;
          F_LD:  lres = d_eff;
          default: lres = res[7:0];
        endcase
        f_en = 1; f_16 = 0;
        case (u_fn)
          F_SUB, F_CMP, F_SBC: begin f_cb = cc; f_mask = CC_N|CC_Z|CC_V|CC_C; f_a = {8'd0, rv8}; f_b = {8'd0, d_eff}; f_r = res; end
          F_ADC, F_ADD:        begin f_cb = cc; f_mask = CC_H|CC_N|CC_Z|CC_V|CC_C; f_a = {8'd0, rv8}; f_b = {8'd0, d_eff}; f_r = res; end
          default:             begin f_cb = cc & ~CC_V; f_mask = CC_N|CC_Z; f_a = 16'd0; f_b = {8'd0, rv8}; f_r = {9'd0, lres}; end
        endcase
        if (u_fn != F_CMP && u_fn != F_BIT) begin w1_en = 1; w1_hi = 0; w1_sel = u_reg; w1_val = {8'd0, lres}; end
      end
      ACT_ST8: begin f_en = 1; f_cb = cc & ~CC_V; f_mask = CC_N|CC_Z; f_b = {8'd0, rv8}; f_r = {9'd0, rv8}; end
      ACT_RMW_RD, ACT_RMW_REG: begin
        rst_ = 1'b1; rr = 9'd0; f_en = 1; f_cb = cc; f_mask = CC_N|CC_Z; f_a = 16'd0; f_b = 16'd0;
        case (fnr)
          F_NEG: begin rr = res[8:0]; f_mask = CC_N|CC_Z|CC_V|CC_C; f_b = {8'd0, vin}; f_r = res; end
          F_COM: begin rr = {1'b0, ~vin}; f_cb = (cc & ~CC_V) | CC_C; end
          F_LSR: begin rr = {2'b0, vin[7:1]}; f_cb = (cc & ~CC_C) | {7'd0, vin[0]}; end
          F_ROR: begin rr = {1'b0, cc[0], vin[7:1]}; f_cb = (cc & ~CC_C) | {7'd0, vin[0]}; end
          F_ASR: begin rr = {1'b0, vin[7], vin[7:1]}; f_cb = (cc & ~(CC_C|CC_H)) | {7'd0, vin[0]} | (vin[4] ? CC_H : 8'd0); end
          F_ASL: begin rr = res[8:0]; f_mask = CC_H|CC_N|CC_Z|CC_V|CC_C; f_a = {8'd0, vin}; f_b = {8'd0, vin}; f_r = res; end
          F_ROL: begin rr = {vin, cc[0]}; f_cb = (cc & ~CC_C) | (vin[7] ? CC_C : 8'd0); f_mask = CC_N|CC_Z|CC_V; f_a = {8'd0, vin}; f_b = {8'd0, vin}; end
          F_DEC, F_INC: begin rr = res[8:0]; f_mask = CC_N|CC_Z|CC_V; f_a = {8'd0, vin}; f_b = 16'd1; f_r = res; end
          F_XDEC: begin rr = res[8:0]; f_cb = (cc & ~CC_C) | ((vin != 8'd0) ? CC_C : 8'd0); f_mask = CC_N|CC_Z|CC_V; f_a = {8'd0, vin}; f_b = 16'd1; f_r = res; end
          F_TST: begin rst_ = 1'b0; rr = {1'b0, vin}; f_cb = cc & ~CC_V; end
          F_CLR: begin rr = 9'd0; f_cb = cc & ~(CC_N|CC_V|CC_C); f_mask = CC_Z; end
          default: begin rr = {1'b0, vin}; f_en = 0; end
        endcase
        if (!(fnr == F_NEG || fnr == F_ASL || fnr == F_DEC || fnr == F_INC || fnr == F_XDEC)) begin
          f_r = {8'd0, rr}; if (fnr != F_COM && fnr != F_LSR && fnr != F_ROR && fnr != F_ASR && fnr != F_ROL && fnr != F_TST && fnr != F_CLR) f_en = 0;
          if (fnr != F_ROL && fnr != F_CLR && fnr != F_TST) f_b = {8'd0, rr[7:0]};
          if (fnr == F_TST) f_b = {8'd0, vin};
        end
        if (act_sel == ACT_RMW_RD) begin tm_lo_en = 1; tm_val = {8'd0, rr[7:0]}; end
        else if (rst_) begin w1_en = 1; w1_hi = 0; w1_sel = u_reg; w1_val = {8'd0, rr[7:0]}; end
      end
      ACT_LD16H: begin w1_en = 1; w1_lo = 0; w1_sel = u_reg; w1_val = {d_eff, 8'd0}; end
      ACT_LD16L: begin
        w1_en = 1; w1_hi = 0; w1_sel = u_reg; w1_val = {8'd0, d_eff};
        f_en = 1; f_16 = 1; f_cb = cc & ~CC_V; f_mask = CC_N|CC_Z; f_b = {rv[15:8], d_eff}; f_r = {1'b0, rv[15:8], d_eff};
      end
      ACT_ALU16: begin
        f_en = 1; f_16 = 1; f_mask = CC_N|CC_Z|CC_V|CC_C; f_a = rv; f_b = t16; f_r = res;
        if (u_fn == F_ADD || u_fn == F_SUB) begin w1_en = 1; w1_sel = u_reg; w1_val = res[15:0]; end
      end
      ACT_ST16: begin f_en = 1; f_16 = 1; f_cb = cc & ~CC_V; f_mask = CC_N|CC_Z; f_b = rv; f_r = {1'b0, rv}; end
      ACT_LEA: begin
        w1_en = 1; w1_sel = u_reg; w1_val = ea;
        if (u_reg == R_X || u_reg == R_Y) begin f_en = 1; f_16 = 1; f_mask = CC_Z; f_b = ea; f_r = {1'b0, ea}; end
      end
      ACT_IDX_PB: begin
        tm_hi_en = 1; tm_lo_en = 1;
        if (!d_eff[7]) tm_val = res[15:0];
        else case (pbc)
          4'h0, 4'h1, 4'h4: tm_val = iv;
          4'h2, 4'h3, 4'h5, 4'h6, 4'hB: tm_val = res[15:0];
          default: tm_val = 16'd0;
        endcase
        if (d_eff[7] && pbc <= 4'h3) begin w2_en = 1; w2_sel = 4'd3 + {2'd0, d_eff[6:5]}; w2_val = res[15:0]; end
      end
      ACT_IDX_OFF8, ACT_IDX_OFF16, ACT_IDX_PCREL8, ACT_IDX_PCREL16: begin tm_hi_en = 1; tm_lo_en = 1; tm_val = res[15:0]; end
      ACT_JMP: begin w1_en = 1; w1_sel = R_PC; w1_val = ea; end
      ACT_BRANCH: if (cnd) begin w1_en = 1; w1_sel = R_PC; w1_val = res[15:0]; end
      ACT_LB_ADD: if (br_taken) begin w1_en = 1; w1_sel = R_PC; w1_val = res[15:0]; end
      ACT_BSR_EA, ACT_LBSR_EA: begin ea_hi_en = 1; ea_lo_en = 1; ea_val = res[15:0]; end
      ACT_SP_DEC, ACT_PUSH_STEP: begin w2_en = 1; w2_sel = u_reg; w2_val = res[15:0]; end
      ACT_PULL_STEP: begin
        w2_en = 1; w2_sel = u_reg; w2_val = res[15:0];
        w1_en = 1; w1_hi = 0; w1_lo = 0; w1_val = {d_eff, d_eff};
        case (slot[3:0])
          0: begin w1_sel = R_CC; w1_lo = 1; end
          1: begin w1_sel = R_A;  w1_lo = 1; end
          2: begin w1_sel = R_B;  w1_lo = 1; end
          3: begin w1_sel = R_DP; w1_lo = 1; end
          4: begin w1_sel = R_X; w1_hi = 1; end
          5: begin w1_sel = R_X; w1_lo = 1; end
          6: begin w1_sel = R_Y; w1_hi = 1; end
          7: begin w1_sel = R_Y; w1_lo = 1; end
          8: begin w1_sel = (u_reg == R_S) ? R_U : R_S; w1_hi = 1; end
          9: begin w1_sel = (u_reg == R_S) ? R_U : R_S; w1_lo = 1; end
          10: begin w1_sel = R_PC; w1_hi = 1; end
          11: begin w1_sel = R_PC; w1_lo = 1; end
          default: w1_en = 0;
        endcase
      end
      ACT_RTI_CC: begin cd_en = 1; cd_val = d_eff; w2_en = 1; w2_sel = R_S; w2_val = res[15:0]; end
      ACT_DAA: begin
        w1_en = 1; w1_hi = 0; w1_sel = R_A; w1_val = {8'd0, res[7:0]};
        f_en = 1; f_cb = (cc & ~CC_V) | (res[8] ? CC_C : 8'd0); f_mask = CC_N|CC_Z; f_b = {8'd0, res[7:0]}; f_r = {9'd0, res[7:0]};
      end
      ACT_SEX: begin
        w1_en = 1; w1_hi = 0; w1_sel = R_A; w1_val = {8'd0, {8{b[7]}}};
        f_en = 1; f_16 = 1; f_mask = CC_N|CC_Z; f_b = sx_b; f_r = {1'b0, sx_b};
      end
      ACT_ABX: begin w1_en = 1; w1_sel = R_X; w1_val = res[15:0]; end
      ACT_MUL: begin
        mulv = a * b; w1_en = 1; w1_sel = R_D; w1_val = mulv;
        cd_en = 1; cd_val = (cc & ~(CC_Z|CC_C)) | ((mulv == 16'd0) ? CC_Z : 8'd0) | (mulv[7] ? CC_C : 8'd0);
      end
      ACT_ORCC:  begin cd_en = 1; cd_val = cc | d_eff; end
      ACT_ANDCC: begin cd_en = 1; cd_val = cc & d_eff; end
      ACT_TFR: begin w1_en = (tfr_code(d_eff[3:0]) != 4'd15); w1_sel = tfr_code(d_eff[3:0]); w1_val = tr1; end
      ACT_EXG: begin
        w1_en = (tfr_code(d_eff[3:0]) != 4'd15); w1_sel = tfr_code(d_eff[3:0]); w1_val = tr1;
        w2_en = (tfr_code(d_eff[7:4]) != 4'd15); w2_sel = tfr_code(d_eff[7:4]); w2_val = tr2;
      end
      ACT_SWI_ENT: begin cd_en = 1; cd_val = cc | CC_E; end
      ACT_SWI_FIN: if (u_fn == 5'd0) begin cd_en = 1; cd_val = cc | CC_I | CC_F; end
      ACT_INT_ENT: begin cd_en = 1; cd_val = (u_fn == 5'd1) ? (cc & ~CC_E) : (cc | CC_E); end
      ACT_INT_FIN: begin cd_en = 1; cd_val = cc | ((u_fn == 5'd2) ? CC_I : (CC_I | CC_F)); end
      ACT_CWAI_CC:  begin cd_en = 1; cd_val = cc & d_eff; end
      ACT_CWAI_ENT: begin cd_en = 1; cd_val = cc | CC_E; end
      ACT_CWAI_TAKE: begin cd_en = 1; cd_val = cc | ((irq_sel == 2'd3) ? CC_I : (CC_I | CC_F)); end
      ACT_VEC_H: begin w1_en = 1; w1_lo = 0; w1_sel = R_PC; w1_val = {d_eff, 8'd0}; end
      ACT_VEC_L: begin w1_en = 1; w1_hi = 0; w1_sel = R_PC; w1_val = {8'd0, d_eff}; end
      ACT_RESET_ENT: begin cd_en = 1; cd_val = cc | CC_I | CC_F; end
      default: ;
    endcase
  end
  wire [7:0] ccf = setf(f_cb, f_mask, f_a, f_b, f_r, f_16);

  // ---- 書き込みポートの適用（ポート 2 が優先）----
  function hit(input en, input [3:0] sel, input [3:0] tgt, input hi_part, input hi, input lo);
    hit = en && (sel == tgt) && (hi_part ? hi : lo);
  endfunction
  // 各バイトの書き込み有無と値
  wire a_w2 = w2_en && ((w2_sel == R_A && w2_lo) || (w2_sel == R_D && w2_hi));
  wire a_w1 = w1_en && ((w1_sel == R_A && w1_lo) || (w1_sel == R_D && w1_hi));
  wire [7:0] a_v2 = (w2_sel == R_D) ? w2_val[15:8] : w2_val[7:0];
  wire [7:0] a_v1 = (w1_sel == R_D) ? w1_val[15:8] : w1_val[7:0];
  wire b_w2 = w2_en && ((w2_sel == R_B || w2_sel == R_D) && w2_lo);
  wire b_w1 = w1_en && ((w1_sel == R_B || w1_sel == R_D) && w1_lo);

  task apply_act;
    begin
      // 汎用レジスタ
      if (a_w2) a <= a_v2; else if (a_w1) a <= a_v1;
      if (b_w2) b <= w2_val[7:0]; else if (b_w1) b <= w1_val[7:0];
      if (hit(w2_en, w2_sel, R_DP, 0, w2_hi, w2_lo)) dp <= w2_val[7:0]; else if (hit(w1_en, w1_sel, R_DP, 0, w1_hi, w1_lo)) dp <= w1_val[7:0];
      if (hit(w2_en, w2_sel, R_X, 1, w2_hi, w2_lo)) x[15:8] <= w2_val[15:8]; else if (hit(w1_en, w1_sel, R_X, 1, w1_hi, w1_lo)) x[15:8] <= w1_val[15:8];
      if (hit(w2_en, w2_sel, R_X, 0, w2_hi, w2_lo)) x[7:0] <= w2_val[7:0];   else if (hit(w1_en, w1_sel, R_X, 0, w1_hi, w1_lo)) x[7:0] <= w1_val[7:0];
      if (hit(w2_en, w2_sel, R_Y, 1, w2_hi, w2_lo)) y[15:8] <= w2_val[15:8]; else if (hit(w1_en, w1_sel, R_Y, 1, w1_hi, w1_lo)) y[15:8] <= w1_val[15:8];
      if (hit(w2_en, w2_sel, R_Y, 0, w2_hi, w2_lo)) y[7:0] <= w2_val[7:0];   else if (hit(w1_en, w1_sel, R_Y, 0, w1_hi, w1_lo)) y[7:0] <= w1_val[7:0];
      if (hit(w2_en, w2_sel, R_U, 1, w2_hi, w2_lo)) u[15:8] <= w2_val[15:8]; else if (hit(w1_en, w1_sel, R_U, 1, w1_hi, w1_lo)) u[15:8] <= w1_val[15:8];
      if (hit(w2_en, w2_sel, R_U, 0, w2_hi, w2_lo)) u[7:0] <= w2_val[7:0];   else if (hit(w1_en, w1_sel, R_U, 0, w1_hi, w1_lo)) u[7:0] <= w1_val[7:0];
      if (hit(w2_en, w2_sel, R_S, 1, w2_hi, w2_lo)) s[15:8] <= w2_val[15:8]; else if (hit(w1_en, w1_sel, R_S, 1, w1_hi, w1_lo)) s[15:8] <= w1_val[15:8];
      if (hit(w2_en, w2_sel, R_S, 0, w2_hi, w2_lo)) s[7:0] <= w2_val[7:0];   else if (hit(w1_en, w1_sel, R_S, 0, w1_hi, w1_lo)) s[7:0] <= w1_val[7:0];
      if (hit(w2_en, w2_sel, R_PC, 1, w2_hi, w2_lo)) pc[15:8] <= w2_val[15:8]; else if (hit(w1_en, w1_sel, R_PC, 1, w1_hi, w1_lo)) pc[15:8] <= w1_val[15:8];
      if (hit(w2_en, w2_sel, R_PC, 0, w2_hi, w2_lo)) pc[7:0] <= w2_val[7:0];   else if (hit(w1_en, w1_sel, R_PC, 0, w1_hi, w1_lo)) pc[7:0] <= w1_val[7:0];
      // CC: フラグ計算 > 直接 > ポート
      if (f_en) cc <= ccf;
      else if (cd_en) cc <= cd_val;
      else if (hit(w2_en, w2_sel, R_CC, 0, w2_hi, w2_lo)) cc <= w2_val[7:0];
      else if (hit(w1_en, w1_sel, R_CC, 0, w1_hi, w1_lo)) cc <= w1_val[7:0];
      // pull の CC は slot0 のポート経由、RTI は直接
      if (ea_hi_en) ea[15:8] <= ea_val[15:8];
      if (ea_lo_en) ea[7:0]  <= ea_val[7:0];
      if (tm_hi_en) tmp[15:8] <= tm_val[15:8];
      if (tm_lo_en) tmp[7:0]  <= tm_val[7:0];
      // その他の状態
      case (act_sel)
        ACT_IDX_PB:      pb <= d_eff;
        ACT_LB_COND:     br_taken <= cnd;
        ACT_LD16L:       if (u_reg == R_S) lds_seen <= 1'b1;
        ACT_LEA:         if (u_reg == R_S) lds_seen <= 1'b1;
        ACT_TFR:         if (d_eff[3:0] == 4'd4) lds_seen <= 1'b1;
        ACT_PUSH_STEP, ACT_PULL_STEP: slot <= slot + 8'd1;
        ACT_SET_MASK:    begin mask <= d_eff; slot <= 8'd0; end
        ACT_SET_MASK_PC: begin mask <= 8'h80; slot <= 8'd0; end
        ACT_RTI_CC:      begin mask <= d_eff[7] ? 8'hFE : 8'h80; slot <= 8'd1; end
        ACT_SWI_ENT: begin
          mask <= 8'hFF; slot <= 8'd0;
          vec <= (u_fn == 5'd0) ? 16'hFFFA : (u_fn == 5'd1) ? 16'hFFF4 : 16'hFFF2;
        end
        ACT_INT_ENT: begin
          slot <= 8'd0;
          if (u_fn == 5'd0)      begin nmi_pend <= 1'b0; mask <= 8'hFF; vec <= 16'hFFFC; end
          else if (u_fn == 5'd1) begin mask <= 8'h81; vec <= 16'hFFF6; end
          else                   begin mask <= 8'hFF; vec <= 16'hFFF8; end
        end
        ACT_CWAI_ENT: begin mask <= 8'hFF; slot <= 8'd0; end
        ACT_CWAI_TAKE: begin
          if (irq_sel == 2'd1)      begin nmi_pend <= 1'b0; vec <= 16'hFFFC; end
          else if (irq_sel == 2'd2) vec <= 16'hFFF6;
          else                      vec <= 16'hFFF8;
        end
        ACT_RESET_ENT: begin dp <= 8'd0; vec <= 16'hFFFE; nmi_pend <= 1'b0; lds_seen <= 1'b0; after_int <= 1'b0; end
        default: ;
      endcase
    end
  endtask

  reg [15:0] cand_a;
  wire [2:0] pb_hi_idx = {1'b0, pb[5:4]};
  always @(posedge clk) begin
    case (st)
      S_IDLE: begin
        busy <= 1'b0;
        if (ce) begin
          busy <= 1'b1;
          d_eff <= din; irq_l <= irq_n; firq_l <= firq_n; nmi_l <= nmi_n; halt_l <= halt_n; reset_l <= reset_n;
          nmi_prev_n <= nmi_n;
          if (nmi_prev_n && !nmi_n && lds_seen) nmi_pend <= 1'b1;
          if (!reset_n) begin
            cc <= cc | CC_I | CC_F; dp <= 8'd0; nmi_pend <= 1'b0; lds_seen <= 1'b0; after_int <= 1'b0; page <= 2'd0;
            ua <= routes[RT_RESET][10:0]; in_chain <= 1'b1; d_eff <= 8'd0; st <= S_LDW;
          end else begin
            ua <= upc[10:0]; in_chain <= 1'b0; st <= S_LDW;
          end
        end
      end
      S_LDW: st <= S_LDX;                       // uop_q 取り込み待ち
      S_LDX: begin
        if (!in_chain) begin
          // 直前のバスサイクルを完了させる
          if (u_pcinc) begin pc <= pc + 16'd1; st <= S_PCI; end else st <= uadd(u_act0) ? S_P0 : S_A0;
        end else begin
          upc <= {5'd0, ua};
          if (!guard_ok) begin
            if (u_next == NX_SELF) begin ua <= ua + 11'd1; st <= S_LDW; end
            else st <= S_RES;
          end else begin
            if (u_guard == G_PUSH || u_guard == G_PULL) slot <= {4'd0, fslot};
            if (u_kind == K_NONE) st <= uadd(u_act0) ? S_P0 : S_A0; else st <= S_LIC0;
          end
        end
      end
      S_PCI: st <= uadd(u_act0) ? S_P0 : S_A0;
      S_P0: st <= S_A0;
      S_A0: begin apply_act; st <= uadd(u_act1) ? S_P1 : S_A1; end
      S_P1: st <= S_A1;
      S_A1: begin apply_act; st <= S_RES; end
      S_RES: begin
        in_chain <= 1'b1;
        case (u_next)
          NX_SEQ:  begin ua <= upc[10:0] + 11'd1; st <= S_LDW; d_eff <= 8'd0; end
          NX_SELF: begin ua <= upc[10:0]; st <= S_LDW; d_eff <= 8'd0; end
          NX_JMP:  begin ua <= u_tgt[10:0]; st <= S_LDW; d_eff <= 8'd0; end
          NX_RET:  begin ua <= link[10:0]; st <= S_LDW; d_eff <= 8'd0; end
          NX_END: begin
            d_eff <= 8'd0; st <= S_LDW;
            if (!halt_l) ua <= routes[RT_HALT][10:0];
            else if (irq_sel != 2'd0) begin
              after_int <= 1'b1;
              ua <= (irq_sel == 2'd1) ? routes[RT_NMI][10:0] : (irq_sel == 2'd2) ? routes[RT_FIRQ][10:0] : routes[RT_IRQ][10:0];
            end else begin
              page <= 2'd0; after_int <= 1'b0; ua <= routes[RT_FETCH][10:0];
            end
          end
          NX_IDX: begin
            d_eff <= 8'd0; st <= S_LDW;
            if (!pb[7]) ua <= routes[RT_IDX5][10:0];
            else ua <= routes[{1'b0, pb[4], pb[3:0]}][10:0];
          end
          NX_DISPATCH: begin
            if (d_eff == 8'h10 || d_eff == 8'h11) begin
              page <= (d_eff == 8'h10) ? 2'd1 : 2'd2; ua <= routes[RT_FETCH2][10:0]; d_eff <= 8'd0; st <= S_LDW;
            end else st <= S_EN1;
          end
          default: begin ua <= upc[10:0] + 11'd1; st <= S_LDW; d_eff <= 8'd0; end
        endcase
      end
      S_EN1: st <= S_EN2;
      S_EN2: begin
        if (!ent_q[32]) begin
          if (page != 2'd0) begin page <= 2'd0; st <= S_EN1; end
          else begin ua <= routes[RT_ILL][10:0]; d_eff <= 8'd0; st <= S_LDW; end
        end else begin
          link <= ent_q[31:16]; ua <= ent_q[10:0]; d_eff <= 8'd0; st <= S_LDW;
        end
      end
      // ---- LIC 先読み ----
      S_LIC0: begin
        lk <= 4'd0;
        if (u_next == NX_END) begin lic_r <= 1'b1; st <= S_BUS; end
        else if (u_next == NX_SEQ) begin lic_r <= 1'b0; ua <= upc[10:0] + 11'd1; st <= S_LCW; end
        else begin lic_r <= 1'b0; st <= S_BUS; end
      end
      S_LCW: st <= S_LCX;
      S_LCX: begin
        if (guard_ok && u_kind != K_NONE) st <= S_BUS;
        else if (u_next == NX_END) begin lic_r <= 1'b1; st <= S_BUS; end
        else if (u_next == NX_SEQ || (!guard_ok && u_next == NX_SELF)) begin
          lk <= lk + 4'd1;
          if (lk == 4'd7) st <= S_BUS; else begin ua <= ua + 11'd1; st <= S_LCW; end
        end else st <= S_BUS;
      end
      S_BUS: begin ua <= upc[10:0]; st <= S_BW; end
      S_BW: st <= S_BP;
      S_BP: st <= S_BX;
      S_BX: begin
        lic <= lic_r; bs <= u_bsba[1]; ba <= u_bsba[0];
        case (u_asel)
          A_PC:     addr <= pc;
          A_PC1:    addr <= res[15:0];
          A_FFFF:   addr <= 16'hFFFF;
          A_EA:     addr <= ea;
          A_EA1:    addr <= res[15:0];
          A_SP_DEC: addr <= res[15:0];
          A_SP:     addr <= spr;
          A_VEC:    addr <= vec;
          default:  addr <= res[15:0];
        endcase
        rw <= (u_kind != K_WR);
        vma <= (u_kind != K_IDLE);
        dout <= 8'hFF;
        if (u_kind == K_WR) begin
          case (u_wsel)
            W_TMPL:   dout <= tmp[7:0];
            W_REG8:   dout <= rv[7:0];
            W_REG16H: dout <= rv[15:8];
            W_REG16L: dout <= rv[7:0];
            W_PCL:    dout <= pc[7:0];
            W_PCH:    dout <= pc[15:8];
            W_STK: begin
              case (slot[3:0])
                0: dout <= pc[7:0];
                1: dout <= pc[15:8];
                2: dout <= (u_reg == R_S) ? u[7:0] : s[7:0];
                3: dout <= (u_reg == R_S) ? u[15:8] : s[15:8];
                4: dout <= y[7:0];
                5: dout <= y[15:8];
                6: dout <= x[7:0];
                7: dout <= x[15:8];
                8: dout <= dp;
                9: dout <= b;
                10: dout <= a;
                default: dout <= cc;
              endcase
            end
            default: ;
          endcase
        end
        busy <= 1'b0; st <= S_IDLE;
      end
      default: st <= S_IDLE;
    endcase
  end

  // 電源投入時の値（C の core_init / mc_cpu_power_on）
  initial begin
    a = 0; b = 0; dp = 0; cc = CC_I | CC_F; pb = 0; mask = 0; slot = 0;
    x = 0; y = 0; u = 0; s = 0; pc = 0; tmp = 0; ea = 0; vec = 0; link = 0; page = 0;
    br_taken = 0; lds_seen = 0; nmi_pend = 0; nmi_prev_n = 1; after_int = 0;
    addr = 16'hFFFF; dout = 8'hFF; rw = 1; vma = 0; lic = 0; bs = 0; ba = 0; busy = 0; unimpl = 0;
    st = S_IDLE; in_chain = 0; lic_r = 0; lk = 0; ua = 0; d_eff = 0;
  end
endmodule

// ---------------------------------------------------------------------------
// マイクロ ROM（2 読み出しポート。BSRAM の 2 ポートで 2 コアが共有する）
module ucode_rom #(parameter UCODE_FILE = "ucode_v0.1.hex", parameter ENTRY_FILE = "entry_v0.1.hex")(
  input  wire clk,
  input  wire [10:0] ua_a, output reg [51:0] uop_a, input wire [9:0] en_a, output reg [39:0] ent_a,
  input  wire [10:0] ua_b, output reg [51:0] uop_b, input wire [9:0] en_b, output reg [39:0] ent_b);
  reg [51:0] uop_rom [0:2047];
  reg [39:0] ent_rom [0:767];
  initial begin $readmemh(UCODE_FILE, uop_rom); $readmemh(ENTRY_FILE, ent_rom); end
  always @(posedge clk) begin uop_a <= uop_rom[ua_a]; ent_a <= ent_rom[en_a]; end
  always @(posedge clk) begin uop_b <= uop_rom[ua_b]; ent_b <= ent_rom[en_b]; end
endmodule

// ---------------------------------------------------------------------------
// 単独用ラッパ（v0.3 の mc6809u と同じ端子・パラメータ）
module mc6809u #(
  parameter UCODE_FILE  = "ucode_v0.1.hex",
  parameter ENTRY_FILE  = "entry_v0.1.hex",
  parameter ROUTES_FILE = "routes_v0.1.hex"
)(
  input  wire        clk, input wire ce, input wire [7:0] din,
  input  wire        irq_n, firq_n, nmi_n, halt_n, reset_n,
  output wire [15:0] addr, output wire [7:0] dout, output wire rw, vma, lic, bs, ba, busy, unimpl,
  output wire [15:0] o_upc, o_pc, o_x, o_y, o_u, o_s,
  output wire [7:0]  o_a, o_b, o_dp, o_cc);
  wire [10:0] ua; wire [51:0] uq; wire [9:0] ea; wire [39:0] eq;
  ucode_rom #(.UCODE_FILE(UCODE_FILE), .ENTRY_FILE(ENTRY_FILE)) rom(.clk(clk), .ua_a(ua), .uop_a(uq), .en_a(ea), .ent_a(eq),
      .ua_b(11'd0), .uop_b(), .en_b(10'd0), .ent_b());
  mc6809u_core #(.ROUTES_FILE(ROUTES_FILE)) core(.clk(clk), .ce(ce), .din(din), .irq_n(irq_n), .firq_n(firq_n), .nmi_n(nmi_n), .halt_n(halt_n), .reset_n(reset_n),
      .addr(addr), .dout(dout), .rw(rw), .vma(vma), .lic(lic), .bs(bs), .ba(ba), .busy(busy), .unimpl(unimpl),
      .ua_o(ua), .uop_q(uq), .en_addr_o(ea), .ent_q(eq),
      .o_upc(o_upc), .o_pc(o_pc), .o_x(o_x), .o_y(o_y), .o_u(o_u), .o_s(o_s), .o_a(o_a), .o_b(o_b), .o_dp(o_dp), .o_cc(o_cc));
endmodule
