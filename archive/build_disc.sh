#!/usr/bin/env bash
# AI GENERATED OUTPUT
# Build one ready-to-burn BD-R XL image: UDF 2.01 filesystem + dvdisaster RS03 ECC.
#
# Usage: build_disc.sh NN
#   NN = disc number from plan/plan.json (1..28)
#
# Needs: plan/ (make_plan.py), plan/source.sha256 (hash_all.sh),
#        tools/ (dvdisaster source etc.), sudo for loop mount/umount.
#
# Produces images/discNN.udf, filled to the BD-R XL size (48,878,592 sectors, less
# a few hundred for RS03 block rounding). Never deletes anything; if it fails it
# prints the commands to remove its partial output before retrying.
set -euo pipefail

[[ $# -eq 1 ]] || { echo "usage: $0 NN" >&2; exit 2; }
N=$((10#$1)); NN=$(printf '%02d' "$N")
WORK=$(cd "$(dirname "$0")" && pwd)
PLAN="$WORK/plan"
SRC=$(python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1]))["src"])' "$PLAN/plan.json")
NDISCS=$(python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1]))["ndiscs"])' "$PLAN/plan.json")
TAPES="$PLAN/disc$NN.tapes"
IMG="$WORK/images/disc$NN.udf"
STAGE="$WORK/staging/disc$NN"
MNT="$WORK/mnt/disc$NN"
LABEL="FAMILY_MINIDV_$NN"
DISC_SECTORS=48878592
SLACK=$((64 * 1024 * 1024))

mkdir -p "$WORK/images" "$WORK/mnt" "$WORK/logs"
LOG="$WORK/logs/build_disc$NN.$(date +%Y%m%d-%H%M%S).log"
exec > >(tee -a "$LOG") 2>&1
echo "== build disc $NN of $NDISCS  ($(date))  log: $LOG"

[[ -f "$TAPES" ]] || { echo "no $TAPES; run make_plan.py" >&2; exit 1; }
[[ -f "$PLAN/source.sha256" ]] || { echo "no plan/source.sha256; run hash_all.sh" >&2; exit 1; }
[[ -d "$WORK/tools" ]] || { echo "no tools/ directory" >&2; exit 1; }
[[ ! -e "$IMG" ]] || { echo "$IMG already exists; refusing to overwrite" >&2; exit 1; }
[[ ! -e "$STAGE" ]] || { echo "$STAGE already exists; refusing to overwrite" >&2; exit 1; }
mountpoint -q "$MNT" 2>/dev/null && { echo "$MNT is already mounted" >&2; exit 1; }
DVDISASTER_VERSION=$(dvdisaster --version 2>&1 | grep -m1 -v '^[[:space:]]*$' || true)
[[ "$DVDISASTER_VERSION" == *speed47* ]] || { echo "speed47 dvdisaster not found (got: '$DVDISASTER_VERSION')" >&2; exit 1; }
echo "using: $DVDISASTER_VERSION"

# From here on we create files. On any failure: unmount, stop the sudo
# keep-alive, and say how to clean up for a retry (nothing is deleted here).
DONE=no
SUDO_KEEPALIVE=
on_exit() {
    local rc=$?
    [[ -n "$SUDO_KEEPALIVE" ]] && kill "$SUDO_KEEPALIVE" 2>/dev/null
    mountpoint -q "$MNT" 2>/dev/null && sudo umount "$MNT"
    if [[ "$DONE" != yes ]]; then
        echo "!! build of disc $NN did not finish (exit $rc)." >&2
        if [[ -e "$IMG" || -e "$STAGE" ]]; then
            echo "   To retry, first remove its partial output:" >&2
            [[ -e "$IMG" ]] && echo "     rm '$IMG'" >&2
            [[ -e "$STAGE" ]] && echo "     rm -r '$STAGE'" >&2
        fi
        echo "   Retry with: $0 $NN" >&2
    fi
}
trap on_exit EXIT

mapfile -t TAPE_LIST < "$TAPES"
for t in "${TAPE_LIST[@]}"; do
    [[ -d "$SRC/$t" ]] || { echo "missing tape folder: $SRC/$t" >&2; exit 1; }
done
echo "tapes on this disc (${#TAPE_LIST[@]}):"; printf '  %s\n' "${TAPE_LIST[@]}"

# ---- 1. staging: extra files that go in the disc root -----------------------
mkdir -p "$STAGE"
cp "$PLAN/INDEX.txt" "$PLAN/INDEX.csv" "$STAGE/"
cp -r "$WORK/tools" "$STAGE/tools"
[[ -f "$SRC/notes.txt" ]] && cp "$SRC/notes.txt" "$STAGE/notes.txt"

# Manifests from the source hashes.
python3 -I - "$PLAN/plan.json" "$PLAN/source.sha256" "$STAGE" "$N" <<'EOF'
import json, sys
plan, src_sha, stage, n = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
p = json.load(open(plan))
tape_disc = {t["name"]: d["n"] for d in p["discs"] for t in d["tapes"]}
all_lines, this_lines = [], []
for line in open(src_sha, encoding="utf-8"):
    h, path = line.rstrip("\n").split("  ", 1)
    tape = path.split("/", 1)[0]
    if "/" not in path:            # top-level file (notes.txt): on every disc root
        this_lines.append(f"{h}  {path}")
        continue
    d = tape_disc[tape]
    all_lines.append(f"{h}  disc{d:02d}/tapes/{path}")
    if d == n:
        this_lines.append(f"{h}  tapes/{path}")
open(f"{stage}/MANIFEST-ALL.sha256", "w").write("\n".join(all_lines) + "\n")
open(f"{stage}/THISDISC.sha256", "w").write("\n".join(this_lines) + "\n")
expected = sum(t["files"] for d in p["discs"] if d["n"] == n for t in d["tapes"])
got = sum(1 for l in this_lines if "  tapes/" in l)
if got != expected:
    sys.exit(f"manifest has {got} files for disc {n}, plan says {expected}; re-run hash_all.sh?")
print(f"manifest: {got} files on this disc, {len(all_lines)} in whole archive")
EOF

sed -e "s/@NN@/$NN/g" -e "s/@NDISCS@/$NDISCS/g" -e "s/@LABEL@/$LABEL/g" \
    -e "s/@DATE@/$(date +%Y-%m-%d)/g" \
    -e "s|@DVDISASTER@|$DVDISASTER_VERSION|" \
    "$WORK/README.template.txt" > "$STAGE/README.txt"
printf '%s\n' "${TAPE_LIST[@]}" | sed 's/^/  /' >> "$STAGE/README.txt"

# ---- 2. size and create the UDF image --------------------------------------
TAPE_SECTORS=$(python3 -I -c '
import json,sys
p=json.load(open(sys.argv[1])); n=int(sys.argv[2])
print(next(d["sectors"] for d in p["discs"] if d["n"]==n))' "$PLAN/plan.json" "$N")
STAGE_SECTORS=$(find "$STAGE" -mindepth 1 -printf '%s\n' | awk '{s+=int(($1+2047)/2048)+1} END{print s}')
IMG_SECTORS=$((TAPE_SECTORS + STAGE_SECTORS + SLACK / 2048 + 1024))
echo "image: $IMG_SECTORS sectors ($((IMG_SECTORS * 2048 / 1000000)) MB); disc: $DISC_SECTORS"
(( IMG_SECTORS * 115 / 100 < DISC_SECTORS )) || { echo "image too big for >=15% RS03 redundancy" >&2; exit 1; }

truncate -s $((IMG_SECTORS * 2048)) "$IMG"
mkudffs --utf8 --media-type=hd --blocksize=2048 --udfrev=0x0201 \
    --label="$LABEL" --uid="$(id -u)" --gid="$(id -g)" "$IMG"

# ---- 3. fill it -------------------------------------------------------------
mkdir -p "$MNT"
sudo -v
# Keep sudo's cached credentials fresh: the copy outlasts the default 5-minute timeout.
( while sleep 60; do sudo -n -v 2>/dev/null || exit; done ) &
SUDO_KEEPALIVE=$!
sudo mount -t udf -o loop,uid="$(id -u)",gid="$(id -g)" "$IMG" "$MNT"

rsync -rtL --info=stats1 "$STAGE/" "$MNT/"
mkdir -p "$MNT/tapes"
for t in "${TAPE_LIST[@]}"; do
    echo "copy: $t"
    rsync -rtL "$SRC/$t" "$MNT/tapes/"
done
df -B2048 "$MNT"
sync
sudo umount "$MNT"

# ---- 4. verify the filesystem contents --------------------------------------
sudo mount -t udf -o loop,ro "$IMG" "$MNT"
echo "verifying checksums inside the image ..."
( cd "$MNT" && sha256sum --quiet -c THISDISC.sha256 )
echo "checksums OK"
sudo umount "$MNT"
kill "$SUDO_KEEPALIVE" 2>/dev/null; SUDO_KEEPALIVE=

# ---- 5. RS03 augment to full BD-R XL size, then test -------------------------
dvdisaster -i "$IMG" -mRS03 -n BDXL3NODM --no-bdr-defect-management \
    -x "$(nproc)" -c --no-progress
FINAL=$(( $(stat -c%s "$IMG") / 2048 ))
echo "augmented image: $FINAL sectors"
(( FINAL <= DISC_SECTORS )) || { echo "augmented image larger than disc!" >&2; exit 1; }
dvdisaster -i "$IMG" --no-bdr-defect-management -t --no-progress | tee "$WORK/logs/disc$NN.test.txt"
grep -q 'Ecc block test   : pass' "$WORK/logs/disc$NN.test.txt" || { echo "RS03 test FAILED" >&2; exit 1; }

DONE=yes
echo "== disc $NN ready: $IMG"
echo "   next: ./burn_disc.sh $NN"
