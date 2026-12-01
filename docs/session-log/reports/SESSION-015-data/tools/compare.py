"""Committed vs working-tree device benchmark. Usage: python -I compare.py <a.json> <b.json>"""
import json, sys

def load(path):
    return json.load(open(path))

a, b = load(sys.argv[1]), load(sys.argv[2])

def screens(lines):
    out = {}
    for x in lines:
        if x["kind"] == "screen":
            out[(x["round"], int(x["count"]), x["scenario"], x["backend"])] = x
    return out

sa, sb = screens(a), screens(b)
print("RUST, on-screen, committed vs working tree (fps | script ms mean | render-server ms mean | ticks/frame) per CPU state")
print("state  jellies scenario  | committed                         | working tree                      | fps x")
rows = []
for key in sorted(sa, key=lambda k: (k[0], k[1], k[2])):
    if key[3] != "rust" or key not in sb:
        continue
    x, y = sa[key], sb[key]
    mean = lambda s: s.split("/")[0]
    rows.append((x["state"], y["state"], key, x, y))
    print(f"{x['state'][:1]}/{y['state'][:1]:<5} {key[1]:>3} {key[2]:<9} (r{key[0]}) | "
          f"{x['fps']:>6} {mean(x['script_ms']):>6} {mean(x['render_server_ms']):>6} {x['ticks_per_frame']:>5} | "
          f"{y['fps']:>6} {mean(y['script_ms']):>6} {mean(y['render_server_ms']):>6} {y['ticks_per_frame']:>5} | "
          f"{float(y['fps'])/float(x['fps']):.2f}")
print()
print("GDSCRIPT backend on-screen (reference path, same renderer difference): fps committed -> working tree")
for key in sorted(sa, key=lambda k: (k[0], k[1], k[2])):
    if key[3] == "gdscript" and key in sb:
        print(f"  r{key[0]} {key[1]:>2} {key[2]:<9} {sa[key]['state'][:1]}/{sb[key]['state'][:1]}  {sa[key]['fps']:>6} -> {sb[key]['fps']:>6}")

def physics(lines):
    return {(x["round"], x["count"], x["scenario"], x["backend"]): x["hash"] for x in lines if x["kind"] == "physics"}

pa, pb = physics(a), physics(b)
print()
print("physics state hashes, committed vs working tree: equal", sum(pa[k] == pb[k] for k in pa if k in pb), "of", len(pa))
