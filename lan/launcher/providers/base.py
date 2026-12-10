"""ScanProvider 接口（规格 §6）。必须幂等、可重入、无副作用。"""

from __future__ import annotations

from ..models import ScanResult


class ScanProvider:
    name: str = "base"
    timeout_ms: int = 10000

    def detect(self) -> bool:
        """环境是否可用。"""
        raise NotImplementedError

    def scan(self) -> ScanResult:
        """不抛异常，错误进 errors[]。"""
        raise NotImplementedError
