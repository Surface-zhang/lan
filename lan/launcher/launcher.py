"""启动逻辑（FR-09 / FR-10）。

修正规格 FR-10 的歧义：protocol 启动以「ShellExecute 调用返回成功」为成功信号，
8 秒超时只用于提示用户，不监控游戏进程（Detached 语义）。
"""

from __future__ import annotations

import os
import subprocess
import time

from .models import Game, ScanResult


class LaunchError(Exception):
    def __init__(self, message: str, command: str = ""):
        super().__init__(message)
        self.command = command


def build_command(game: Game) -> tuple[str, list[str], str | None]:
    """返回 (显示用命令, argv, cwd)。"""
    if game.launch_method == "protocol":
        cmd = game.launch_target
        return cmd, ["cmd", "/c", "start", "", cmd], None

    exe = game.launch_target
    if not exe or not os.path.isfile(exe):
        raise LaunchError(f"找不到可执行文件：{exe}", exe)

    cwd = game.work_dir or os.path.dirname(exe)
    if not os.path.isdir(cwd):
        cwd = os.path.dirname(exe)

    argv = [exe]
    if game.launch_args:
        argv.extend(game.launch_args.split())
    display = " ".join(f'"{a}"' if " " in a else a for a in argv)
    return display, argv, cwd


def launch(game: Game) -> tuple[bool, str, float]:
    """执行启动。返回 (成功, 命令显示文本, 耗时秒)。"""
    display, argv, cwd = build_command(game)
    started = time.monotonic()
    try:
        if game.launch_method == "protocol":
            # start 由系统默认协议处理器接管，自动拉起 Steam/Epic 客户端
            subprocess.Popen(
                argv,
                shell=False,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                creationflags=subprocess.CREATE_NO_WINDOW,
            )
        else:
            subprocess.Popen(
                argv,
                cwd=cwd,
                shell=False,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                creationflags=subprocess.DETACHED_PROCESS | subprocess.CREATE_NEW_PROCESS_GROUP,
            )
    except OSError as exc:
        raise LaunchError(f"启动失败：{exc}", display) from exc

    elapsed = time.monotonic() - started
    return True, display, elapsed
