// mc6809u_v0.1.v  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// サブ CPU 用 マイクロコード方式 MC6809 コア（S2: 骨格）。設計: docs/FM11AD2P_subcpu_core_design_v0.1.md
// 仕様の基準: RTL-sim の C モデル mc6809.c / mc6809_ucode.c（ユーザーの MIT 作品。cpu_step() と 1 対 1 に対応）。
// 動作: `ce` を 1 クロック与えるたびに、C モデルの E 立ち下がり 1 回分（1 バスサイクル）を、複数クロックの FSM で実行する。
//       処理中は busy=1。busy が 0 に戻った時点で、バス出力・レジスタが C モデルの Q と一致する。
// S2 で実装した ACT: NOP IR EA_DIR EA_H EA_L TMP_H TMP_L EA_FROM_TMP ALU8 ST8 JMP BRANCH LB_COND LB_ADD VEC_H VEC_L RESET_ENT。
//       それ以外は未実装（unimpl が立つ。S3 で実装）。
`include "ucode_defs_v0.1.vh"
module mc6809u #(
  parameter UCODE_FILE  = "ucode_v0.1.hex",
  parameter ENTRY_FILE  = "entry_v0.1.hex",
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
  // 観測用（テストベンチ）
  output wire [15:0] o_upc, o_pc, o_x, o_y, o_u, o_s,
  output wire [7:0]  o_a, o_b, o_dp, o_cc
);
  // ---------------- ROM ----------------
  reg [51:0] uop_rom [0:2047];
  reg [39:0] ent_rom [0:767];
  reg [15:0] routes  [0:63];
  reg [15:0] upc;
  initial begin
    $readmemh(UCODE_FILE, uop_rom);
    $readmemh(ENTRY_FILE, ent_rom);
    $readmemh(ROUTES_FILE, routes);
    upc = routes[40];
  end
  localparam RT_IDX5 = 32, RT_FETCH = 33, RT_FETCH2 = 34, RT_ILL = 35, RT_VEC = 36,
             RT_NMI = 37, RT_FIRQ = 38, RT_IRQ = 39, RT_RESET = 40, RT_HALT = 41;

  reg [10:0] ua;                 // マイクロ ROM アドレス
  reg [51:0] uop_q;
  reg [39:0] ent_q;
  always @(posedge clk) uop_q <= uop_rom[ua];
  reg [1:0] page;
  reg [7:0] d_eff;
  wire [9:0] en_addr = {page, d_eff};
  always @(posedge clk) ent_q <= ent_rom[en_addr];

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
  reg [7:0]  a, b, dp, cc, ir, pb, mask, slot;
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

  // ガード（true = 実行する。WAIT 系は true = 待ち続ける）
  wire guard_ok =
      (u_guard == G_ALWAYS)     ? 1'b1 :
      (u_guard == G_PUSH)       ? (find_slot(1'b1, mask, slot) < 12) :
      (u_guard == G_PULL)       ? (find_slot(1'b0, mask, slot) < 12) :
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
  // ---- RMW 8 ビット: {st, cc, result} ----
  function [16:0] rmw8(input [4:0] fn0, input [7:0] v, input [7:0] c);
    reg [4:0] fn; reg [8:0] r; reg [7:0] cn; reg st; reg [7:0] r8; reg cin;
    begin
      fn = fn0; st = 1'b1; cn = c; r = 9'd0;
      if (fn == F_XNC) fn = c[0] ? F_COM : F_NEG;
      cin = c[0];
      case (fn)
        F_NEG: begin r = 9'd0 - {1'b0, v}; cn = setf(c, CC_N|CC_Z|CC_V|CC_C, 16'd0, {8'd0, v}, {8'd0, r}, 1'b0); end
        F_COM: begin r = {1'b0, ~v}; cn = setf((c & ~CC_V) | CC_C, CC_N|CC_Z, 16'd0, {8'd0, r[7:0]}, {8'd0, r}, 1'b0); end
        F_LSR: begin r = {2'b0, v[7:1]}; cn = setf((c & ~CC_C) | {7'd0, v[0]}, CC_N|CC_Z, 16'd0, {8'd0, r[7:0]}, {8'd0, r}, 1'b0); end
        F_ROR: begin r = {1'b0, cin, v[7:1]}; cn = setf((c & ~CC_C) | {7'd0, v[0]}, CC_N|CC_Z, 16'd0, {8'd0, r[7:0]}, {8'd0, r}, 1'b0); end
        F_ASR: begin r = {1'b0, v[7], v[7:1]};
                     cn = setf((c & ~(CC_C|CC_H)) | {7'd0, v[0]} | (v[4] ? CC_H : 8'd0), CC_N|CC_Z, 16'd0, {8'd0, r[7:0]}, {8'd0, r}, 1'b0); end
        F_ASL: begin r = {v, 1'b0}; cn = setf(c, CC_H|CC_N|CC_Z|CC_V|CC_C, {8'd0, v}, {8'd0, v}, {8'd0, r}, 1'b0); end
        F_ROL: begin r = {v, cin}; cn = setf((c & ~CC_C) | (v[7] ? CC_C : 8'd0), CC_N|CC_Z|CC_V, {8'd0, v}, {8'd0, v}, {8'd0, r}, 1'b0); end
        F_DEC: begin r = {1'b0, v} - 9'd1; cn = setf(c, CC_N|CC_Z|CC_V, {8'd0, v}, 16'd1, {8'd0, r}, 1'b0); end
        F_INC: begin r = {1'b0, v} + 9'd1; cn = setf(c, CC_N|CC_Z|CC_V, {8'd0, v}, 16'd1, {8'd0, r}, 1'b0); end
        F_XDEC: begin r = {1'b0, v} - 9'd1; cn = setf((c & ~CC_C) | ((v != 8'd0) ? CC_C : 8'd0), CC_N|CC_Z|CC_V, {8'd0, v}, 16'd1, {8'd0, r}, 1'b0); end
        F_TST: begin st = 1'b0; r = {1'b0, v}; cn = setf(c & ~CC_V, CC_N|CC_Z, 16'd0, {8'd0, v}, {8'd0, r}, 1'b0); end
        F_CLR: begin r = 9'd0; cn = (c & ~(CC_N|CC_V|CC_C)) | CC_Z; end
        default: begin r = {1'b0, v}; end
      endcase
      r8 = r[7:0];
      rmw8 = {st, cn, r8};
    end
  endfunction
  // ---- TFR/EXG レジスタ読み出し ----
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
  task tfr_write(input [3:0] nib, input [15:0] v);
    case (nib)
      4'd0: begin a <= v[15:8]; b <= v[7:0]; end
      4'd1: x <= v;  4'd2: y <= v;  4'd3: u <= v;  4'd4: s <= v;  4'd5: pc <= v;
      4'd8: a <= v[7:0];  4'd9: b <= v[7:0];  4'd10: cc <= v[7:0];  4'd11: dp <= v[7:0];
      default: ;
    endcase
  endtask
  task wr16(input [3:0] r, input [15:0] v);
    case (r)
      R_A: a <= v[7:0];  R_B: b <= v[7:0];  R_D: begin a <= v[15:8]; b <= v[7:0]; end
      R_X: x <= v;  R_Y: y <= v;  R_U: u <= v;  R_S: s <= v;  R_PC: pc <= v;  R_CC: cc <= v[7:0];
      default: dp <= v[7:0];
    endcase
  endtask
  task wr_ireg(input [7:0] pbv, input [15:0] v);
    case (pbv[6:5]) 2'd0: x <= v; 2'd1: y <= v; 2'd2: u <= v; default: s <= v; endcase
  endtask

  // ---------------- FSM ----------------
  localparam S_IDLE = 0, S_LDW = 1, S_LDX = 2, S_PCI = 3, S_A0 = 4, S_A1 = 5, S_RES = 6, S_EN1 = 7, S_EN2 = 8,
             S_LIC0 = 9, S_LCW = 10, S_LCX = 11, S_BUS = 12, S_BW = 13, S_BX = 14;
  reg [3:0] st;
  reg in_chain, lic_r;
  reg [3:0] lk;

  // ACT の実行（1 クロック 1 つ。ブロッキング代入で CC を組み立てる）
  reg [15:0] iv, v16, t16; reg [16:0] rm; reg [7:0] cf;
  reg [7:0] t8; reg [16:0] r17; reg [7:0] ccn; reg [7:0] rv8;
  task do_act(input [5:0] act);
    begin
      case (act)
        ACT_NOP: ;
        ACT_IR: ir <= d_eff;
        ACT_EA_DIR: ea <= {dp, d_eff};
        ACT_EA_H: ea[15:8] <= d_eff;
        ACT_EA_L: ea[7:0] <= d_eff;
        ACT_TMP_H: tmp[15:8] <= d_eff;
        ACT_TMP_L: tmp[7:0] <= d_eff;
        ACT_EA_FROM_TMP: ea <= tmp;
        ACT_ALU8: begin
          rv8 = (u_reg == R_A) ? a : b;
          ccn = cc;
          case (u_fn)
            F_SUB, F_CMP: begin r17 = {9'd0, rv8} - {9'd0, d_eff}; ccn = setf(cc, CC_N|CC_Z|CC_V|CC_C, {8'd0, rv8}, {8'd0, d_eff}, r17, 1'b0); end
            F_SBC: begin r17 = {9'd0, rv8} - {9'd0, d_eff} - {16'd0, cc[0]}; ccn = setf(cc, CC_N|CC_Z|CC_V|CC_C, {8'd0, rv8}, {8'd0, d_eff}, r17, 1'b0); end
            F_AND, F_BIT: begin r17 = {9'd0, rv8 & d_eff}; ccn = setf(cc & ~CC_V, CC_N|CC_Z, 16'd0, {8'd0, rv8}, r17, 1'b0); end
            F_EOR: begin r17 = {9'd0, rv8 ^ d_eff}; ccn = setf(cc & ~CC_V, CC_N|CC_Z, 16'd0, {8'd0, rv8}, r17, 1'b0); end
            F_OR:  begin r17 = {9'd0, rv8 | d_eff}; ccn = setf(cc & ~CC_V, CC_N|CC_Z, 16'd0, {8'd0, rv8}, r17, 1'b0); end
            F_ADC: begin r17 = {9'd0, rv8} + {9'd0, d_eff} + {16'd0, cc[0]}; ccn = setf(cc, CC_H|CC_N|CC_Z|CC_V|CC_C, {8'd0, rv8}, {8'd0, d_eff}, r17, 1'b0); end
            F_ADD: begin r17 = {9'd0, rv8} + {9'd0, d_eff}; ccn = setf(cc, CC_H|CC_N|CC_Z|CC_V|CC_C, {8'd0, rv8}, {8'd0, d_eff}, r17, 1'b0); end
            F_LD:  begin r17 = {9'd0, d_eff}; ccn = setf(cc & ~CC_V, CC_N|CC_Z, 16'd0, {8'd0, d_eff}, r17, 1'b0); end
            default: ;
          endcase
          cc <= ccn;
          if (u_fn != F_CMP && u_fn != F_BIT) begin
            if (u_reg == R_A) a <= r17[7:0]; else b <= r17[7:0];
          end
        end
        ACT_ST8: begin
          rv8 = rd16(u_reg);
          r17 = {9'd0, rv8};
          cc <= setf(cc & ~CC_V, CC_N|CC_Z, 16'd0, {8'd0, rv8}, r17, 1'b0);
        end
        ACT_JMP: pc <= ea;
        ACT_BRANCH: if (cond_true(u_fn, cc)) pc <= pc + {{8{tmp[7]}}, tmp[7:0]};
        ACT_LB_COND: br_taken <= cond_true(u_fn, cc);
        ACT_LB_ADD: if (br_taken) pc <= pc + tmp;

        ACT_IDX_PB: begin
          pb <= d_eff; iv = ireg_of(d_eff);
          if (!d_eff[7]) tmp <= iv + {{11{d_eff[4]}}, d_eff[4:0]};
          else case (d_eff[3:0])
            4'h0: begin tmp <= iv; wr_ireg(d_eff, iv + 16'd1); end
            4'h1: begin tmp <= iv; wr_ireg(d_eff, iv + 16'd2); end
            4'h2: begin tmp <= iv - 16'd1; wr_ireg(d_eff, iv - 16'd1); end
            4'h3: begin tmp <= iv - 16'd2; wr_ireg(d_eff, iv - 16'd2); end
            4'h4: tmp <= iv;
            4'h5: tmp <= iv + {{8{b[7]}}, b};
            4'h6: tmp <= iv + {{8{a[7]}}, a};
            4'hB: tmp <= iv + {a, b};
            default: tmp <= 16'd0;
          endcase
        end
        ACT_IDX_OFF8:    tmp <= ireg_of(pb) + {{8{d_eff[7]}}, d_eff};
        ACT_IDX_OFF16:   tmp <= ireg_of(pb) + {tmp[15:8], d_eff};
        ACT_IDX_PCREL8:  tmp <= pc + {{8{d_eff[7]}}, d_eff};
        ACT_IDX_PCREL16: tmp <= pc + {tmp[15:8], d_eff};
        ACT_RMW_RD: begin rm = rmw8(u_fn, d_eff, cc); cc <= rm[15:8]; tmp[7:0] <= rm[7:0]; end
        ACT_RMW_REG: begin
          rm = rmw8(u_fn, (u_reg == R_A) ? a : b, cc); cc <= rm[15:8];
          if (rm[16]) begin if (u_reg == R_A) a <= rm[7:0]; else b <= rm[7:0]; end
        end
        ACT_LD16H: begin v16 = rd16(u_reg); wr16(u_reg, {d_eff, v16[7:0]}); end
        ACT_LD16L: begin
          v16 = rd16(u_reg); v16 = {v16[15:8], d_eff};
          wr16(u_reg, v16);
          cc <= setf(cc & ~CC_V, CC_N|CC_Z, 16'd0, v16, {1'b0, v16}, 1'b1);
          if (u_reg == R_S) lds_seen <= 1'b1;
        end
        ACT_ALU16: begin
          t16 = {tmp[15:8], d_eff}; v16 = rd16(u_reg);
          if (u_fn == F_ADD) begin
            r17 = {1'b0, v16} + {1'b0, t16}; cc <= setf(cc, CC_N|CC_Z|CC_V|CC_C, v16, t16, r17, 1'b1); wr16(u_reg, r17[15:0]);
          end else begin
            r17 = {1'b0, v16} - {1'b0, t16}; cc <= setf(cc, CC_N|CC_Z|CC_V|CC_C, v16, t16, r17, 1'b1);
            if (u_fn == F_SUB) wr16(u_reg, r17[15:0]);
          end
        end
        ACT_ST16: begin v16 = rd16(u_reg); cc <= setf(cc & ~CC_V, CC_N|CC_Z, 16'd0, v16, {1'b0, v16}, 1'b1); end
        ACT_LEA: begin
          wr16(u_reg, ea);
          if (u_reg == R_X || u_reg == R_Y) cc <= setf(cc, CC_Z, 16'd0, ea, {1'b0, ea}, 1'b1);
          if (u_reg == R_S) lds_seen <= 1'b1;
        end
        ACT_BSR_EA:  ea <= pc + {{8{tmp[7]}}, tmp[7:0]};
        ACT_LBSR_EA: ea <= pc + tmp;
        ACT_SP_DEC:  if (u_reg == R_U) u <= u - 16'd1; else s <= s - 16'd1;
        ACT_PUSH_STEP: begin
          if (u_reg == R_U) u <= u - 16'd1; else s <= s - 16'd1;
          slot <= slot + 8'd1;
        end
        ACT_PULL_STEP: begin
          case (slot[3:0])
            0: cc <= d_eff;  1: a <= d_eff;  2: b <= d_eff;  3: dp <= d_eff;
            4: x[15:8] <= d_eff;  5: x[7:0] <= d_eff;  6: y[15:8] <= d_eff;  7: y[7:0] <= d_eff;
            8: if (u_reg == R_S) u[15:8] <= d_eff; else s[15:8] <= d_eff;
            9: if (u_reg == R_S) u[7:0] <= d_eff; else s[7:0] <= d_eff;
            10: pc[15:8] <= d_eff;
            11: pc[7:0] <= d_eff;
            default: ;
          endcase
          if (u_reg == R_U) u <= u + 16'd1; else s <= s + 16'd1;
          slot <= slot + 8'd1;
        end
        ACT_SET_MASK:    begin mask <= d_eff; slot <= 8'd0; end
        ACT_SET_MASK_PC: begin mask <= 8'h80; slot <= 8'd0; end
        ACT_RTI_CC: begin cc <= d_eff; mask <= d_eff[7] ? 8'hFE : 8'h80; slot <= 8'd1; s <= s + 16'd1; end
        ACT_DAA: begin
          cf = 8'd0;
          if (a[3:0] > 4'd9 || cc[5]) cf = cf | 8'h06;
          if (a[7:4] > 4'h8 && a[3:0] > 4'd9) cf = cf | 8'h60;
          if (a[7:4] > 4'h9 || cc[0]) cf = cf | 8'h60;
          r17 = {9'd0, a} + {9'd0, cf};
          ccn = cc & ~CC_V; if (r17[8]) ccn = ccn | CC_C;
          a <= r17[7:0];
          cc <= setf(ccn, CC_N|CC_Z, 16'd0, {8'd0, r17[7:0]}, {8'd0, r17[8:0]}, 1'b0);
        end
        ACT_SEX: begin
          v16 = {{8{b[7]}}, b}; a <= v16[15:8];
          cc <= setf(cc, CC_N|CC_Z, 16'd0, v16, {1'b0, v16}, 1'b1);
        end
        ACT_ABX: x <= x + {8'd0, b};
        ACT_MUL: begin
          v16 = a * b; a <= v16[15:8]; b <= v16[7:0];
          cc <= (cc & ~(CC_Z|CC_C)) | ((v16 == 16'd0) ? CC_Z : 8'd0) | (v16[7] ? CC_C : 8'd0);
        end
        ACT_ORCC:  cc <= cc | d_eff;
        ACT_ANDCC: cc <= cc & d_eff;
        ACT_TFR: begin
          tfr_write(d_eff[3:0], tfr_read(d_eff[7:4], 1'b0));
          if (d_eff[3:0] == 4'd4) lds_seen <= 1'b1;
        end
        ACT_EXG: begin
          tfr_write(d_eff[3:0], tfr_read(d_eff[7:4], ~d_eff[7]));
          tfr_write(d_eff[7:4], tfr_read(d_eff[3:0], ~d_eff[7]));
        end
        ACT_SWI_ENT: begin
          cc <= cc | CC_E; mask <= 8'hFF; slot <= 8'd0;
          vec <= (u_fn == 5'd0) ? 16'hFFFA : (u_fn == 5'd1) ? 16'hFFF4 : 16'hFFF2;
        end
        ACT_SWI_FIN: if (u_fn == 5'd0) cc <= cc | CC_I | CC_F;
        ACT_INT_ENT: begin
          slot <= 8'd0;
          if (u_fn == 5'd0)      begin nmi_pend <= 1'b0; cc <= cc | CC_E; mask <= 8'hFF; vec <= 16'hFFFC; end
          else if (u_fn == 5'd1) begin cc <= cc & ~CC_E; mask <= 8'h81; vec <= 16'hFFF6; end
          else                   begin cc <= cc | CC_E; mask <= 8'hFF; vec <= 16'hFFF8; end
        end
        ACT_INT_FIN: cc <= cc | ((u_fn == 5'd2) ? CC_I : (CC_I | CC_F));
        ACT_CWAI_CC:  cc <= cc & d_eff;
        ACT_CWAI_ENT: begin cc <= cc | CC_E; mask <= 8'hFF; slot <= 8'd0; end
        ACT_CWAI_TAKE: begin
          if (irq_sel == 2'd1)      begin nmi_pend <= 1'b0; vec <= 16'hFFFC; cc <= cc | CC_I | CC_F; end
          else if (irq_sel == 2'd2) begin vec <= 16'hFFF6; cc <= cc | CC_I | CC_F; end
          else                      begin vec <= 16'hFFF8; cc <= cc | CC_I; end
        end
        ACT_VEC_H: pc[15:8] <= d_eff;
        ACT_VEC_L: pc[7:0] <= d_eff;
        ACT_RESET_ENT: begin
          cc <= cc | CC_I | CC_F; dp <= 8'd0; vec <= 16'hFFFE;
          nmi_pend <= 1'b0; lds_seen <= 1'b0; after_int <= 1'b0;
        end
        default: unimpl <= 1'b1;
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
          if (u_pcinc) begin pc <= pc + 16'd1; st <= S_PCI; end else st <= S_A0;
        end else begin
          upc <= {5'd0, ua};
          if (!guard_ok) begin
            if (u_next == NX_SELF) begin ua <= ua + 11'd1; st <= S_LDW; end
            else st <= S_RES;
          end else begin
            if (u_guard == G_PUSH) slot <= {4'd0, find_slot(1'b1, mask, slot)};
            else if (u_guard == G_PULL) slot <= {4'd0, find_slot(1'b0, mask, slot)};
            if (u_kind == K_NONE) st <= S_A0; else st <= S_LIC0;
          end
        end
      end
      S_PCI: st <= S_A0;
      S_A0: begin do_act(u_act0); st <= S_A1; end
      S_A1: begin do_act(u_act1); st <= S_RES; end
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
      S_BW: st <= S_BX;
      S_BX: begin
        lic <= lic_r; bs <= u_bsba[1]; ba <= u_bsba[0];
        case (u_asel)
          A_PC:     addr <= pc;
          A_PC1:    addr <= pc + 16'd1;
          A_FFFF:   addr <= 16'hFFFF;
          A_EA:     addr <= ea;
          A_EA1:    addr <= ea + 16'd1;
          A_SP_DEC: addr <= spv(u_reg) - 16'd1;
          A_SP:     addr <= spv(u_reg);
          A_VEC:    addr <= vec;
          default:  addr <= vec + 16'd1;
        endcase
        rw <= (u_kind != K_WR);
        vma <= (u_kind != K_IDLE);
        dout <= 8'hFF;
        if (u_kind == K_WR) begin
          case (u_wsel)
            W_TMPL:   dout <= tmp[7:0];
            W_REG8:   dout <= rd16(u_reg);
            W_REG16H: dout <= rd16(u_reg) >> 8;
            W_REG16L: dout <= rd16(u_reg);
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
    a = 0; b = 0; dp = 0; cc = CC_I | CC_F; ir = 0; pb = 0; mask = 0; slot = 0;
    x = 0; y = 0; u = 0; s = 0; pc = 0; tmp = 0; ea = 0; vec = 0; link = 0; page = 0;
    br_taken = 0; lds_seen = 0; nmi_pend = 0; nmi_prev_n = 1; after_int = 0;
    addr = 16'hFFFF; dout = 8'hFF; rw = 1; vma = 0; lic = 0; bs = 0; ba = 0; busy = 0; unimpl = 0;
    st = S_IDLE; in_chain = 0; lic_r = 0; lk = 0; ua = 0; d_eff = 0;
  end
endmodule
