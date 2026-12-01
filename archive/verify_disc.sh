#!/usr/bin/env bash
# AI GENERATED OUTPUT
# Verify a burned disc. Called by burn_disc.sh, or run on its own at any time.
#
# Usage: verify_disc.sh NN        env: DEV=/dev/sr0
#
# - If images/discNN.udf still exists: byte-for-byte cmp of disc vs image.
# - dvdisaster scan (reads every sector): only if there is no image to compare
#   against (e.g. periodic checks after the image is deleted), or with SCAN=1.
# - Only if the byte comparison passed: offers to delete the image.
set -euo pipefail

[[ $# -eq 1 ]] || { echo "usage: $0 NN" >&2; exit 2; }
N=$((10#$1)); NN=$(printf '%02d' "$N")
WORK=$(cd "$(dirname "$0")" && pwd)
IMG="$WORK/images/disc$NN.udf"
DEV=${DEV:-/dev/sr0}

mkdir -p "$WORK/logs"
LOG="$WORK/logs/verify_disc$NN.$(date +%Y%m%d-%H%M%S).log"
exec > >(tee -a "$LOG") 2>&1
echo "== verify disc $NN  ($(date))  log: $LOG"

# Wait until the kernel reports the written disc: at least the image size if we
# have the image, otherwise any non-zero size. growisofs reloads the disc after
# burning, so this normally happens on its own; then wait SETTLE seconds more.
WAIT=${WAIT:-300}
SETTLE=${SETTLE:-30}
MIN=1
[[ -f "$IMG" ]] && MIN=$(stat -c%s "$IMG")
disc_ready() {
    DEVSIZE=$(blockdev --getsize64 "$DEV" 2>/dev/null || echo 0)
    (( DEVSIZE >= MIN ))
}
wait_for_disc() {
    local start=$SECONDS
    until disc_ready; do
        (( SECONDS - start >= WAIT )) && return 1
        sleep 5
    done
}

echo "waiting up to ${WAIT}s for the drive to report the written disc ..."
if ! wait_for_disc; then
    echo "drive still reports $DEVSIZE bytes."
    read -r -p "Eject disc FAMILY_MINIDV_$NN with the drive's button, reinsert it, then press Enter ... "
    wait_for_disc || { echo "drive does not report the written disc ($DEVSIZE bytes)" >&2; exit 1; }
fi
echo "disc size reported by kernel: $DEVSIZE bytes; settling ${SETTLE}s ..."
sleep "$SETTLE"

LABEL=$(timeout 120 udfinfo "$DEV" 2>/dev/null | sed -n 's/^label=//p' || true)
echo "disc label: ${LABEL:-<unreadable>}"
if [[ -z "$LABEL" ]]; then
    # A damaged disc may not show its label; carry on so cmp/scan can report the damage.
    echo "WARNING: could not read the volume label; continuing" >&2
elif [[ "$LABEL" != "FAMILY_MINIDV_$NN" ]]; then
    echo "expected FAMILY_MINIDV_$NN; wrong disc in drive?" >&2
    exit 1
fi

CMP_OK=no
if [[ -f "$IMG" ]]; then
    SIZE=$(stat -c%s "$IMG")
    (( DEVSIZE >= SIZE )) || { echo "disc ($DEVSIZE) is smaller than image ($SIZE)" >&2; exit 1; }
    echo "comparing disc with image ($SIZE bytes, ~1.5 h) ..."
    cmp -n "$SIZE" "$IMG" "$DEV"
    echo "cmp OK: disc matches image byte for byte"
    CMP_OK=yes
else
    echo "no image at $IMG; skipping byte comparison"
fi

# The scan re-reads every sector; after a byte-exact cmp it adds nothing, so it
# only runs when there was no image to compare against, or when SCAN=1.
if [[ "$CMP_OK" != yes || "${SCAN:-0}" == 1 ]]; then
    echo "dvdisaster scan (~1.5 h) ..."
    SCANLOG="$WORK/logs/disc$NN.scan.$(date +%Y%m%d-%H%M%S).txt"
    dvdisaster -d "$DEV" --spinup-delay 30 --no-bdr-defect-management -s --no-progress \
        | tee "$SCANLOG"
    # dvdisaster's exit status does not reliably reflect read errors; check its report.
    grep -q 'All sectors successfully read' "$SCANLOG" || {
        echo "SCAN FOUND PROBLEMS on disc $NN - see $SCANLOG and README.txt 'IF THE DISC HAS READ ERRORS'" >&2
        exit 1
    }
else
    echo "skipping dvdisaster scan (byte comparison passed; set SCAN=1 to force it)"
fi

echo
echo "== disc $NN verified."
if [[ "$CMP_OK" == yes ]]; then
    read -r -p "Delete $IMG to free space for the next disc? [y/N] " ans
    if [[ "$ans" == [yY] ]]; then
        rm -- "$IMG"
        echo "deleted $IMG"
    else
        echo "kept $IMG"
    fi
fi
