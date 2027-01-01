"""Write the figure and the table of the comparison with PCRE2 from scripts/utf8/data/regex_pcre2.csv (issue #57).

    python3 -I scripts/utf8/plot_pcre2.py            writes docs/guide/images/regex_pcre2.svg and the table between the
                                                     markers of docs/guide/comparison.md
    python3 -I scripts/utf8/plot_pcre2.py --check    exit status 1 if one of them does not match the CSV file

To measure again, on an idle machine: run `regex_pcre2 LABEL` (built by scripts/utf8/build.sh) with the label v1.13.0 from a
build of that version and current from this one, then pcre2_times (see pcre2_times.c), all under `taskset -c N`, and
join the outputs under the header version,case,us.
"""

from __future__ import annotations

import csv
import math
import sys
from html import escape
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / "scripts/utf8/data/regex_pcre2.csv"
FIGURE = ROOT / "docs/guide/images/regex_pcre2.svg"
PAGE = ROOT / "docs/guide/comparison.md"
BEGIN, END = "<!-- regex-times:begin -->\n", "<!-- regex-times:end -->"

CASES = {
    "long-foo": "search `foo`, at the end of 12 kB",
    "long-set": "search `[fg]oo`, same text",
    "long-anchored": r"search `^\p{L}+$`, same text, no match",
    "long-needed": "search `(a*)*b`, same text, no match",
    "long-engine": "search `[a-z]+[0-9]`, same text, no match",
    "short-foo": "search `foo` in `xfoox`",
    "short-name": "search `^[A-Za-z_][A-Za-z0-9_-]*$` in 17 bytes",
    "short-groups": "search `^([a-z]+):([0-9]+)$` in `abc:123`",
    "compile-foo": "compile `foo`",
    "compile-groups": "compile `^([a-z]+):([0-9]+)$`",
    "compile-property": r"compile `^\p{L}+$`",
}
COLUMNS = {
    "v1.13.0": "StringiFor 1.13.0",
    "current": "StringiFor now",
    "pcre2": "PCRE2",
    "pcre2-utf": "PCRE2, checking UTF-8",
}
SERIES = {"v1.13.0": "#257de0", "current": "#f47230", "pcre2": "#00b894"}
INK, MUTED, GRID = "#191919", "#666666", "#e7e7e7"
LEFT, RIGHT, TOP, ROW = 330, 790, 92, 34
LOW, HIGH = -2, 3  # powers of ten of the axis (microseconds)


def read() -> dict[str, dict[str, float]]:
    """Return the times by case and version."""
    times: dict[str, dict[str, float]] = {case: {} for case in CASES}
    with DATA.open(encoding="utf-8") as file:
        for row in csv.DictReader(file):
            times[row["case"]][row["version"]] = float(row["us"])
    return times


def number(value: float) -> str:
    """Return a time with two or three significant digits."""
    return (
        f"{value:.0f}"
        if value >= 10
        else f"{value:.2g}"
        if value < 1
        else f"{value:.1f}"
    )


def table(times: dict[str, dict[str, float]]) -> str:
    """Return the Markdown table."""
    lines = [
        "| Time in microseconds | " + " | ".join(COLUMNS.values()) + " |",
        "|---|" + "---|" * len(COLUMNS),
    ]
    for case, text in CASES.items():
        cells = [number(times[case][v]) if v in times[case] else "" for v in COLUMNS]
        lines.append(f"| {text} | " + " | ".join(cells) + " |")
    return "\n".join(lines) + "\n"


def x(value: float) -> float:
    """Return the abscissa of a time."""
    return LEFT + (math.log10(value) - LOW) / (HIGH - LOW) * (RIGHT - LEFT)


def figure(times: dict[str, dict[str, float]]) -> str:
    """Return the figure: a row for each search, a dot for each version, on a logarithmic axis."""
    rows = [case for case in CASES if not case.startswith("compile")]
    bottom = TOP + ROW * len(rows)
    out = [
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 820 {bottom + 52}" font-family="system-ui,sans-serif" font-size="13">',
        f'<rect width="820" height="{bottom + 52}" fill="#ffffff"/>',
        f'<text x="20" y="28" font-size="16" font-weight="600" fill="{INK}">Time of a search: StringiFor and PCRE2</text>',
    ]
    left = 26
    for version, color in SERIES.items():
        out.append(f'<circle cx="{left}" cy="52" r="5" fill="{color}"/>')
        out.append(
            f'<text x="{left + 11}" y="56.5" fill="{MUTED}">{COLUMNS[version]}</text>'
        )
        left += 36 + 7 * len(COLUMNS[version])
    for power in range(LOW, HIGH + 1):
        at = x(10**power)
        out.append(
            f'<line x1="{at:.1f}" y1="{TOP - 12}" x2="{at:.1f}" y2="{bottom}" stroke="{GRID}"/>'
        )
        label = f"{10**power:g}"
        out.append(
            f'<text x="{at:.1f}" y="{bottom + 18}" text-anchor="middle" fill="{MUTED}">{label}</text>'
        )
    out.append(
        f'<text x="{(LEFT + RIGHT) / 2}" y="{bottom + 39}" text-anchor="middle" fill="{MUTED}">microseconds, '
        "logarithmic scale; PCRE2 without its check of UTF-8</text>"
    )
    for k, case in enumerate(rows):
        y = TOP + ROW * k + ROW / 2 - 6
        text = escape(
            CASES[case]
            .removeprefix("search ")
            .replace("`", "")
            .replace(", same text", ", 12 kB")
        )
        text = text.replace("at the end of", "end of")
        out.append(
            f'<text x="{LEFT - 14}" y="{y + 4.5}" text-anchor="end" fill="{INK}">{text}</text>'
        )
        at = [x(times[case][v]) for v in SERIES]
        out.append(
            f'<line x1="{min(at):.1f}" y1="{y}" x2="{max(at):.1f}" y2="{y}" stroke="#c9c9c9" stroke-width="2"/>'
        )
        for color, where in zip(SERIES.values(), at, strict=True):
            out.append(
                f'<circle cx="{where:.1f}" cy="{y}" r="6" fill="{color}" stroke="#ffffff" stroke-width="2"/>'
            )
    return "\n".join([*out, "</svg>", ""])


def main() -> int:
    """Write, or check, the figure and the table."""
    times = read()
    page = PAGE.read_text(encoding="utf-8")
    head, rest = page.split(BEGIN)
    wanted = {
        PAGE: head + BEGIN + table(times) + END + rest.split(END)[1],
        FIGURE: figure(times),
    }
    if "--check" in sys.argv[1:]:
        stale = [
            p
            for p, text in wanted.items()
            if not p.exists() or p.read_text(encoding="utf-8") != text
        ]
        for path in stale:
            print(f"plot_pcre2: {path.relative_to(ROOT)} does not match the data")
        return 1 if stale else 0
    for path, text in wanted.items():
        path.parent.mkdir(exist_ok=True)
        path.write_text(text, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
