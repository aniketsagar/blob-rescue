"""Joins a device benchmark's JB lines (logcat) with the host's CPU-limit samples.
Usage: python -I parse_app.py <out_dir_of_run_on_device> [json_out]
"""
import csv, datetime as dt, json, re, sys
from pathlib import Path

run = Path(sys.argv[1])
# Device clock minus host clock, seconds (measured with `adb shell date`).
OFFSET = float(__import__("os").environ.get("JP_OFFSET", "55"))


def host_time(text):
    # 2026-12-01T23:46:27.1234567+05:30 -> naive local time
    return dt.datetime.strptime(text[:19], "%Y-%m-%dT%H:%M:%S")


samples = []
with open(run / "samples.csv", encoding="utf-8-sig", newline="") as f:
    for row in csv.DictReader(f):
        samples.append((host_time(row["time"]), row))

lines = []
for raw in (run / "logcat.txt").read_text(encoding="utf-8", errors="replace").splitlines():
    m = re.match(r"(\d\d-\d\d \d\d:\d\d:\d\d)\.\d+ .*?(JB\|.*)$", raw)
    if not m:
        continue
    year = samples[0][0].year
    when = dt.datetime.strptime(f"{year}-{m.group(1)}", "%Y-%m-%d %H:%M:%S") - dt.timedelta(seconds=OFFSET)
    parts = m.group(2).split("|")
    fields = dict(p.split("=", 1) for p in parts[2:] if "=" in p)
    lines.append({"time": when, "kind": parts[1], **fields})


def limits(a, b):
    """Distinct big-core limits seen in samples from a to b (nearest sample included)."""
    inside = [s for t, s in samples if a <= t <= b]
    if not inside:
        inside = [min(samples, key=lambda s: abs((s[0] - b).total_seconds()))[1]]
    return sorted({int(s["max4"]) for s in inside}), sorted({int(s["max7"]) for s in inside})


previous = lines[0]["time"]
for line in lines:
    four, seven = limits(previous, line["time"])
    line["limit4"], line["limit7"] = four, seven
    full = four == [2400000] and seven == [2400000]
    capped = max(four + seven) <= 1900000
    line["state"] = "F" if full else ("C" if capped else "mixed")
    line["start"], previous = previous, line["time"]

screen = [x for x in lines if x["kind"] == "screen"]
physics = [x for x in lines if x["kind"] == "physics"]
print("-- screen: round state count scenario backend | window | fps frame tick script render(mean/p95/max) ticks/frame | limit4")
for x in screen:
    print(x["round"], x["state"].ljust(5), x["count"], x["scenario"].ljust(8), x["backend"].ljust(8),
          x["start"].strftime("%H:%M:%S"), x["time"].strftime("%H:%M:%S"), "|", x["fps"].rjust(5),
          x["frame_ms"], x["tick_ms"], x["script_ms"], x["render_server_ms"], x["ticks_per_frame"],
          "|", ",".join(str(v // 1000) for v in x["limit4"]))
print("-- physics: round state count scenario | rust mean/p95/max us | gdscript mean/p95/max us | ratio | solver_rust")
keys = {}
for x in physics:
    keys.setdefault((x["round"], int(x["count"]), x["scenario"]), {})[x["backend"]] = x
for key, pair in keys.items():
    r, g = pair["rust"], pair["gdscript"]
    state = r["state"] if r["state"] == g["state"] else f"{r['state']}/{g['state']}"
    print(key[0], state.ljust(7), str(key[1]).ljust(2), key[2].ljust(8), "|",
          r["mean_us"], r["p95_us"], r["max_us"], "|", g["mean_us"], g["p95_us"], g["max_us"], "|",
          f"{float(g['mean_us']) / float(r['mean_us']):.1f}x", "|", r["solver_mean_us"])
print("physics lines", len(physics), "agrees=false", sum(x["agrees"] != "true" for x in physics))
print("kinds", sorted({x["kind"] for x in lines}), "errors", sum(x["kind"] == "error" for x in lines))

print("-- timeline of limit changes (host samples)")
last = None
for t, s in samples:
    now = (s["max4"], s["max7"])
    if now != last:
        print(t.strftime("%H:%M:%S"), "limit4", now[0], "limit7", now[1], "batt", s["battery_pct"], s["battery_c10"], "thermal", s["thermal"])
        last = now
temps = [int(s["battery_c10"]) for _, s in samples]
print("samples", len(samples), "battery C", min(temps) / 10, "->", max(temps) / 10, "end", temps[-1] / 10,
      "pct", samples[0][1]["battery_pct"], "->", samples[-1][1]["battery_pct"],
      "thermal", sorted({s["thermal"] for _, s in samples}), "usb", sorted({s["usb_power"] for _, s in samples}))

mem = (run / "meminfo.txt").read_text(encoding="utf-8", errors="replace")
print("-- memory (TOTAL PSS / Native heap PSS / Graphics, KB)")
for block in mem.split("== ")[1:]:
    stamp = block.splitlines()[0]
    total = re.search(r"TOTAL PSS:\s+(\d+)", block) or re.search(r"^\s*TOTAL\s+(\d+)", block, re.M)
    native = re.search(r"^\s*Native Heap\s+(\d+)", block, re.M)
    graphics = re.search(r"^\s*Graphics:\s+(\d+)", block, re.M)
    print(stamp[11:19], *(m.group(1) if m else "-" for m in (total, native, graphics)))

if len(sys.argv) > 2:
    for x in lines:
        x["time"], x["start"] = x["time"].isoformat(), x["start"].isoformat()
    Path(sys.argv[2]).write_text(json.dumps(lines, indent=1))
