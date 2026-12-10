#!/usr/bin/env python3
"""把一张方形 PNG 生成成 Windows 多尺寸 .ico。

用法（在仓库根 E:\\work 下）：
  python scripts/make_icon.py
  python scripts/make_icon.py lan_flutter/assets/logo.png
  python scripts/make_icon.py assets/logo.png --out lan_flutter/windows/runner/resources/app_icon.ico

要求：
- 原图为正方形（长宽一致），否则按中心裁成正方形；
- 生成 16 / 24 / 32 / 48 / 64 / 128 / 256 多尺寸，Windows 任务栏与资源管理器各取所需。
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_SRC = ROOT / "lan_flutter" / "assets" / "logo.png"
DEFAULT_OUT = ROOT / "lan_flutter" / "windows" / "runner" / "resources" / "app_icon.ico"
SIZES = [16, 24, 32, 48, 64, 128, 256]


def square(img: Image.Image) -> Image.Image:
    """把图裁成正方形（取中心），并转成带透明通道的 RGBA。"""
    img = img.convert("RGBA")
    w, h = img.size
    if w != h:
        side = min(w, h)
        left = (w - side) // 2
        top = (h - side) // 2
        img = img.crop((left, top, left + side, top + side))
    return img


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("source", nargs="?", default=str(DEFAULT_SRC), help="源 PNG")
    p.add_argument("--out", default=str(DEFAULT_OUT), help="输出 .ico 路径")
    args = p.parse_args()

    src = Path(args.source)
    if not src.exists():
        raise SystemExit(f"找不到源图：{src}")

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)

    base = square(Image.open(src))
    frames = [base.resize((s, s), Image.LANCZOS) for s in SIZES]
    frames[-1].save(out, format="ICO", sizes=[(s, s) for s in SIZES])

    # 同时留一份 512 PNG，方便界面里用高分辨率显示
    png_out = out.with_suffix(".png")
    base.resize((512, 512), Image.LANCZOS).save(png_out)

    print(f"已生成：{out}")
    print(f"  尺寸：{' / '.join(str(s) for s in SIZES)}")
    print(f"  512 PNG：{png_out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
