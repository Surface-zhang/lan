"""扫描来源 Provider 包。"""

from .base import ScanProvider
from .steam import SteamProvider
from .epic import EpicProvider
from .shortcut import ShortcutProvider
from .wegame import WeGameProvider

__all__ = ["ScanProvider", "SteamProvider", "EpicProvider",
           "ShortcutProvider", "WeGameProvider"]
