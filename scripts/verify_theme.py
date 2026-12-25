#!/usr/bin/env python3
"""
RosePDF Theme Contrast Verifier (Prussian Blossom Design System).
Verifies WCAG contrast ratios after alpha-compositing cards over background surfaces.
"""

from __future__ import annotations

import sys


def parse_hex(color: str) -> tuple[int, int, int, float]:
    c = color.lstrip("#")
    if len(c) == 6:
        return int(c[0:2], 16), int(c[2:4], 16), int(c[4:6], 16), 1.0
    if len(c) == 8:
        return int(c[0:2], 16), int(c[2:4], 16), int(c[4:6], 16), int(c[6:8], 16) / 255.0
    raise ValueError(f"Unsupported hex color: {color}")


def composite(fg_hex: str, bg_hex: str) -> tuple[int, int, int]:
    fr, fg, fb, fa = parse_hex(fg_hex)
    br, bg, bb, _ = parse_hex(bg_hex)
    r = round(fr * fa + br * (1.0 - fa))
    g = round(fg * fa + bg * (1.0 - fa))
    b = round(fb * fa + bb * (1.0 - fa))
    return r, g, b


def rel_luminance(rgb: tuple[int, int, int]) -> float:
    def channel(v: int) -> float:
        s = v / 255.0
        return s / 12.92 if s <= 0.04045 else ((s + 0.055) / 1.055) ** 2.4

    r, g, b = rgb
    return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)


def contrast_ratio(fg_hex: str, bg_rgb: tuple[int, int, int]) -> float:
    fg_rgb = composite(fg_hex, f"#{bg_rgb[0]:02x}{bg_rgb[1]:02x}{bg_rgb[2]:02x}")
    l1 = rel_luminance(fg_rgb)
    l2 = rel_luminance(bg_rgb)
    hi, lo = max(l1, l2), min(l1, l2)
    return (hi + 0.05) / (lo + 0.05)


THEMES = {
    "Prussian Blossom Light": {
        "background": "#f5f3ee",
        "sidebar": "#ece9e1",
        "card": "#fbf9f4eb",
        "foreground": "#102a43",
        "primary": "#0e3f6e",
        "primaryForeground": "#f7f9fb",
        "codeForeground": "#134873",
        "link": "#11528a",
        "success": "#1f6f54",
        "warning": "#94610e",
        "error": "#b53844",
    },
    "Prussian Blossom Dark": {
        "background": "#071e36",
        "sidebar": "#051629",
        "card": "#0e2f50e8",
        "foreground": "#e8f1f5",
        "primary": "#7ec4e2",
        "primaryForeground": "#061a2e",
        "codeForeground": "#b9e1f2",
        "link": "#8fd3f4",
        "success": "#7cd4b3",
        "warning": "#ebd08a",
        "error": "#f28b94",
    },
}

PAPER_PRESETS = {
    "Rice Paper (宣纸青花)": ("#102a43", "#f5f3ee"),
    "Newsprint (新闻纸温白)": ("#231917", "#f4f2ec"),
    "Warm Lamplight (暖灯夜读)": ("#dfd9cf", "#1e1c1a"),
    "Night Cyanotype (普鲁士夜晒)": ("#e8f1f5", "#071e36"),
}


def main() -> int:
    failed = False
    for name, t in THEMES.items():
        bg = parse_hex(t["background"])[:3]
        card = composite(t["card"], t["background"])
        primary = parse_hex(t["primary"])[:3]

        checks = [
            ("foreground / background", t["foreground"], bg, 4.5),
            ("foreground / card", t["foreground"], card, 4.5),
            ("primaryForeground / primary", t["primaryForeground"], primary, 4.5),
            ("codeForeground / card", t["codeForeground"], card, 3.0),
            ("link / card", t["link"], card, 3.0),
            ("success / card", t["success"], card, 3.0),
            ("warning / card", t["warning"], card, 3.0),
            ("error / card", t["error"], card, 3.0),
        ]

        print(f"=== {name} ===")
        for label, fg, surface, floor in checks:
            ratio = contrast_ratio(fg, surface)
            status = "PASS" if ratio >= floor else "FAIL"
            if ratio < floor:
                failed = True
            print(f"  [{status}] {label:<28} {ratio:6.2f}:1 (min {floor:.1f}:1)")

    print("=== Paper Tint Presets ===")
    for label, (ink, paper) in PAPER_PRESETS.items():
        ratio = contrast_ratio(ink, parse_hex(paper)[:3])
        status = "PASS" if ratio >= 7.0 else "FAIL"
        if ratio < 7.0:
            failed = True
        print(f"  [{status}] {label:<30} {ratio:6.2f}:1 (AAA target >= 7.0:1)")

    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
