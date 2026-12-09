; subio_v0.1.asm  版: 0.1  作成: 2026-12-06  ライセンス: MIT
; サブ CPU 側のキーボード（$AFE4/$AFEC/$AFED）と漢字 ROM（$AFF4-$AFF7）の試験。サブ ROM2（$C000）に置く。
; 結果: $9F80-$9F87 = 漢字 G=$021 の (左,右) x4、$9F88/$9F89 = G=$1001 の (左,右)、$9F8A = 17 回目の $AFF6（0 になる）、
;       $9F90-$9F93 = キー 2 つ（上位,下位）x2、$9F9F = $AA（完了）
        ORG  $C000
START   LDS  #$9E00
        CLR  $AFF4
        LDA  #$21
        STA  $AFF5          ; G = $021
        LDX  #$9F80
        LDB  #4
K1      LDA  $AFF6
        STA  ,X+
        LDA  $AFF7
        STA  ,X+
        DECB
        BNE  K1
        LDA  #$10
        STA  $AFF4
        LDA  #$01
        STA  $AFF5          ; G = $1001（第二水準）
        LDA  $AFF6
        STA  ,X+
        LDA  $AFF7
        STA  ,X+
        CLR  $AFF4
        LDA  #$21
        STA  $AFF5
        LDB  #16
K2      LDA  $AFF6
        DECB
        BNE  K2
        LDA  $AFF6          ; 17 回目 = 0
        STA  ,X+
        ; ---- キー 2 つ ----
KW1     LDA  $AFE4
        ANDA #$01
        BEQ  KW1
        LDA  $AFEC
        STA  $9F90
        LDA  $AFED          ; 次のキーの取り出しを起動
        STA  $9F91
KW2     LDA  $AFE4
        ANDA #$01
        BEQ  KW2
        LDA  $AFEC
        STA  $9F92
        LDA  $AFED
        STA  $9F93
        LDA  #$AA
        STA  $9F9F
DONE    BRA  DONE
        ORG  $FFFE
        FDB  START
