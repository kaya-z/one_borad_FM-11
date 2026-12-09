// kbd_decode_v0.1.sv  版: 0.1  作成: 2026-12-08  ライセンス: MIT
// USB シリアルから来たバイト列を FM-11 キーコード（16 ビット）に変換する。
//  0x00-0x7E そのまま / 0x7F = BS(DEL_AS_BS=1) か DEL キー / 0x80 以上は捨てる
//  ESC 単独（TMO_CLKS 内に続きが無い）= 0x001B
//  ESC [ A/B/C/D = 上/下/右/左、H = HOME、F = EL(End)、n~ = 1 HOME,2 INS,3 DEL,4 EL,5 CLS(PgUp),6 DUP(PgDn),
//        11-15,17-21,23,24 ~ = PF1-PF12（xterm）。修飾 ESC [ 1;2A = SHIFT(0x20)、1;5A = CTRL(0x40) を OR する
//  ESC O P/Q/R/S = PF1-PF4、ESC O A-D/H/F = 矢印・HOME・EL
//  0xFE hi lo = 生のキーコード {hi,lo}（BREAK 0x0201 など）。コードは エミュレータ KeyCode.h に準拠
//  ESC の直後に ESC [ O 以外が来たら ESC を出してからそのバイトを通常処理する
module kbd_decode #(parameter DEL_AS_BS = 1, parameter TMO_CLKS = 2700000, parameter [8:0] BRK_BYTE = 9'h100) (
    input  wire clk, input wire rst_n, input wire [7:0] rb, input wire rv,
    output reg  dv, output reg [15:0] dc);
    localparam IDLE=0, ESC=1, CSI=2, SS3=3, RAW1=4, RAW2=5, EMIT2=6;
    reg [2:0] st; reg [21:0] tmo; reg [7:0] p1, p2; reg inp2; reg [7:0] hi, pend; reg pendv;
    wire tmo_hit = (tmo == TMO_CLKS);
    function [15:0] fkey(input [7:0] n);   // CSI n~ / PF 番号
        case (n)
            8'd1: fkey = 16'h0115; 8'd2: fkey = 16'h0110; 8'd3: fkey = 16'h0114; 8'd4: fkey = 16'h0112; 8'd5: fkey = 16'h0111; 8'd6: fkey = 16'h0113;
            8'd11: fkey = 16'h0101; 8'd12: fkey = 16'h0102; 8'd13: fkey = 16'h0103; 8'd14: fkey = 16'h0104; 8'd15: fkey = 16'h0105;
            8'd17: fkey = 16'h0106; 8'd18: fkey = 16'h0107; 8'd19: fkey = 16'h0108; 8'd20: fkey = 16'h0109; 8'd21: fkey = 16'h010A;
            8'd23: fkey = 16'h010B; 8'd24: fkey = 16'h010C; default: fkey = 16'h0000;
        endcase
    endfunction
    function [15:0] akey(input [7:0] c);   // 最終バイトが英字のとき
        case (c)
            "A": akey = 16'h0116; "B": akey = 16'h0117; "C": akey = 16'h0119; "D": akey = 16'h0118; "H": akey = 16'h0115; "F": akey = 16'h0112;
            "P": akey = 16'h0101; "Q": akey = 16'h0102; "R": akey = 16'h0103; "S": akey = 16'h0104; default: akey = 16'h0000;
        endcase
    endfunction
    wire [15:0] md = (p2 == 8'd2) ? 16'h0020 : (p2 == 8'd5) ? 16'h0040 : 16'h0000;
    task direct(input [7:0] b);
        begin
            if ({1'b0, b} == BRK_BYTE) begin dv <= 1; dc <= 16'h0201; end
            else if (b == 8'h7F) begin dv <= 1; dc <= DEL_AS_BS ? 16'h0008 : 16'h0114; end
            else if (!b[7]) begin dv <= 1; dc <= {8'h00, b}; end
        end
    endtask
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin st <= IDLE; tmo <= 0; p1 <= 0; p2 <= 0; inp2 <= 0; hi <= 0; pend <= 0; pendv <= 0; dv <= 0; dc <= 0; end
        else begin
            dv <= 0;
            if (st != IDLE) tmo <= tmo + 22'd1;
            case (st)
            IDLE: if (rv) begin
                tmo <= 0; p1 <= 0; p2 <= 0; inp2 <= 0;
                if (rb == 8'h1B) st <= ESC;
                else if (rb == 8'hFE) st <= RAW1;
                else direct(rb);
            end
            ESC: if (rv) begin
                tmo <= 0;
                if (rb == "[") st <= CSI;
                else if (rb == "O") st <= SS3;
                else begin dv <= 1; dc <= 16'h001B; pend <= rb; pendv <= 1; st <= EMIT2; end   // ESC + 別のバイト
            end else if (tmo_hit) begin dv <= 1; dc <= 16'h001B; st <= IDLE; end
            EMIT2: begin if (pendv && pend != 8'h1B) direct(pend); pendv <= 0; st <= IDLE; end
            CSI: if (rv) begin
                tmo <= 0;
                if (rb >= "0" && rb <= "9") begin if (inp2) p2 <= p2 * 8'd10 + (rb - "0"); else p1 <= p1 * 8'd10 + (rb - "0"); end
                else if (rb == ";") inp2 <= 1;
                else begin
                    if (rb == "~") begin if (fkey(p1) != 16'h0) begin dv <= 1; dc <= fkey(p1) | md; end end
                    else if (akey(rb) != 16'h0) begin dv <= 1; dc <= akey(rb) | md; end
                    st <= IDLE;
                end
            end else if (tmo_hit) st <= IDLE;
            SS3: if (rv) begin if (akey(rb) != 16'h0) begin dv <= 1; dc <= akey(rb); end st <= IDLE; end
                 else if (tmo_hit) st <= IDLE;
            RAW1: if (rv) begin hi <= rb; tmo <= 0; st <= RAW2; end else if (tmo_hit) st <= IDLE;
            RAW2: if (rv) begin dv <= 1; dc <= {hi, rb}; st <= IDLE; end else if (tmo_hit) st <= IDLE;
            default: st <= IDLE;
            endcase
        end
    end
endmodule
