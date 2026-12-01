#!/usr/bin/env python3
# AI GENERATED OUTPUT
"""Pack MiniDV tape folders onto BD-R XL discs and write the index files.

Usage: make_plan.py [--discs 28] [--src DIR] [--out DIR]

Outputs (in --out, default ./plan):
  plan.json          full plan (tapes per disc, sizes)
  INDEX.txt / .csv   every tape -> disc number (copied onto every disc)
  discNN.tapes       one tape folder name per line, per disc
"""
import argparse, csv, json, os, sys

SECTOR = 2048
DISC_SECTORS = 48_878_592            # BD-R XL 100 GB, no spare area
MIN_REDUNDANCY = 0.15                # RS03 ecc/data must be at least this
EXTRAS_RESERVE = 256 * 1024 * 1024   # README, INDEX, MANIFEST, tools, slack
FIXED_UDF_OVERHEAD = 64 * 1024 * 1024


def sectors(n):
    return (n + SECTOR - 1) // SECTOR


def scan_tape(path):
    """Return (sectors incl. ~1 per UDF entry, file_count, bytes) for one tape folder."""
    data = 0
    entries = 1  # the folder itself
    files = 0
    nbytes = 0
    for dp, dns, fns in os.walk(path):
        entries += len(dns)
        for f in fns:
            fp = os.path.join(dp, f)
            # Symlinks are dereferenced (rsync -L): the disc stores the target's contents.
            if not os.path.isfile(fp):
                sys.exit(f"not a regular file (or broken symlink): {fp}")
            sz = os.stat(fp).st_size
            data += sectors(sz)
            nbytes += sz
            entries += 1
            files += 1
    return data + entries, files, nbytes


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default="/mnt/Storage/Videos/Family/Raw/MiniDV")
    ap.add_argument("--out", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "plan"))
    ap.add_argument("--discs", type=int, default=28)
    a = ap.parse_args()

    tapes = []
    for name in sorted(os.listdir(a.src)):
        p = os.path.join(a.src, name)
        if os.path.isdir(p):
            sec, nf, nb = scan_tape(p)
            tapes.append({"name": name, "sectors": sec, "files": nf, "bytes": nb})
    top_files = sorted(n for n in os.listdir(a.src) if os.path.isfile(os.path.join(a.src, n)))

    # Longest-processing-time: biggest tape onto the currently lightest disc.
    discs = [{"n": i + 1, "tapes": [], "sectors": 0} for i in range(a.discs)]
    for t in sorted(tapes, key=lambda t: -t["sectors"]):
        d = min(discs, key=lambda d: d["sectors"])
        d["tapes"].append(t)
        d["sectors"] += t["sectors"]

    # Swap pass: shrink the gap between heaviest and lightest disc.
    while True:
        hi = max(discs, key=lambda d: d["sectors"])
        lo = min(discs, key=lambda d: d["sectors"])
        gap = hi["sectors"] - lo["sectors"]
        best = None
        for th in hi["tapes"]:
            for tl in lo["tapes"] + [None]:
                delta = th["sectors"] - (tl["sectors"] if tl else 0)
                if 0 < delta < gap and (best is None or abs(gap - 2 * delta) < abs(gap - 2 * best[2])):
                    best = (th, tl, delta)
        if not best:
            break
        th, tl, delta = best
        hi["tapes"].remove(th); lo["tapes"].append(th)
        if tl:
            lo["tapes"].remove(tl); hi["tapes"].append(tl)
        hi["sectors"] -= delta; lo["sectors"] += delta

    overhead = sectors(EXTRAS_RESERVE + FIXED_UDF_OVERHEAD)
    ok = True
    for d in discs:
        d["tapes"].sort(key=lambda t: t["name"].lower())
        d["image_sectors_est"] = d["sectors"] + overhead
        d["redundancy_est"] = (DISC_SECTORS - d["image_sectors_est"]) / d["image_sectors_est"]
        ok &= d["redundancy_est"] >= MIN_REDUNDANCY

    os.makedirs(a.out, exist_ok=True)
    tape_disc = {t["name"]: d["n"] for d in discs for t in d["tapes"]}
    by_name = sorted(tapes, key=lambda t: t["name"].lower())

    with open(os.path.join(a.out, "plan.json"), "w") as f:
        json.dump({"src": a.src, "disc_sectors": DISC_SECTORS, "ndiscs": a.discs,
                   "discs": discs, "top_level_files": top_files}, f, indent=1)

    for d in discs:
        with open(os.path.join(a.out, f"disc{d['n']:02d}.tapes"), "w") as f:
            f.writelines(t["name"] + "\n" for t in d["tapes"])

    with open(os.path.join(a.out, "INDEX.csv"), "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["tape", "disc", "bytes", "files"])
        for t in by_name:
            w.writerow([t["name"], tape_disc[t["name"]], t["bytes"], t["files"]])

    width = max(len(t["name"]) for t in tapes)
    with open(os.path.join(a.out, "INDEX.txt"), "w") as f:
        f.write(f"Family MiniDV archive: {len(tapes)} tapes on {a.discs} discs "
                f"(volume labels FAMILY_MINIDV_01 .. FAMILY_MINIDV_{a.discs:02d})\n")
        f.write("Each tape folder is stored under /tapes/ on its disc.\n\n")
        f.write("== By tape ==\n")
        for t in by_name:
            f.write(f"{t['name']:<{width}}  disc {tape_disc[t['name']]:02d}  "
                    f"{t['bytes']/1e9:6.2f} GB  {t['files']:5d} files\n")
        f.write("\n== By disc ==\n")
        for d in discs:
            gb = sum(t["bytes"] for t in d["tapes"]) / 1e9
            f.write(f"\nDisc {d['n']:02d}  ({len(d['tapes'])} tapes, {gb:.2f} GB)\n")
            for t in d["tapes"]:
                f.write(f"  {t['name']}\n")

    total = sum(t["bytes"] for t in tapes)
    print(f"{len(tapes)} tapes, {total/1e12:.3f} TB, top-level files: {top_files}")
    for d in discs:
        print(f"disc {d['n']:02d}: {len(d['tapes']):2d} tapes  {d['sectors']*SECTOR/1e9:6.2f} GB  "
              f"est. redundancy {d['redundancy_est']*100:5.1f}%")
    if not ok:
        sys.exit(f"ERROR: some disc below {MIN_REDUNDANCY:.0%} redundancy; increase --discs")


if __name__ == "__main__":
    main()
