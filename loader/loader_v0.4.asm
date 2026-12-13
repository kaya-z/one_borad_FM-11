; loader_v0.4.asm  版: 0.4（v0.3 から: 設定キー TIMING を FDC_FAST に改名（レジスタ番号 3 のまま。bit0 = 1 で FDC の待ちなし）。作成: 2026-12-13）
; loader_v0.3.asm  版: 0.3（v0.2 から: FAT のセクタ・キャッシュを追加。NEXT_CL が 1 クラスタごとに FAT を 1 セクタ読み直していたため、20MB の HD0.IMG のエクステント表作成に約 50 秒かかった。同じセクタなら読み直さない）/ 旧版 0.2・0.1  作成: 2026-12-06  ライセンス: MIT
; ワンボード FM-11 AD2+ の起動ローダ（メイン CPU、ローダ・モードで動く 6809 プログラム）。MC6809 の命令のみ。
; 設計: docs/FM11AD2P_boot_loader_design_v0.2.md、docs/FM11AD2P_loader_design_v0.3.md（レジスタ・マップ）
; アセンブル: tools/as09_v0.1.py loader/loader_v0.1.asm -o loader.rom --base 0xF000 --size 4096 --fill 0xFF
; 規約: `<` は直接ページ（DP = 0）。キャリー = 1 はエラー。SD は SDHC/SDXC のみ（ブロック・アドレス）。
;
; ストリーマ（ST_*）のハードウェア規則:
;   窓 0..5 は書き込み先アドレスのポインタが GO をまたいで増え続け、CRC32 も累積する（LOADPTR/CLRCRC で初期化）。
;   窓 6（ローダのセクタ・バッファ $1000-$11FF）は GO のたびに先頭から書き、CRC には含めない。
;   GO: SD の 512 バイトのデータ（トークン $FE の直後）を取り込む。先頭の ST_CNT バイトだけを窓へ書き（CRC も同じ範囲）、
;       残りと 2 バイトの CRC16 は読み捨てる。

        ORG $F000

SPI_DATA  EQU $E000
SPI_STAT  EQU $E001
SPI_CTRL  EQU $E002
ST_CTRL   EQU $E020
ST_DST    EQU $E021
ST_AH     EQU $E022
ST_AL     EQU $E023
ST_CH     EQU $E024
ST_CL     EQU $E025
ST_CRC    EQU $E026
EX_FILE   EQU $E040
EX_IDX    EQU $E041
EX_LBA    EQU $E042
EX_NS     EQU $E046
EX_COMMIT EQU $E048
EX_CLEAR  EQU $E049
CFG       EQU $E060
FD0_TYPE  EQU $E070
FD1_TYPE  EQU $E071
HD_TYPE   EQU $E072
STATUS    EQU $E080
DONE      EQU $E081
SECBUF    EQU $1000
SCREEN    EQU $2000
SCRSIZE   EQU 2000

; ---- 作業変数（ゼロページ）----
V_LBA     EQU $00
V_FAT     EQU $04
V_DATA    EQU $08
V_ROOT    EQU $0C
V_SPC     EQU $10
V_CL      EQU $11
V_FCL     EQU $15
V_FSIZE   EQU $19
V_REM     EQU $1D
V_TMP     EQU $21
V_TMP2    EQU $25
V_ARG     EQU $29
V_SCNT    EQU $2D
V_CURSOR  EQU $2E
V_COL     EQU $30
V_DST     EQU $31
V_EXN     EQU $32
V_EXLBA   EQU $33
V_EXNS    EQU $37
V_FILE    EQU $39
V_ERR     EQU $3A
V_NAME    EQU $3B
V_PREV    EQU $3D
V_CNT     EQU $41
V_PART    EQU $43
V_END     EQU $47
V_KEY     EQU $49
V_ENT     EQU $51
V_CSEC    EQU $60          ; 直前に SECBUF へ読んだ FAT セクタの LBA（4 バイト）。V_CVAL = 1 のとき有効
V_CVAL    EQU $64

; ============================================================
RESET   LDS #$0FFF
        CLRA
        TFR A,DP
        LDX #SCREEN
        LDD #$2020
CLS1    STD ,X++
        CMPX #SCREEN+SCRSIZE
        BNE CLS1
        LDX #SCREEN
        STX <V_CURSOR
        CLR <V_COL
        LDA #$01
        STA STATUS
        LDX #MSG_BANNER
        JSR PRINT
        JSR NEWLN
        JSR SD_INIT
        LBCS E_SD
        LDX #MSG_SDOK
        JSR PRINT
        JSR NEWLN
        JSR MOUNT
        LBCS E_FAT
        LDX #MSG_FATOK
        JSR PRINT
        JSR NEWLN
        ; ---- 必須/任意の ROM ----
        LDU #FILES
MA1     TST ,U
        LBEQ MA9
        LEAX ,U
        JSR PRNAME
        LEAX ,U
        JSR FIND
        BCC MA2
        LDA 12,U              ; フラグ bit0 = 任意
        ANDA #$01
        BNE MA_OPT
        LDX #MSG_NOFILE
        LDA #$04
        JMP FAIL
MA_OPT  LDX #MSG_NONE
        JSR PRINT
        JSR NEWLN
        BRA MA8
MA2     ; サイズ検査
        LDD <V_FSIZE
        CMPD 13,U
        BNE MA_SZ
        LDD <V_FSIZE+2
        CMPD 15,U
        BEQ MA3
MA_SZ   LDX #MSG_SIZE
        LDA #$05
        JMP FAIL
MA3     LDA 11,U
        STA <V_DST
        JSR LOAD_FILE
        BCC MA4
        LDX #MSG_SDERR
        LDA #$02
        JMP FAIL
MA4     LDX #MSG_CRC
        JSR PRINT
        JSR GETCRC
        LDX #V_TMP
        JSR PHEX32
        ; 期待 CRC が 0 以外なら比較
        LDD 17,U
        BNE MA5
        LDD 19,U
        BEQ MA7
MA5     LDD <V_TMP
        CMPD 17,U
        BNE MA6
        LDD <V_TMP+2
        CMPD 19,U
        BNE MA6
        LDX #MSG_OK
        JSR PRINT
        BRA MA7
MA6     LDX #MSG_DIFF
        JSR PRINT
MA7     JSR NEWLN
MA8     LEAU 21,U
        LBRA MA1
MA9     ; ---- ドライブ ----
        LDU #DRIVES
DR1     TST ,U
        BEQ DR9
        LEAX ,U
        JSR PRNAME
        LDA 11,U
        STA <V_FILE
        LEAX ,U
        JSR FIND
        BCC DR2
        LDX #MSG_NOTREADY
        JSR PRINT
        JSR NEWLN
        BRA DR8
DR2     JSR BUILD_EXTENTS
        BCC DR3
        LDX #MSG_FRAG
        LDA #$06
        JMP FAIL
DR3     JSR SETTYPE
        LDX #MSG_EXT
        JSR PRINT
        LDA <V_EXN
        JSR PHEX8
        LDX #MSG_TYPE
        JSR PRINT
        LDA <V_FILE
        JSR GETTYPE
        JSR PHEX8
        JSR NEWLN
DR8     LEAU 12,U
        BRA DR1
DR9     ; ---- 設定ファイル ----
        LDX #N_CFG
        JSR PRNAME
        LDX #N_CFG
        JSR FIND
        BCC CF1
        LDX #MSG_DEFAULT
        JSR PRINT
        JSR NEWLN
        BRA FIN
CF1     JSR READ_CFG
        BCS FIN
        JSR PARSE_CFG
        LDX #MSG_OK
        JSR PRINT
        JSR NEWLN
FIN     LDA #$10
        STA STATUS
        LDX #MSG_BOOT
        JSR PRINT
        LDA #$01
        STA DONE
HALT    BRA HALT

; ---- エラー: A = 状態コード、X = メッセージ ----
E_SD    LDX #MSG_SDFAIL
        LDA #$02
        BRA FAIL
E_FAT   LDX #MSG_FATFAIL
        LDA #$03
FAIL    STA STATUS
        JSR PRINT
        JSR NEWLN
FL1     BRA FL1

; ============================================================
; SPI / SD
; ============================================================
SPI     STA SPI_DATA
SP1     LDA SPI_STAT
        ANDA #$01
        BNE SP1
        LDA SPI_DATA
        RTS

ARG_ZERO CLR <V_ARG
        CLR <V_ARG+1
        CLR <V_ARG+2
        CLR <V_ARG+3
        RTS

; A = コマンド番号、V_ARG = 引数、B = CRC。戻り A = R1（$FF = 応答なし）
SD_CMD  ORA #$40
        JSR SPI
        LDA <V_ARG
        JSR SPI
        LDA <V_ARG+1
        JSR SPI
        LDA <V_ARG+2
        JSR SPI
        LDA <V_ARG+3
        JSR SPI
        TFR B,A
        JSR SPI
        LDB #16
SC1     LDA #$FF
        JSR SPI
        BPL SC2
        DECB
        BNE SC1
SC2     RTS

SD_INIT CLR SPI_CTRL
        LDB #10
SI1     LDA #$FF
        JSR SPI
        DECB
        BNE SI1
        LDA #$01
        STA SPI_CTRL
        LDY #16
SI2     JSR ARG_ZERO
        LDA #0
        LDB #$95
        JSR SD_CMD
        CMPA #$01
        BEQ SI3
        LEAY -1,Y
        BNE SI2
        BRA SI_ERR
SI3     JSR ARG_ZERO
        LDA #$01
        STA <V_ARG+2
        LDA #$AA
        STA <V_ARG+3
        LDA #8
        LDB #$87
        JSR SD_CMD
        CMPA #$01
        BNE SI_ERR
        LDB #4
SI4     LDA #$FF
        JSR SPI
        DECB
        BNE SI4
        LDY #2000
SI5     JSR ARG_ZERO
        LDA #55
        LDB #$FF
        JSR SD_CMD
        JSR ARG_ZERO
        LDA #$40
        STA <V_ARG
        LDA #41
        LDB #$FF
        JSR SD_CMD
        TSTA
        BEQ SI6
        LEAY -1,Y
        BNE SI5
        BRA SI_ERR
SI6     JSR ARG_ZERO
        LDA #58
        LDB #$FF
        JSR SD_CMD
        TSTA
        BNE SI_ERR
        LDA #$FF
        JSR SPI
        PSHS A
        LDB #3
SI7     LDA #$FF
        JSR SPI
        DECB
        BNE SI7
        PULS A
        BITA #$40
        BEQ SI_ERR
        LDA #$03
        STA SPI_CTRL
        ANDCC #$FE
        RTS
SI_ERR  ORCC #$01
        RTS

; 窓 6・先頭 512 バイト
SEL6    LDA #6
        STA ST_DST
        LDA #2
        STA ST_CH
        CLR ST_CL
        RTS

; V_LBA のブロックを読み、ストリーマへ流す（窓/ポインタ/カウントは設定済み）
RD_SEC  CLR <V_CVAL        ; SECBUF を上書きするので FAT キャッシュは無効にする
        LDD <V_LBA
        STD <V_ARG
        LDD <V_LBA+2
        STD <V_ARG+2
        LDA #17
        LDB #$FF
        JSR SD_CMD
        TSTA
        BNE RS_ERR
        LDX #0
RS1     LDA #$FF
        JSR SPI
        CMPA #$FE
        BEQ RS2
        LEAX -1,X
        BNE RS1
        BRA RS_ERR
RS2     LDA #$01
        STA ST_CTRL
RS3     LDA ST_CTRL
        ANDA #$01
        BNE RS3
        LDA #$FF
        JSR SPI
        ANDCC #$FE
        RTS
RS_ERR  ORCC #$01
        RTS

; ============================================================
; 32 ビット演算（ビッグ・エンディアン）。X = 先、Y = 元
; ============================================================
ADD32   LDA 3,X
        ADDA 3,Y
        STA 3,X
        LDA 2,X
        ADCA 2,Y
        STA 2,X
        LDA 1,X
        ADCA 1,Y
        STA 1,X
        LDA ,X
        ADCA ,Y
        STA ,X
        RTS

INC32   INC 3,X
        BNE I32E
        INC 2,X
        BNE I32E
        INC 1,X
        BNE I32E
        INC ,X
I32E    RTS

DEC32   TST 3,X
        BNE D3
        TST 2,X
        BNE D2
        TST 1,X
        BNE D1
        DEC ,X
D1      DEC 1,X
D2      DEC 2,X
D3      DEC 3,X
        RTS

INC_LBA LDX #V_LBA
        BRA INC32

; ============================================================
; FAT32
; ============================================================
MOUNT   LDD #0
        STD <V_LBA
        STD <V_LBA+2
        JSR SEL6
        JSR RD_SEC
        LBCS MT_ERR
        LDD SECBUF+510
        CMPD #$55AA
        LBNE MT_ERR
        LDA SECBUF
        CMPA #$EB
        BEQ MT_BPB
        CMPA #$E9
        BEQ MT_BPB
        LDA SECBUF+450
        CMPA #$0B
        BEQ MT_P
        CMPA #$0C
        LBNE MT_ERR
MT_P    LDA SECBUF+457
        STA <V_PART
        LDA SECBUF+456
        STA <V_PART+1
        LDA SECBUF+455
        STA <V_PART+2
        LDA SECBUF+454
        STA <V_PART+3
        LDD <V_PART
        STD <V_LBA
        LDD <V_PART+2
        STD <V_LBA+2
        JSR SEL6
        JSR RD_SEC
        LBCS MT_ERR
        BRA MT_B2
MT_BPB  LDD #0
        STD <V_PART
        STD <V_PART+2
MT_B2   LDA SECBUF+11
        BNE MT_ERR
        LDA SECBUF+12
        CMPA #$02
        BNE MT_ERR
        LDA SECBUF+82
        CMPA #'F'
        BNE MT_ERR
        LDA SECBUF+13
        BEQ MT_ERR
        STA <V_SPC
        ; V_FAT = V_PART + 予約セクタ数
        LDD <V_PART
        STD <V_FAT
        LDD <V_PART+2
        STD <V_FAT+2
        CLR <V_TMP
        CLR <V_TMP+1
        LDA SECBUF+15
        STA <V_TMP+2
        LDA SECBUF+14
        STA <V_TMP+3
        LDX #V_FAT
        LDY #V_TMP
        JSR ADD32
        ; V_DATA = V_FAT + FAT 数 × FAT サイズ
        LDD <V_FAT
        STD <V_DATA
        LDD <V_FAT+2
        STD <V_DATA+2
        LDA SECBUF+39
        STA <V_TMP
        LDA SECBUF+38
        STA <V_TMP+1
        LDA SECBUF+37
        STA <V_TMP+2
        LDA SECBUF+36
        STA <V_TMP+3
        LDB SECBUF+16
        BEQ MT_ERR
MT1     PSHS B
        LDX #V_DATA
        LDY #V_TMP
        JSR ADD32
        PULS B
        DECB
        BNE MT1
        ; ルート・クラスタ
        LDA SECBUF+47
        STA <V_ROOT
        LDA SECBUF+46
        STA <V_ROOT+1
        LDA SECBUF+45
        STA <V_ROOT+2
        LDA SECBUF+44
        STA <V_ROOT+3
        ANDCC #$FE
        RTS
MT_ERR  ORCC #$01
        RTS

; V_CL → V_LBA（クラスタの先頭セクタ）
CL2LBA  LDD <V_CL
        STD <V_TMP
        LDD <V_CL+2
        STD <V_TMP+2
        LDX #V_TMP
        JSR DEC32
        LDX #V_TMP
        JSR DEC32
        LDA <V_SPC
CL1     LSRA
        BEQ CL2
        ASL <V_TMP+3
        ROL <V_TMP+2
        ROL <V_TMP+1
        ROL <V_TMP
        BRA CL1
CL2     LDD <V_DATA
        STD <V_LBA
        LDD <V_DATA+2
        STD <V_LBA+2
        LDX #V_LBA
        LDY #V_TMP
        JMP ADD32

; V_CL ← チェーンの次のクラスタ。キャリー = 1: 終わり（V_ERR = 0）または SD エラー（V_ERR = 1）
NEXT_CL CLR <V_ERR
        LDD <V_CL
        STD <V_TMP
        LDD <V_CL+2
        STD <V_TMP+2
        ASL <V_TMP+3
        ROL <V_TMP+2
        ROL <V_TMP+1
        ROL <V_TMP
        CLR <V_TMP2
        LDA <V_TMP
        STA <V_TMP2+1
        LDA <V_TMP+1
        STA <V_TMP2+2
        LDA <V_TMP+2
        STA <V_TMP2+3
        LDD <V_FAT
        STD <V_LBA
        LDD <V_FAT+2
        STD <V_LBA+2
        LDX #V_LBA
        LDY #V_TMP2
        JSR ADD32
        TST <V_CVAL            ; FAT キャッシュ: 同じセクタなら読み直さない
        BEQ NC0
        LDD <V_LBA
        CMPD <V_CSEC
        BNE NC0
        LDD <V_LBA+2
        CMPD <V_CSEC+2
        BEQ NC1
NC0     JSR SEL6
        JSR RD_SEC
        BCC NC0A
        LDA #$01
        STA <V_ERR
        ORCC #$01
        RTS
NC0A    LDD <V_LBA
        STD <V_CSEC
        LDD <V_LBA+2
        STD <V_CSEC+2
        LDA #$01
        STA <V_CVAL
NC1     LDB <V_CL+3
        ANDB #$7F
        CLRA
        ASLB
        ROLA
        ASLB
        ROLA
        ADDD #SECBUF
        TFR D,X
        LDA 3,X
        ANDA #$0F
        STA <V_CL
        LDA 2,X
        STA <V_CL+1
        LDA 1,X
        STA <V_CL+2
        LDA ,X
        STA <V_CL+3
        ; 終端: >= $0FFFFFF8
        LDA <V_CL
        CMPA #$0F
        BNE NC2
        LDA <V_CL+1
        CMPA #$FF
        BNE NC2
        LDA <V_CL+2
        CMPA #$FF
        BNE NC2
        LDA <V_CL+3
        CMPA #$F8
        BHS NC_END
NC2     ; 無効（< 2）
        LDD <V_CL
        BNE NC3
        LDD <V_CL+2
        CMPD #2
        BLO NC_END
NC3     ANDCC #$FE
        RTS
NC_END  ORCC #$01
        RTS

; X = 11 バイトの名前。ルート・ディレクトリを探す。見つかれば V_FCL/V_FSIZE。キャリー = 1: 無い（V_ERR = 0）/ SD エラー（V_ERR = 1）
FIND    STX <V_NAME
        LDD <V_ROOT
        STD <V_CL
        LDD <V_ROOT+2
        STD <V_CL+2
FD1     JSR CL2LBA
        LDA <V_SPC
        STA <V_SCNT
FD2     JSR SEL6
        JSR RD_SEC
        BCC FD2A
        LDA #$01
        STA <V_ERR
        ORCC #$01
        RTS
FD2A    LDX #SECBUF
FD3     LDA ,X
        BEQ FD_NF
        CMPA #$E5
        BEQ FD5
        LDA 11,X
        ANDA #$0F
        CMPA #$0F
        BEQ FD5
        LDY <V_NAME
        LDB #11
        PSHS X
FD4     LDA ,X+
        CMPA ,Y+
        BNE FD4N
        DECB
        BNE FD4
        PULS X
        BRA FD_FOUND
FD4N    PULS X
FD5     LEAX 32,X
        CMPX #SECBUF+512
        BNE FD3
        JSR INC_LBA
        DEC <V_SCNT
        BNE FD2
        JSR NEXT_CL
        BCS FD_NF2
        BRA FD1
FD_NF   CLR <V_ERR
FD_NF2  ORCC #$01
        RTS
FD_FOUND LDA 21,X
        STA <V_FCL
        LDA 20,X
        STA <V_FCL+1
        LDA 27,X
        STA <V_FCL+2
        LDA 26,X
        STA <V_FCL+3
        LDA 31,X
        STA <V_FSIZE
        LDA 30,X
        STA <V_FSIZE+1
        LDA 29,X
        STA <V_FSIZE+2
        LDA 28,X
        STA <V_FSIZE+3
        ANDCC #$FE
        RTS

; V_FCL/V_FSIZE のファイルを、窓 V_DST へ読み込む
LOAD_FILE LDD <V_FSIZE
        STD <V_REM
        LDD <V_FSIZE+2
        STD <V_REM+2
        LDD <V_FCL
        STD <V_CL
        LDD <V_FCL+2
        STD <V_CL+2
        LDA <V_DST
        STA ST_DST
        CLR ST_AH
        CLR ST_AL
        LDA #$06                ; LOADPTR | CLRCRC
        STA ST_CTRL
LF1     JSR CL2LBA
        LDA <V_SPC
        STA <V_SCNT
LF2     LDD <V_REM
        BNE LF3
        LDD <V_REM+2
        BEQ LF_DONE
LF3     LDD <V_REM
        BNE LF4
        LDA <V_REM+2
        CMPA #2
        BHS LF4
        LDD <V_REM+2
        BRA LF5
LF4     LDD #512
LF5     STA ST_CH
        STB ST_CL
        STD <V_CNT
        LDA <V_DST
        STA ST_DST
        JSR RD_SEC
        BCS LF_ERR
        LDD <V_REM+2
        SUBD <V_CNT
        STD <V_REM+2
        BCC LF6
        LDD <V_REM
        SUBD #1
        STD <V_REM
LF6     JSR INC_LBA
        DEC <V_SCNT
        BNE LF2
        LDD <V_REM
        BNE LF7
        LDD <V_REM+2
        BEQ LF_DONE
LF7     JSR NEXT_CL
        BCS LF_ERR
        BRA LF1
LF_DONE ANDCC #$FE
        RTS
LF_ERR  ORCC #$01
        RTS

; ストリーマの CRC32 を V_TMP へ
GETCRC  LDA ST_CRC
        STA <V_TMP
        LDA ST_CRC+1
        STA <V_TMP+1
        LDA ST_CRC+2
        STA <V_TMP+2
        LDA ST_CRC+3
        STA <V_TMP+3
        RTS

; ---- エクステント ----
BUILD_EXTENTS
        LDA <V_FILE
        STA EX_FILE
        STA EX_CLEAR
        CLR <V_EXN
        LDD <V_FCL
        STD <V_CL
        LDD <V_FCL+2
        STD <V_CL+2
        JSR CL2LBA
        LDD <V_LBA
        STD <V_EXLBA
        LDD <V_LBA+2
        STD <V_EXLBA+2
        CLRA
        LDB <V_SPC
        STD <V_EXNS
BL1     LDD <V_CL
        STD <V_PREV
        LDD <V_CL+2
        STD <V_PREV+2
        JSR NEXT_CL
        BCS BL_END
        LDX #V_PREV
        JSR INC32
        LDD <V_CL
        CMPD <V_PREV
        BNE BL_BRK
        LDD <V_CL+2
        CMPD <V_PREV+2
        BNE BL_BRK
        CLRA
        LDB <V_SPC
        ADDD <V_EXNS
        STD <V_EXNS
        BRA BL1
BL_BRK  JSR EXT_COMMIT
        BCS BL_ERR
        JSR CL2LBA
        LDD <V_LBA
        STD <V_EXLBA
        LDD <V_LBA+2
        STD <V_EXLBA+2
        CLRA
        LDB <V_SPC
        STD <V_EXNS
        BRA BL1
BL_END  LDA <V_ERR
        BNE BL_ERR
        JMP EXT_COMMIT
BL_ERR  ORCC #$01
        RTS

EXT_COMMIT LDA <V_EXN
        CMPA #8
        BHS EC_ERR
        STA EX_IDX
        LDA <V_EXLBA
        STA EX_LBA
        LDA <V_EXLBA+1
        STA EX_LBA+1
        LDA <V_EXLBA+2
        STA EX_LBA+2
        LDA <V_EXLBA+3
        STA EX_LBA+3
        LDA <V_EXNS
        STA EX_NS
        LDA <V_EXNS+1
        STA EX_NS+1
        STA EX_COMMIT
        INC <V_EXN
        ANDCC #$FE
        RTS
EC_ERR  ORCC #$01
        RTS

; V_FILE に対し、V_FSIZE からドライブ種別コードを決めて書く（FD: 1 = 2HD 256、HD: $0C。不明 = 0）
SETTYPE LDA <V_FILE
        CMPA #2
        BEQ ST_HD
        LDD <V_FSIZE
        CMPD #$000F
        BNE ST_UNK
        LDD <V_FSIZE+2
        CMPD #$9700
        BNE ST_UNK
        LDB #1
        BRA ST_SET
ST_HD   LDD <V_FSIZE
        CMPD #$013B
        BNE ST_UNK
        LDD <V_FSIZE+2
        BNE ST_UNK
        LDB #$0C
        BRA ST_SET
ST_UNK  CLRB
ST_SET  LDA <V_FILE
        BEQ ST0
        CMPA #1
        BEQ ST1
        STB HD_TYPE
        RTS
ST0     STB FD0_TYPE
        RTS
ST1     STB FD1_TYPE
        RTS

GETTYPE CMPA #0
        BEQ GT0
        CMPA #1
        BEQ GT1
        LDA HD_TYPE
        RTS
GT0     LDA FD0_TYPE
        RTS
GT1     LDA FD1_TYPE
        RTS

; ---- FM11.CFG ----
READ_CFG LDD <V_FCL
        STD <V_CL
        LDD <V_FCL+2
        STD <V_CL+2
        JSR CL2LBA
        JSR SEL6
        JSR RD_SEC
        BCS RC_ERR
        LDD <V_FSIZE
        BNE RC1
        LDD <V_FSIZE+2
        CMPD #512
        BLS RC2
RC1     LDD #512
        BRA RC3
RC2     LDD <V_FSIZE+2
RC3     ADDD #SECBUF
        STD <V_END
        ANDCC #$FE
        RTS
RC_ERR  ORCC #$01
        RTS

PARSE_CFG LDX #SECBUF
PC0     CMPX <V_END
        LBHS PC_DONE
        LDA ,X
        CMPA #' '
        LBLS PC_NEXT
        CMPA #'#'
        LBEQ PC_EOL
        ; キー（最大 8 文字）を V_KEY へ（大文字、空白埋め）
        LDY #V_KEY
        LDB #8
PCK0    LDA #' '
        STA ,Y+
        DECB
        BNE PCK0
        LDY #V_KEY
        LDB #8
PCK1    CMPX <V_END
        LBHS PC_DONE
        LDA ,X
        CMPA #'='
        BEQ PCK3
        CMPA #' '
        LBLS PC_EOL
        CMPA #'a'
        BLO PCK2
        CMPA #'z'
        BHI PCK2
        SUBA #$20
PCK2    TSTB
        BEQ PCK2B
        STA ,Y+
        DECB
PCK2B   LEAX 1,X
        BRA PCK1
PCK3    LEAX 1,X                ; '=' の次
        ; 値（10 進 / $16進）→ D（下位バイトを使う）
        LDD #0
        STD <V_TMP
        CMPX <V_END
        LBHS PC_DONE
        LDA ,X
        CMPA #'$'
        BNE PCD0
        LEAX 1,X
PCH0    CMPX <V_END
        BHS PCV
        LDA ,X
        JSR HEXV
        BCS PCV
        PSHS A
        LDA <V_TMP+1
        ASLA
        ASLA
        ASLA
        ASLA
        ORA ,S+
        STA <V_TMP+1
        LEAX 1,X
        BRA PCH0
PCD0    CMPX <V_END
        BHS PCV
        LDA ,X
        SUBA #'0'
        CMPA #9
        BHI PCV
        PSHS A
        LDA <V_TMP+1
        LDB #10
        MUL
        ADDB ,S+
        STB <V_TMP+1
        LEAX 1,X
        BRA PCD0
PCV     ; キー表を探す
        PSHS X
        LDU #KEYS
PCV1    TST ,U
        BEQ PCV9
        LDY #V_KEY
        LDB #8
        PSHS U
PCV2    LDA ,U+
        CMPA ,Y+
        BNE PCV3
        DECB
        BNE PCV2
        LDB ,U                  ; レジスタ番号
        PULS U
        LDX #CFG
        ABX
        LDA <V_TMP+1
        STA ,X
        BRA PCV9
PCV3    PULS U
        LEAU 9,U
        BRA PCV1
PCV9    PULS X
PC_EOL  CMPX <V_END
        BHS PC_DONE
        LDA ,X+
        CMPA #$0A
        BNE PC_EOL
        LBRA PC0
PC_NEXT LEAX 1,X
        LBRA PC0
PC_DONE RTS

; A = 文字 → A = 値、キャリー = 1: 16 進数でない
HEXV    CMPA #'0'
        BLO HX_NO
        CMPA #'9'
        BLS HX_DEC
        CMPA #'a'
        BLO HX1
        SUBA #$20
HX1     CMPA #'A'
        BLO HX_NO
        CMPA #'F'
        BHI HX_NO
        SUBA #'A'-10
        ANDCC #$FE
        RTS
HX_DEC  SUBA #'0'
        ANDCC #$FE
        RTS
HX_NO   ORCC #$01
        RTS

; ============================================================
; 表示
; ============================================================
PUTC    CMPA #$0A
        BEQ NEWLN
        PSHS X
        LDX <V_CURSOR
        STA ,X+
        INC <V_COL
        LDA <V_COL
        CMPA #80
        BNE PT1
        CLR <V_COL
PT1     CMPX #SCREEN+SCRSIZE
        BLO PT2
        LDX #SCREEN
PT2     STX <V_CURSOR
        PULS X
        RTS

NEWLN   PSHS A,B,X
        LDB #80
        SUBB <V_COL
        LDX <V_CURSOR
        ABX
        CLR <V_COL
        CMPX #SCREEN+SCRSIZE
        BLO NL1
        LDX #SCREEN
NL1     STX <V_CURSOR
        PULS A,B,X
        RTS

PRINT   LDA ,X+
        BEQ PR1
        JSR PUTC
        BRA PRINT
PR1     RTS

; X = 11 バイト名 → "NAME.EXT " を表示
PRNAME  LDB #8
PN1     LDA ,X+
        CMPA #' '
        BEQ PN2
        JSR PUTC
PN2     DECB
        BNE PN1
        LDA #'.'
        JSR PUTC
        LDB #3
PN3     LDA ,X+
        CMPA #' '
        BEQ PN4
        JSR PUTC
PN4     DECB
        BNE PN3
        LDA #' '
        JMP PUTC

PHEX8   PSHS A
        LSRA
        LSRA
        LSRA
        LSRA
        JSR PH1
        PULS A
        ANDA #$0F
PH1     ADDA #'0'
        CMPA #'9'
        BLS PH2
        ADDA #7
PH2     JMP PUTC

PHEX32  LDB #4
PX1     LDA ,X+
        JSR PHEX8
        DECB
        BNE PX1
        RTS

; ============================================================
; データ
; ============================================================
; 名前(11) 窓(1) フラグ(1: bit0 = 任意) サイズ(4) 期待 CRC32(4)  ※ CRC 0 = 比較しない
FILES   FCC "BOOT    ROM"
        FCB 0,0
        FDB $0000,$1000
        FDB $3416,$74C8
        FCC "SUBSYSE ROM"
        FCB 1,0
        FDB $0000,$1000
        FDB $AC2E,$9EC0
        FCC "SUBSYS  ROM"
        FCB 2,0
        FDB $0000,$4000
        FDB $FD5F,$AE89
        FCC "KANJI   IMG"
        FCB 3,0
        FDB $0004,$0000
        FDB $0000,$0000
        FCC "ANK     ROM"
        FCB 4,1
        FDB $0000,$1000
        FDB $0000,$0000
        FCB 0

; 名前(11) ファイル番号(1)
DRIVES  FCC "FD0     IMG"
        FCB 0
        FCC "FD1     IMG"
        FCB 1
        FCC "HD0     IMG"
        FCB 2
        FCB 0

N_CFG   FCC "FM11    CFG"

; 設定キー: 名前(8) レジスタ番号(1)
KEYS    FCC "DIP     "
        FCB 0
        FCC "MODE    "
        FCB 1
        FCC "MEM     "
        FCB 2
        FCC "FDC_FAST"
        FCB 3
        FCC "BAUD_RS "
        FCB 4
        FCC "BAUD_KB "
        FCB 5
        FCC "DEL     "
        FCB 6
        FCC "BREAK   "
        FCB 7
        FCC "PACE    "
        FCB 8
        FCB 0

MSG_BANNER  FCZ "FM-11 LOADER v0.1"
MSG_SDOK    FCZ "SD CARD OK"
MSG_FATOK   FCZ "FAT32 OK"
MSG_SDFAIL  FCZ "SD CARD NOT READY"
MSG_FATFAIL FCZ "FAT32 NOT FOUND"
MSG_NOFILE  FCZ "FILE NOT FOUND"
MSG_NONE    FCZ "(NONE)"
MSG_SIZE    FCZ "WRONG SIZE"
MSG_SDERR   FCZ "SD READ ERROR"
MSG_CRC     FCZ "CRC "
MSG_OK      FCZ " OK"
MSG_DIFF    FCZ " (DIFFERENT)"
MSG_NOTREADY FCZ "NOT READY"
MSG_FRAG    FCZ "FRAGMENTED"
MSG_EXT     FCZ "EXTENTS "
MSG_TYPE    FCZ " TYPE "
MSG_DEFAULT FCZ "DEFAULTS"
MSG_BOOT    FCZ "BOOTING"

; ---- ベクタ ----
        ORG $FFFE
        FDB RESET
