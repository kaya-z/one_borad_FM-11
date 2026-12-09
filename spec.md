# ワンボードFM-11AD2+仕様書

- 目標実機 : FM-11 AD2+
- 実装FPGAボード : Tang Nano 20K
- FM-11の特徴であるデュアルCPUは必須である。(サブシステムも実装する)
- メモリ : 1MB実装とする。
- 漢字ROM : 第二水準まで実装する。
- カラーCRT I/F : HDMIでエミュレーションする。
- キーボードI/F :  USBシリアルで代用する。
- RS232C I/F : TTLレベルで良い。
  - TX/RXのみで良い。
- SDカードにてFDD I/FおよびHDD I/Fをエミュレーションする。
- 実装不要I/F : カセット、ライトペン、プリンタ、グリーンCRT
- 外部拡張I/O : 現状では不要。 
- ビープ音 : 現状では不要。 
- バスサイクル : 実機と同じにせよ。
- 実機ROMは著作権保護のためFPGAソースから着脱可能な作りにせよ。
    - ROMは公開ソースには含めない。
- ライセンスは各モジュールから考えよ。
- MC6809コア実装は以下を参考にせよ。
   - /export/nas/archives/MC6809/new-sbc09
- FM-11のハード資料は以下にある。
   - /export/nas/archives/FM-11/docs 
- 開発は以下のディレクトリで行え。
   - /export/nas/archives/FM-11/one_borad_FM-11
- エミュレータは以下にある。(各種ROMも含む)
   - /export/nas/archives/FM-11/emulator/Fm11gtk
   