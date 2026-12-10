#!/usr/bin/env python3
"""一键发版：写更新日志 → 构建 → 出两个包 → 上传 GitHub Release。

默认只做本地文件更新与构建；只有显式加 --publish 才提交、推送并创建 Release。

用法（在仓库根 E:\\work 下）：
  python scripts/release.py --version 0.1.1 \
      --new "检查更新与关于页面" --improve "更新日志折叠展示" \
      --fix "位置行点击无效" --remove "旧扫描来源入口"

  python scripts/release.py --version 0.1.1 ... --dry-run     # 只看会改什么
  python scripts/release.py --version 0.1.1 ... --publish    # 真正发布
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "lan_flutter"
PYAPP = ROOT / "lan"
CHANGELOG = ROOT / "changelog.json"
ASSET_LOG = APP / "assets" / "changelog.json"
PUBSPEC = APP / "pubspec.yaml"
APP_META = APP / "lib" / "app_meta.dart"
RELEASE_DIR = APP / "build" / "windows" / "x64" / "runner" / "Release"
SIDECAR_SRC = PYAPP / "build" / "sidecar_dist" / "scanner_cli"
DIST = PYAPP / "dist" / "windows-x64"
NSIS = APP / "windows" / "installer" / "lan.nsi"

SECTION_KEYS = {
    "new": "new",
    "improve": "improve",
    "fix": "fix",
    "remove": "remove",
}


def version_tuple(v: str) -> tuple[int, ...]:
    return tuple(int(n) for n in re.findall(r"\d+", v))


def run(cmd: list[str], *, cwd: Path | None = None) -> None:
    print("\n$ " + " ".join(str(x) for x in cmd), flush=True)
    subprocess.run([str(x) for x in cmd], cwd=cwd, check=True)


def find_flutter() -> str:
    found = shutil.which("flutter")
    if found:
        return found
    for p in (Path("E:/dev/flutter/bin/flutter.bat"), Path("C:/flutter/bin/flutter.bat")):
        if p.exists():
            return str(p)
    raise SystemExit("找不到 flutter，请把 E:/dev/flutter/bin 加进 PATH")


def find_makensis() -> str:
    env = os.environ.get("MAKENSIS")
    if env and Path(env).exists():
        return env
    candidates = [
        Path(os.environ.get("TEMP", "")) / "nsistmp" / "nsis-3.11" / "makensis.exe",
        Path("C:/Program Files/NSIS/makensis.exe"),
        Path("C:/Program Files (x86)/NSIS/makensis.exe"),
    ]
    for p in candidates:
        if p.exists():
            return str(p)
    raise SystemExit("找不到 makensis.exe。先解压 NSIS 3.11，或设置环境变量 MAKENSIS")


def read_log() -> dict:
    with CHANGELOG.open(encoding="utf-8") as f:
        return json.load(f)


def replace_once(path: Path, pattern: str, replacement: str) -> None:
    text = path.read_text(encoding="utf-8")
    new, n = re.subn(pattern, replacement, text, count=1, flags=re.MULTILINE)
    if n != 1:
        raise SystemExit(f"{path} 中没有匹配到 {pattern!r}，请手动检查")
    path.write_text(new, encoding="utf-8", newline="\n")


def build_entry(version: str, summary: str, args: argparse.Namespace) -> dict:
    sections = []
    for arg_key, section_type in SECTION_KEYS.items():
        items = getattr(args, arg_key) or []
        items = [s.strip() for s in items if s.strip()]
        if items:
            sections.append({"type": section_type, "items": items})
    if not sections:
        raise SystemExit("至少要写一条 --new / --improve / --fix / --remove")
    return {
        "version": version,
        "date": dt.date.today().isoformat(),
        "summary": summary or f"版本 {version}",
        "sections": sections,
    }


def update_files(version: str, entry: dict) -> None:
    log = read_log()
    log["releases"] = [r for r in log["releases"] if r.get("version") != version]
    log["releases"].insert(0, entry)
    log["latest"] = version
    CHANGELOG.write_text(
        json.dumps(log, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    ASSET_LOG.write_text(
        CHANGELOG.read_text(encoding="utf-8"), encoding="utf-8"
    )
    replace_once(
        PUBSPEC,
        r"^version: .+$",
        f"version: {version}",
    )
    replace_once(
        APP_META,
        r"^const String kAppVersion = '[^']+';$",
        f"const String kAppVersion = '{version}';",
    )
    print(f"已写入 {CHANGELOG.name} / assets / pubspec.yaml / app_meta.dart")


def build_packages(version: str) -> tuple[Path, Path]:
    flutter = find_flutter()
    env = os.environ.copy()
    env["PATH"] = str(Path(flutter).parent) + os.pathsep + env.get("PATH", "")

    print("\n[1/4] Flutter Release")
    subprocess.run([flutter, "build", "windows", "--release"], cwd=APP, check=True, env=env)

    print("\n[2/4] PyInstaller sidecar（onedir）")
    run(
        [
            sys.executable,
            "-m",
            "PyInstaller",
            "--noconfirm",
            "--clean",
            "--onedir",
            "--console",
            "--name",
            "scanner_cli",
            "--distpath",
            PYAPP / "build" / "sidecar_dist",
            "--workpath",
            PYAPP / "build" / "sidecar_work",
            "--specpath",
            PYAPP / "build",
            "--hidden-import",
            "win32com.shell",
            "--hidden-import",
            "win32com.shell.shell",
            "--exclude-module",
            "tkinter",
            "--exclude-module",
            "PIL",
            "scanner_cli.py",
        ],
        cwd=PYAPP,
    )
    sidecar_dst = RELEASE_DIR / "sidecar"
    if sidecar_dst.exists():
        shutil.rmtree(sidecar_dst)
    shutil.copytree(SIDECAR_SRC, sidecar_dst)

    DIST.mkdir(parents=True, exist_ok=True)
    portable = DIST / f"lan-{version}-windows-x64-portable.zip"
    top = portable.stem
    print(f"\n[3/4] 便携包 {portable.name}")
    if portable.exists():
        portable.unlink()
    with zipfile.ZipFile(portable, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for f in RELEASE_DIR.rglob("*"):
            if f.is_file():
                z.write(f, Path(top) / f.relative_to(RELEASE_DIR))

    print("\n[4/4] 安装版（NSIS）")
    run(
        [
            find_makensis(),
            "/INPUTCHARSET",
            "UTF8",
            f"/DAPP_VERSION={version}",
            NSIS,
        ]
    )
    built = PYAPP / "dist" / "_build" / f"lan-{version}-windows-x64-setup.exe"
    setup = DIST / built.name
    if not built.exists():
        raise SystemExit(f"NSIS 没有产出 {built}")
    if setup.exists():
        setup.unlink()
    shutil.copy2(built, setup)
    return setup, portable


def write_notes(version: str, entry: dict) -> Path:
    """生成 Release 说明：当前版本在前，后面附完整更新历史。"""
    log = read_log()
    labels = {"new": "新增", "improve": "优化", "fix": "修复", "remove": "移除"}

    def sections_of(rel: dict) -> list[str]:
        out = []
        for s in rel.get("sections", []):
            out.append(f"### {labels.get(s['type'], s['type'])}")
            out.extend(f"- {item}" for item in s["items"])
            out.append("")
        return out

    lines = [f"## v{version}（{entry['date']}）", "", entry["summary"], ""]
    lines += sections_of(entry)

    # 完整更新历史：其余版本按时间倒序展开，不再折叠
    others = [r for r in log["releases"] if r.get("version") != version]
    if others:
        lines += ["---", "", "## 更新历史", ""]
        for rel in others:
            lines.append(f"### v{rel['version']}（{rel.get('date', '')}）")
            lines.append("")
            lines.append(rel.get("summary", ""))
            lines.append("")
            lines += sections_of(rel)

    lines += [
        "## 下载",
        "",
        "| 形式 | 文件 |",
        "|---|---|",
        f"| 安装版 | `lan-{version}-windows-x64-setup.exe` |",
        f"| 便携版 | `lan-{version}-windows-x64-portable.zip` |",
        "",
        "Windows x64。安装版按用户安装，不需要管理员权限。",
    ]
    notes = DIST / "_release_notes.md"
    notes.write_text("\n".join(lines), encoding="utf-8")
    return notes


def publish(version: str, entry: dict, setup: Path, portable: Path, notes: Path) -> None:
    # 提交全部改动（不只版本相关的四个文件），避免漏掉本次迭代的其它内容
    run(["git", "add", "-A"], cwd=ROOT)
    # 有改动才提交；没有改动时不报错
    status = subprocess.run(
        ["git", "status", "--porcelain"], cwd=ROOT, capture_output=True, text=True
    )
    if status.stdout.strip():
        run(["git", "commit", "-m", f"chore: release v{version}"], cwd=ROOT)
    else:
        print("工作区无新改动，跳过 release 提交")
    run(["git", "push"], cwd=ROOT)
    run(
        [
            "gh",
            "release",
            "create",
            f"v{version}",
            str(setup),
            str(portable),
            "--title",
            f"lan {version}",
            "--notes-file",
            str(notes),
        ],
        cwd=ROOT,
    )
    print(f"\n发布完成：https://github.com/Surface-zhang/lan/releases/tag/v{version}")


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--version", required=True, help="新版本号，如 0.1.1")
    p.add_argument("--summary", default="", help="一句话概述（可选）")
    for key in SECTION_KEYS:
        p.add_argument(f"--{key}", action="append", help=f"追加一条{key}变更")
    p.add_argument("--dry-run", action="store_true", help="只打印计划，不改文件不构建")
    p.add_argument("--publish", action="store_true", help="提交、推送并创建 GitHub Release")
    args = p.parse_args()

    version = args.version.lstrip("v")
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise SystemExit("版本号必须是 x.y.z")
    log = read_log()
    latest = log.get("latest", "0.0.0")
    if version_tuple(version) <= version_tuple(latest):
        raise SystemExit(f"新版本 {version} 必须大于当前 latest {latest}")
    entry = build_entry(version, args.summary, args)

    print(f"版本：{latest} -> {version}")
    print(json.dumps(entry, ensure_ascii=False, indent=2))
    if args.dry_run:
        print("\n[dry-run] 未修改任何文件，也未构建。")
        return 0

    update_files(version, entry)
    setup, portable = build_packages(version)
    notes = write_notes(version, entry)
    print(f"\n产物：\n  {setup}\n  {portable}\n  {notes}")
    if args.publish:
        publish(version, entry, setup, portable, notes)
    else:
        print("\n未发布：加 --publish 才会 git push 并创建 Release。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
