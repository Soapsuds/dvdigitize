#!/usr/bin/env bash
# AI GENERATED OUTPUT
# Checksum every file in the source archive once (symlinks are followed).
# Output: plan/source.sha256 with paths relative to the MiniDV folder.
set -euo pipefail

WORK=$(cd "$(dirname "$0")" && pwd)
# Source: $SRC if set, else the one recorded by make_plan.py, else the default.
if [[ -z "${SRC:-}" && -f "$WORK/plan/plan.json" ]]; then
    SRC=$(python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1]))["src"])' "$WORK/plan/plan.json")
fi
SRC=${SRC:-/mnt/Storage/Videos/Family/Raw/MiniDV}
OUT="$WORK/plan/source.sha256"
JOBS=${JOBS:-4}

mkdir -p "$WORK/plan" "$WORK/logs"
if [[ -e "$OUT" ]]; then
    echo "$OUT already exists; move it aside to re-hash." >&2
    exit 1
fi

cd "$SRC"
echo "Hashing $SRC with $JOBS parallel jobs -> $OUT"
find . -mindepth 1 \( -type f -o -type l \) -printf '%P\0' \
    | sort -z \
    | xargs -0 -P "$JOBS" -n 32 sha256sum -- \
    | sort -k2 > "$OUT.partial"
mv "$OUT.partial" "$OUT"

n_files=$(find . -mindepth 1 \( -type f -o -type l \) | wc -l)
n_hash=$(wc -l < "$OUT")
echo "files: $n_files  hashes: $n_hash"
[[ "$n_files" == "$n_hash" ]] || { echo "MISMATCH in counts" >&2; exit 1; }
