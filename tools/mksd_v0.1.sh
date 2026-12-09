#!/bin/sh
# mksd_v0.1.sh  版: 0.1  作成: 2026-12-07  ライセンス: MIT
# 実機用 SD カードへ sdcard/ の一式を書く。使い方: mksd_v0.1.sh <マウント済み FAT32 カードのマウント・ポイント>
# 安全策: デバイス・ファイルには書かない。マウント・ポイントが vfat であること、ルートや /home 等でないことを確認する。
# カードは SDHC/SDXC、FAT32、**書き込み前に空に初期化**（フラグメントを避けるため大きいファイルから順に書く）。ローダは 1 ファイル最大 8 エクステント。
D=$(dirname "$0")/../sdcard; MP=$1
[ -n "$MP" ] && [ -d "$MP" ] || { echo "使い方: $0 <マウント・ポイント>"; exit 2; }
FS=$(findmnt -n -o FSTYPE --target "$MP" 2>/dev/null); ROOT=$(findmnt -n -o TARGET --target "$MP" 2>/dev/null)
case "$FS" in vfat|msdos) ;; *) echo "中止: $MP は vfat ではない（FS=$FS）"; exit 3;; esac
case "$ROOT" in /|/home|/boot|/boot/efi|/export*|/tmp) echo "中止: $ROOT はカードのマウント・ポイントに見えない"; exit 3;; esac
[ "$(ls -A "$MP" | wc -l)" = 0 ] || { echo "中止: $MP が空でない（先に空にする。誤削除防止のため自動では消さない）"; ls -A "$MP" | head; exit 4; }
crc() { python3 -c "import zlib,sys;print(format(zlib.crc32(open(sys.argv[1],'rb').read()),'08X'))" "$1"; }
[ "$(crc $D/BOOT.ROM)" = 447CAA6F ] && [ "$(crc $D/SUBSYSE.ROM)" = 31D838AA ] && [ "$(crc $D/SUBSYS.ROM)" = 436C0618 ] || { echo "中止: ROM の CRC が期待値と違う"; exit 5; }
for f in FD0.IMG KANJI.IMG SUBSYS.ROM BOOT.ROM SUBSYSE.ROM ANK.ROM FM11.CFG; do cp "$D/$f" "$MP/$f" && sync || { echo "コピー失敗: $f"; exit 6; }; done
for f in FD0.IMG KANJI.IMG SUBSYS.ROM BOOT.ROM SUBSYSE.ROM ANK.ROM FM11.CFG; do cmp -s "$D/$f" "$MP/$f" && echo "OK $f" || { echo "不一致 $f"; exit 7; }; done
echo "完了。アンマウントしてからカードを抜くこと（umount $MP）"
