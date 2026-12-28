"""Draw docs/img/rating_drop.svg from the saved output of sql/09_rating_drop.sql (section R1).

Standard library only. Run from the repo root:
    python -I scripts/make_rating_drop_chart.py
"""
from pathlib import Path

SOURCE = Path("docs/results/09_rating_drop_output.txt")
TARGET = Path("docs/img/rating_drop.svg")
W, H = 860, 450
LEFT, RIGHT, TOP, BOTTOM = 56, 640, 112, 388       # plot area
Y_MIN, Y_MAX = 3.4, 3.9
INK, MUTED, GRID = "#191919", "#666666", "#e4e4e4"
PERSON, OVERALL = "#257de0", "#f47230"


def read_yearly():
    lines = SOURCE.read_text(encoding="utf-8").splitlines()
    start = next(i for i, line in enumerate(lines) if line.startswith("== R1."))
    rows = []
    for line in lines[start + 3:]:
        if "|" not in line:
            break
        cells = [c.strip() for c in line.split("|")]
        rows.append((int(cells[0]), int(cells[1]), float(cells[3]), float(cells[4])))
    return rows


rows = read_yearly()
first, last = rows[0][0], rows[-1][0]
assert (first, last, len(rows)) == (2010, 2022, 13), "expected the full-data output, 2010-2022"


def x(year):
    return LEFT + (year - first) / (last - first) * (RIGHT - LEFT)


def y(value):
    return BOTTOM - (value - Y_MIN) / (Y_MAX - Y_MIN) * (BOTTOM - TOP)


def text(px, py, content, size=13, fill=INK, anchor="start", weight="400"):
    return (f'<text x="{px:.1f}" y="{py:.1f}" font-size="{size}" fill="{fill}" '
            f'text-anchor="{anchor}" font-weight="{weight}">{content}</text>')


def series(col, color):
    points = " ".join(f"{x(r[0]):.1f},{y(r[col]):.1f}" for r in rows)
    out = [f'<polyline points="{points}" fill="none" stroke="{color}" stroke-width="2" '
           'stroke-linejoin="round" stroke-linecap="round"/>']
    for r in rows:
        if r[0] in (2013, 2022):
            out.append(f'<circle cx="{x(r[0]):.1f}" cy="{y(r[col]):.1f}" r="5" fill="{color}" '
                       'stroke="#ffffff" stroke-width="2"/>')
    return out


by_year = {r[0]: r for r in rows}
svg = [
    f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" role="img" '
    'aria-labelledby="t d" font-family="system-ui, -apple-system, Segoe UI, Roboto, Arial, sans-serif">',
    '<title id="t">Overall average rating and average per person, 2010 to 2022</title>',
    f'<desc id="d">From 2013 to 2022 the overall average fell from {by_year[2013][2]:.2f} to {by_year[2022][2]:.2f}, '
    f'while the average per person rose from {by_year[2013][3]:.2f} to {by_year[2022][3]:.2f}. '
    'Most of the per-person rise is a jump in 2015.</desc>',
    f'<rect width="{W}" height="{H}" fill="#ffffff"/>',
    text(24, 36, "The overall rating fell from 2013 to 2022. The average person&#8217;s did not.", 19, weight="600"),
    text(24, 60, "Average MovieLens rating by year, two ways of counting (scale is 0.5 to 5 stars)", 13, MUTED),
]
for i in range(6):
    v = Y_MIN + i * 0.1
    svg.append(f'<line x1="{LEFT}" x2="{RIGHT}" y1="{y(v):.1f}" y2="{y(v):.1f}" stroke="{GRID}" stroke-width="1"/>')
    svg.append(text(LEFT - 10, y(v) + 4, f"{v:.1f}", 12, MUTED, "end"))
for year in range(first, last + 1, 2):
    svg.append(text(x(year), BOTTOM + 22, str(year), 12, MUTED, "middle"))
svg.append(f'<line x1="{x(2015):.1f}" x2="{x(2015):.1f}" y1="{TOP - 8}" y2="{BOTTOM}" stroke="#b5b5b5" stroke-width="1"/>')
svg.append(text(x(2015), TOP - 16, f"2015: active users doubled ({by_year[2014][1]:,} to {by_year[2015][1]:,})", 12, MUTED, "middle"))
svg += series(3, PERSON) + series(2, OVERALL)
svg.append(text(x(2013), y(by_year[2013][3]) - 12, f"{by_year[2013][3]:.2f}", 13, anchor="middle", weight="600"))
svg.append(text(x(2013), y(by_year[2013][2]) + 24, f"{by_year[2013][2]:.2f}", 13, anchor="middle", weight="600"))
for col, name, note in ((3, "Average per person", "every user counts once"),
                        (2, "Overall average", "every rating counts once")):
    end = y(by_year[2022][col])
    svg.append(text(RIGHT + 16, end + 1, f"{by_year[2022][col]:.2f}  {name}", 14, weight="600"))
    svg.append(text(RIGHT + 16, end + 19, note, 12, MUTED))
svg.append(text(24, H - 14, "The vertical axis starts at 3.4, not 0. Data: MovieLens 32M, GroupLens. Source: sql/09_rating_drop.sql", 11, MUTED))
svg.append("</svg>")

TARGET.parent.mkdir(parents=True, exist_ok=True)
TARGET.write_text("\n".join(svg) + "\n", encoding="utf-8", newline="\n")
print(f"wrote {TARGET}")
