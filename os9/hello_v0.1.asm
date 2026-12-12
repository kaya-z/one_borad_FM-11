; hello_v0.1.asm  版: 0.1  作成: 2026-12-12  ライセンス: MIT
; CP/M-80 の試験プログラム: 文字列を BDOS 9 で表示し、BDOS 1 で 1 文字読み、BDOS 2 で返し、終了する
        ORG     0100H
        LD      DE,MSG
        LD      C,9
        CALL    5
        LD      C,1
        CALL    5            ; 1 文字入力（エコー付き）
        LD      E,A
        LD      C,2
        CALL    5            ; もう一度出力
        LD      DE,MSG2
        LD      C,9
        CALL    5
        RET                  ; 番地 0（ウォームブート）へ
MSG:    DB      'Hello from Z80 CP/M',13,10,'press a key: $'
MSG2:   DB      13,10,'bye',13,10,'$'
        END
