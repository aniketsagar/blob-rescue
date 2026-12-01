"""Summarises a sustained_load.ps1 run. Usage: python -I parse_sustained.py <out_dir>"""
import csv, re, statistics as st, sys
from pathlib import Path

run = Path(sys.argv[1])
rows = list(csv.DictReader(open(run / "samples.csv", encoding="utf-8-sig", newline="")))
print((run / "run.txt").read_text(encoding="utf-8-sig").strip().splitlines()[-1])
print("samples", len(rows), "elapsed", rows[-1]["elapsed_s"], "s")
print("pids", sorted({r["pid"] for r in rows}), "unfocused", sum(r["focused"] != "True" for r in rows))
temps = [int(r["battery_c10"]) / 10 for r in rows]
print("battery C", temps[0], "->", temps[-1], "range", min(temps), max(temps),
      "| pct", rows[0]["battery_pct"], "->", rows[-1]["battery_pct"],
      "| thermal", sorted({r["thermal"] for r in rows}))
last = None
for r in rows:
    now = (r["max4"], r["max7"])
    if now != last:
        print("  limit at", r["elapsed_s"].rjust(5), "s", now)
        last = now

def state(r):
    top = max(int(r["max4"]), int(r["max7"]))
    low = min(int(r["max4"]), int(r["max7"]))
    return "F" if low == 2400000 else ("C" if top <= 1900000 else "mixed")

print("-- presented frames (last <=127 frames per sample): n | fps median [min..max] | gap p95 median | worst gap")
for phase in ("drag", "rest"):
    for s in ("F", "mixed", "C"):
        g = [r for r in rows if r["phase"] == phase and state(r) == s and r["fps"]]
        if not g:
            continue
        f = [float(r["fps"]) for r in g]
        gaps = [float(r["gap_max_ms"]) for r in g]
        print(f"{phase:5} {s:5} {len(g):4} | {st.median(f):6.1f} [{min(f):.1f}..{max(f):.1f}] | "
              f"{st.median(float(r['gap_p95_ms']) for r in g):5.1f} | {max(gaps):.1f} ms, samples with a gap > 50 ms: {sum(x > 50 for x in gaps)}")
print("-- median fps by 5-minute block (drag / rest)")
for k in range(0, 6):
    g = [r for r in rows if k * 300 <= int(r["elapsed_s"]) < (k + 1) * 300 and r["fps"]]
    out = []
    for phase in ("drag", "rest"):
        v = [float(r["fps"]) for r in g if r["phase"] == phase]
        out.append(f"{st.median(v):.1f} ({len(v)})" if v else "-")
    if g:
        t = [int(r["battery_c10"]) / 10 for r in g]
        print(f"{k*5:2}-{k*5+5:2} min", *out, f"| battery {min(t)}..{max(t)} C", "| states", sorted({state(r) for r in g}))

mem = (run / "meminfo.txt").read_text(encoding="utf-8", errors="replace")
print("-- memory KB: elapsed, TOTAL PSS, Native Heap, Graphics")
for block in mem.split("== ")[1:]:
    el = re.search(r"elapsed (\d+) s", block)
    vals = [re.search(p, block, re.M) for p in (r"TOTAL PSS:\s+(\d+)", r"^\s*Native Heap\s+(\d+)", r"^\s*Graphics:\s+(\d+)")]
    print(el.group(1).rjust(5), *(m.group(1) if m else "-" for m in vals))
events = (run / "system_events.txt")
text = events.read_text(encoding="utf-8", errors="replace").splitlines() if events.exists() else []
bad = [l for l in text if "limitCPUFreq" not in l]
print("-- system events:", len(text), "of which not CPU-limit lines:", len(bad))
for l in bad[:20]:
    print(l[:220])
