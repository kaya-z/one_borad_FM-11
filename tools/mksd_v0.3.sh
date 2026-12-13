#!/bin/sh
# mksd_v0.3.sh  版: 0.3（v0.2 から: HD0.IMG・FD1.IMG があれば書く。大きい HD0 を先に書いてフラグメントを避ける）  作成: 2026-12-08
# mksd_v0.2.sh  版: 0.2（v0.1 から: ROM の期待 CRC を AD2+ 用に更新）  作成: 2026-12-07  ライセンス: MIT版: 0.2（v0.1 から: ROM の期待 CRC を AD2+ 用に更新）  作成: 2026-12-07  ライセンス: MITに更新）.sh  版: 0.1  作成: 2026-12-07  ライセンス: MIT
# 実機用 SD カードへ sdcard/ の一式を書く。【注意】カードは必ず mkfs.fat -F 32 -s 8（クラスタ 4KB 以上）で作る。512B だとローダの HD0 のエクステント表作成が遅い（docs loader_design v0.5 §16）。使い方: mksd_v0.2.sh <マウント済み FAT32 カードのマウント・ポイント>
# 安全策: デバイス・ファイルには書かない。マウント・ポイントが vfat であること、ルートや /home 等でないことを確認する。
# カードは SDHC/SDXC、FAT32、**書き込み前に空に初期化**（フラグメントを避けるため大きいファイルから順に書く）。ローダは 1 ファイル最大 8 エクステント。
D=$(dirname "$0")/../sdcard; MP=$1
[ -n "$MP" ] && [ -d "$MP" ] || { echo "使い方: $0 <マウント・ポイント>"; exit 2; }
FS=$(findmnt -n -o FSTYPE --target "$MP" 2>/dev/null); ROOT=$(findmnt -n -o TARGET --target "$MP" 2>/dev/null)
case "$FS" in vfat|msdos) ;; *) echo "中止: $MP は vfat ではない（FS=$FS）"; exit 3;; esac
case "$ROOT" in /|/home|/boot|/boot/efi|/export*|/tmp) echo "中止: $ROOT はカードのマウント・ポイントに見えない"; exit 3;; esac
[ "$(ls -A "$MP" | wc -l)" = 0 ] || { echo "中止: $MP が空でない（先に空にする。誤削除防止のため自動では消さない）"; ls -A "$MP" | head; exit 4; }
crc() { python3 -c "import zlib,sys;print(format(zlib.crc32(open(sys.argv[1],'rb').read()),'08X'))" "$1"; }
[ "$(crc $D/BOOT.ROM)" = 341674C8 ] && [ "$(crc $D/SUBSYSE.ROM)" = AC2E9EC0 ] && [ "$(crc $D/SUBSYS.ROM)" = FD5FAE89 ] || { echo "中止: ROM の CRC が期待値と違う"; exit 5; }
LIST="HD0.IMG FD0.IMG FD1.IMG KANJI.IMG SUBSYS.ROM BOOT.ROM SUBSYSE.ROM ANK.ROM FM11.CFG"; [ -f "$D/HD0.IMG" ] || LIST=${LIST#HD0.IMG }; [ -f "$D/FD1.IMG" ] || LIST=$(echo $LIST | sed "s/FD1.IMG //")
for f in $LIST; do cp "$D/$f" "$MP/$f" && sync || { echo "コピー失敗: $f"; exit 6; }; done
for f in $LIST; do cmp -s "$D/$f" "$MP/$f" && echo "OK $f" || { echo "不一致 $f"; exit 7; }; done
echo "完了。アンマウントしてからカードを抜くこと（umount $MP）"
