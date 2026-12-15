* subirq_v0.1.asm  版: 0.1  作成: 2026-12-14  fm11_sub の割り込み試験用のサブ ROM（$C000-$FFFF）。
* 試験台 tb_subirq_vl_v0.1.cpp が共有 RAM（$9F80-）でコマンドを渡す。
*   $9F80 = コマンド（1: $AFF3 を読んで $9F81 へ、2: BITA $AFE7、3: STA $AFE7、4: $AFE4 に $01 を書く）
*   $9F8F = コマンド完了の回数、$9F90 = IRQ 回数、$9F91 = FIRQ 回数、$9F92 = NMI 回数、$9F93 = FIRQ で読んだ $AFE4
        org     $C000
start   lds     #$9E00
        andcc   #$AF
main    ldb     $9F80
        beq     main
        clr     $9F80
        cmpb    #1
        bne     c2
        lda     $AFF3
        sta     $9F81
        bra     done
c2      cmpb    #2
        bne     c3
        bita    $AFE7
        bra     done
c3      cmpb    #3
        bne     c4
        sta     $AFE7
        bra     done
c4      cmpb    #4
        bne     done
        lda     #$01
        sta     $AFE4
done    inc     $9F8F
        bra     main
irq     bita    $AFE5
        inc     $9F90
        rti
firq    pshs    a
        lda     $AFE4
        sta     $9F93
        inc     $9F91
        puls    a
        rti
nmi     inc     $9F92
        rti
dummy   rti
        org     $FFF2
        fdb     dummy,dummy,firq,irq,dummy,nmi,start
