"""Draws docs/images/benchmark-{light,dark}.svg, the README's benchmark picture. The numbers are BENCHMARK.md's: change
both together.   usage: python3 swift/bench/chart.py"""
import os
# label, detail, load ms (SwiftUI, Blood), MB after 15 s (SwiftUI, Blood)
rows = [("Big project", "60 repos, 20,000 files, 1,500 changes", (1512, 644), (145, 107)),
        ("Real workspace", "48 repos", (1272, 529), (109, 104)),
        ("Mermaid document", "24 diagrams", (2565, 2774), (404, 406)),
        ("Mermaid document", "2 diagrams", (1827, 1096), (241, 113))]
themes = {"light": dict(bg="#ffffff", edge="#d1d9e0", ink="#191919", soft="#666666", line="#d9d9d9", swift="#f47230", blood="#257de0"),
          "dark": dict(bg="#191919", edge="#3d444d", ink="#efefef", soft="#9c9c9c", line="#3a3a3a", swift="#e76624", blood="#338ced")}
# title, detail, (SwiftUI, Blood), how to write it: each has its own scale
small = [("Find a file by name", "50,000 files", (7.44, 3.03), "{:.1f} ms"), ("Search in files", "61 repos", (.961, .857), "{:.2f} s"),
         ("CPU while scrolling", "12,000-line diff", (63, 45), "{}%"), ("GPU while scrolling", "12,000-line diff", (29, 36), "{}%")]
W, H, top, step, bar = 1200, 760, 176, 84, 20
panels = [(330, 500, 2, 3000, "Time to load", lambda v: f"{v / 1000:.2f} s"), (900, 200, 3, 450, "Memory after 15 s", lambda v: f"{v} MB")]
for name, c in themes.items():
    o = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" font-family="-apple-system,BlinkMacSystemFont,\'Segoe UI\',Helvetica,Arial,sans-serif" role="img" aria-label="Load time and memory of the Blood and SwiftUI versions of Sightline">',
         f'<rect x=".5" y=".5" width="{W - 1}" height="{H - 1}" rx="12" fill="{c["bg"]}" stroke="{c["edge"]}"/>']
    def text(x, y, s, size=15, fill="ink", weight=400, anchor="start"): o.append(f'<text x="{x}" y="{y}" font-size="{size}" fill="{c[fill]}" font-weight="{weight}" text-anchor="{anchor}">{s}</text>')
    text(40, 52, "Projects load 2.3x faster in Blood", 26, weight=600)
    text(40, 80, "The same app in Blood and in SwiftUI, from launch until loading is finished. Shorter is better.", 15, "soft")
    for x, key, label in ((40, "blood", "Blood"), (124, "swift", "SwiftUI")):
        o.append(f'<rect x="{x}" y="103" width="14" height="14" rx="3" fill="{c[key]}"/>'); text(x + 22, 115, label)
    for x, wide, col, most, title, show in panels:
        text(x, 150, title, 15, weight=600)
        o.append(f'<path d="M{x - .5} {top - 10}V{top + 4 * step - 22}" stroke="{c["line"]}"/>')
        for i, row in enumerate(rows):
            for j, key in ((1, "blood"), (0, "swift")):
                v, y = row[col][j], top + i * step + (1 - j) * (bar + 2); w = v / most * wide
                o.append(f'<path d="M{x} {y}h{w - 4:.1f}a4 4 0 0 1 4 4v{bar - 8}a4 4 0 0 1 -4 4H{x}z" fill="{c[key]}"/>')
                text(round(x + w + 8), y + 15, show(v), 14, "ink" if j else "soft", 600 if j else 400)
    for i, row in enumerate(rows):
        text(40, top + i * step + 17, row[0], 16, weight=600); text(40, top + i * step + 38, row[1], 14, "soft")
    o.append(f'<path d="M40 530.5H{W - 40}" stroke="{c["line"]}"/>')
    for i, (title, detail, v, show) in enumerate(small):
        x = 40 + i * 290
        text(x, 566, title, 15, weight=600); text(x, 587, detail, 14, "soft")
        o.append(f'<path d="M{x - .5} 600V{664}" stroke="{c["line"]}"/>')
        for j, key in ((1, "blood"), (0, "swift")):
            w, y = v[j] / max(v) * 170, 610 + (1 - j) * (bar + 2)
            o.append(f'<path d="M{x} {y}h{w - 4:.1f}a4 4 0 0 1 4 4v{bar - 8}a4 4 0 0 1 -4 4H{x}z" fill="{c[key]}"/>')
            text(round(x + w + 8), y + 15, show.format(v[j]), 14, "ink" if j else "soft", 600 if j else 400)
    text(40, 700, "Both scroll at 120 frames a second. CPU and GPU include the work macOS's window server does for the app.", 14, "soft")
    text(40, H - 26, "Apple M3 Pro, medians, 31 December 2026 and 1 January 2027. Memory includes the web processes that draw Mermaid.", 13, "soft")
    open(os.path.join(os.path.dirname(__file__), f"../../docs/images/benchmark-{name}.svg"), "w").write("\n".join(o) + "\n</svg>\n")
