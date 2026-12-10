"""扫描调度：后台线程、provider 异常隔离、分 provider 进度回调（FR-12）。"""

from __future__ import annotations

import threading
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from typing import Callable

from .merge import merge_games
from .models import Game, ScanError, ScanResult
from .providers.base import ScanProvider

# progress(provider_name, status, count, detail)
#   status: scanning / done / failed
#   count : 该 provider 本次发现的条目数（扫描中为 0）
#   detail: 耗时等补充信息，给 UI 和日志用
ProgressFn = Callable[[str, str, int, str], None]


class ScanCoordinator:
    """协调多个 provider，任一失败不影响其他来源。"""

    def __init__(self, providers: list[ScanProvider]):
        self.providers = providers
        self._lock = threading.RLock()
        self._last_games: list[Game] = []
        self._last_errors: list[ScanError] = []

    def scan(
        self,
        progress: ProgressFn | None = None,
        done: Callable[[list[Game], list[ScanError]], None] | None = None,
    ) -> threading.Thread:
        """后台执行，方法立即返回。"""

        def emit(name: str, status: str, count: int = 0, detail: str = "") -> None:
            if not progress:
                return
            try:
                progress(name, status, count, detail)
            except Exception:
                # 进度回调属于装饰性逻辑，不能因为它失败中断扫描
                pass

        def worker() -> None:
            errors: list[ScanError] = []
            # 按 provider 声明顺序放置结果槽位：并行执行但合并顺序不变，
            # 否则 merge_games 的「先出现者优先」会翻转（快捷方式必须排在注册表前）。
            slots: list[list[Game]] = [[] for _ in self.providers]

            def run(index: int, provider: ScanProvider):
                started = time.perf_counter()
                emit(provider.name, "scanning")
                try:
                    result: ScanResult = provider.scan()
                    slots[index] = result.games
                    return index, result.errors, None, time.perf_counter() - started
                except Exception as exc:  # 异常隔离：不让任何 provider 拖垮整体
                    return index, [], ScanError(
                        provider=provider.name, stage="scan",
                        message=f"{provider.name} 扫描失败，已跳过",
                        detail=f"{type(exc).__name__}: {exc}", retryable=True,
                    ), time.perf_counter() - started

            workers = max(1, min(4, len(self.providers)))
            with ThreadPoolExecutor(max_workers=workers, thread_name_prefix="scan-provider") as pool:
                futures = [pool.submit(run, i, p) for i, p in enumerate(self.providers)]
                for future in as_completed(futures):
                    index, provider_errors, failure, cost = future.result()
                    errors.extend(provider_errors)
                    if failure:
                        errors.append(failure)
                    name = self.providers[index].name
                    emit(name,
                         "failed" if failure else "done",
                         len(slots[index]),
                         f"{cost * 1000:.0f} ms")

            games = merge_games(*slots)
            with self._lock:
                self._last_games = games
                self._last_errors = errors
            if done:
                done(games, errors)

        t = threading.Thread(target=worker, name="scan-worker", daemon=True)
        t.start()
        return t

    @property
    def games(self) -> list[Game]:
        with self._lock:
            return list(self._last_games)

    @property
    def errors(self) -> list[ScanError]:
        with self._lock:
            return list(self._last_errors)
