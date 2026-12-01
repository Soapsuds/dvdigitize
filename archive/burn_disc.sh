#!/usr/bin/env bash
# AI GENERATED OUTPUT
# Burn images/discNN.udf to a blank BD-R XL (no spare area) and verify it.
#
# Usage: burn_disc.sh NN        env: DEV=/dev/sr0  SPEED=4
#
# After burning it runs verify_disc.sh NN (byte-for-byte cmp against the image);
# the image is deleted only if you confirm at the end.
set -euo pipefail

[[ $# -eq 1 ]] || { echo "usage: $0 NN" >&2; exit 2; }
N=$((10#$1)); NN=$(printf '%02d' "$N")
WORK=$(cd "$(dirname "$0")" && pwd)
IMG="$WORK/images/disc$NN.udf"
DEV=${DEV:-/dev/sr0}
SPEED=${SPEED:-4}

mkdir -p "$WORK/logs"
LOG="$WORK/logs/burn_disc$NN.$(date +%Y%m%d-%H%M%S).log"
exec > >(tee -a "$LOG") 2>&1
echo "== burn disc $NN  ($(date))  log: $LOG"

[[ -f "$IMG" ]] || { echo "no $IMG; run build_disc.sh $NN" >&2; exit 1; }
grep -q 'Ecc block test   : pass' "$WORK/logs/disc$NN.test.txt" 2>/dev/null \
    || { echo "image did not pass dvdisaster -t; not burning" >&2; exit 1; }
SIZE=$(stat -c%s "$IMG")

read -r -p "Insert a BLANK 100GB M-Disc BD-R XL, label it FAMILY_MINIDV_$NN, wait for the drive to settle, then press Enter ... "

# Check the disc with dvd+rw-mediainfo (dvdisaster --medium-info crashes/hangs this drive on blank media).
INFO=$(dvd+rw-mediainfo "$DEV" 2>&1 || true)
printf '%s\n' "$INFO" | grep -E 'INQUIRY|Mounted Media|Media ID|Disc status|unformatted' || true
grep -q 'Disc status: *blank' <<<"$INFO" || { echo "disc is not blank; not burning" >&2; exit 1; }
grep -q 'unformatted:.*48878592\*2048' <<<"$INFO" || { echo "disc is not a 48878592-sector BD-R XL; not burning" >&2; exit 1; }
(( SIZE <= 48878592 * 2048 )) || { echo "image larger than disc" >&2; exit 1; }
read -r -p "Disc looks right. Press Enter to burn at ${SPEED}x (Ctrl+C to abort) ... "

growisofs -speed="$SPEED" -use-the-force-luke=spare:none -Z "$DEV=$IMG"

echo "burn finished; verifying ..."
exec "$WORK/verify_disc.sh" "$NN"
