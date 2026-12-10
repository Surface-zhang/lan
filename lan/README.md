# 本地游戏聚合启动器

按《Windows 本地游戏聚合启动器 · 需求规格 v1.0》实现的可运行版本，当前进度 **M1–M4 已按规格校准**。

## 运行

```bat
run.bat              :: 启动图形界面
python main.py --scan :: 命令行扫描并打印结果
```

数据目录：`%APPDATA%\LanGameLauncher\games.json`（原子写入，崩溃安全）。

## 打包

```bat
python -m PyInstaller --noconfirm --clean --onefile --windowed ^
    --name LanGameLauncher main.py
```

产物：`dist\LanGameLauncher.exe`（单文件，双击即用，无需安装 Python）。

**实测体积 9.66 MB**，满足 NFR-05 的「安装包 ≤30MB」。启动时 PyInstaller 单文件会先自解压到临时目录，首屏约 2–3 秒；若更在意启动速度，可改用 `--onedir`（体积略大、启动更快）。

> 打包版为 `--windowed`（无控制台），因此 `--scan` 的命令行输出不可见；需要在终端看扫描结果时仍用 `python main.py --scan`。

## 已实现的范围（M1–M4 已按规格校准）

| FR | 内容 | 状态 |
|---|---|---|
| FR-01 | Steam 注册表双路径定位（HKCU → HKLM 回退） | 完成 |
| FR-02 | libraryfolders.vdf 多库枚举、appmanifest 解析、排除 228980/250820、按 appid 去重 | 完成 |
| FR-03 | Epic 清单只读解析，DisplayName 优先降级，过滤未完成安装；`*.item` 缺失时用 LauncherInstalled.dat 兜底 | 完成 |
| FR-04a | 三处卸载项注册表读取，InstallLocation → DisplayIcon → UninstallString 回退；过滤补丁/系统组件；主程序按目录指纹打分 | 完成 |
| FR-04b | .lnk COM 解析（ShellLink → Resolve → GetPath/Args/WorkDir/IconLocation/ShowCmd），失效链接静默跳过 | 完成 |
| FR-04c | 用户指定目录递归扫描，引擎指纹（Unity Managed / Unreal / GameMaker 头 / Electron）+ 启发式选主 exe，默认不扫描 | 完成（后续按用户要求移除 UI 入口） |
| FR-05 | 合并去重，路径边界判重，来源优先级 steam > epic > local | 完成 |
| FR-06 | 图标提取与缓存：读 RT_GROUP_ICON 取真实可用尺寸 → PrivateExtractIconsW 按该尺寸提取（可拿 256×256），mtime 命中复用缓存，超过版本号自动失效，重扫后回收失效文件 | 完成（封面 CDN 未实现） |
| FR-07 | Win32 原生界面：导航 / 搜索 / 来源筛选 / 卡片网格 / 详情 / 状态栏；首扫期间显示骨架屏 | 完成 |
| FR-08 | 名称模糊搜索（大小写不敏感、中文部分匹配）、来源筛选与收藏页叠加、四种排序（名称按系统区域规则排，中文走拼音） | 完成 |
| FR-09 | protocol / executable 两种启动，显式工作目录，Detached | 完成 |
| FR-10 | 启动三态反馈（idle → launching → success/error） | 完成 |
| FR-11 | 添加（选文件夹自动识别）/ 编辑 / 删除（仅移除列表），userEdited 保护 | 完成 |
| FR-12 | 手动全量刷新，后台线程执行，面板逐 provider 显示状态/条数/耗时，可点击收起 | 完成 |
| FR-13 | JSON 持久化，原子写入，userEdited 条目重扫保护 | 完成 |

补充交互（规格字段已有、但原缺 UI 入口）：
- **收藏**：详情面板「收藏/已收藏」按钮切换，写入 `is_favorite`；「收藏」导航页只显示已收藏项。收藏不置 `user_edited`，不阻断重扫更新元数据。
- **排序切换**：顶部下拉框在「最近启动/名称/来源/安装体积」间切换，`lastLaunchedAt` 由启动时写入（`mark_launched`）。
- **安装体积（FR-08 排序维度）**：`install_size` 按需计算——只在切到体积排序或详情需要时由 `store.ensure_sizes()` 后台遍历目录，不进扫描热路径（避免大游戏库拖慢扫描）；结果缓存并在重扫时保留。实测 10 款（含 139.6GB 的黑神话）耗时 0.35s。
- **扫描提示查看（NFR-07）**：状态栏提示数可点击，打开 `LogDialog` 列出每条提示的 provider/stage/level/消息。
- **并行扫描**：5 个 provider 用线程池并行执行，按声明顺序收集结果后再合并（保持 steam > epic > local 判定不变），实测约 2.2x 提速。
- **详情面板分层**：默认只显示名称 / 来源 / 安装体积 / 最近启动；ID、位置（完整安装路径）、启动方式收进「更多」展开区，路径按分隔符自动折行完整显示，避免技术字段挤占面板。卡片不再显示安装路径（长路径会溢出卡片）。

未实现：Steam 封面 CDN 下载（与「不下载任何数据」定位冲突，见下方修正第 3 条）。

## M2 补齐（FR-03 / FR-04b / FR-11）

本轮对照规格逐条校准 M2 范围：

- **FR-03 Epic 兜底**：原实现只遍历 `*.item`，机器上只剩主清单时会一款都列不出来。现在 `*.item` 遍历后，再用 `LauncherInstalled.dat` 补齐未被覆盖的 AppName，并抽出 `_make_game()` 统一显示名优先级（DisplayName → 安装目录末级 → AppName）。显示名不再经 `normalize_path`（会转小写），保留原始大小写。
- **FR-04b 完整性**：补读 `GetShowCmd` 写入 `extra.show_cmd`；目标路径含 `update/updater/setup/unins` 的快捷方式判为工具而非游戏（实测过滤掉「隔空传送 → wetype_update.exe」这条噪音）。
- **FR-11 添加游戏**：启动目标一行提供「选 exe」和「选目录」两个入口；选目录时自动识别主 exe 并回填名称与工作目录。封面选择器改为图片过滤器（ico/png/jpg/bmp）。工作目录留空时按 FR-09 规则回填 exe 所在目录。
- **主 exe 识别强化**（服务于 FR-11 选目录，同时改善 FR-04c）：新增目录同名相似度评分（MuMu → MuMuNxMain.exe）、主程序后缀分级（main > client > game/app）、路径层级惩罚（越深越可能是随附组件）、体积作为同分兜底；排除 `7za/adb/mpv/ffmpeg/python` 等随附工具与 `-cli/-console` 命名。实测 MuMu、胖5、图吧工具箱、Stardew Valley、Warframe、Phantom Blade Zero 六个目录均选中正确主程序。

验证：命令行扫描 9 款（6 Steam + 3 本地，`wetype_update.exe` 噪音已剔除）；添加游戏对话框布局截图确认；主 exe 识别对 6 个真实目录回归。


## M3 补齐（FR-04a / FR-04c）

**FR-04a 注册表卸载项**

- 增加补丁/系统组件过滤：`SystemComponent=1`、带 `ParentKeyName`、`ReleaseType` 为 Update/Hotfix 的条目一律跳过。
- 找不到主程序就不再建卡片（原来会生成一张点了必失败的卡片）。
- 挑主程序改为复用目录指纹打分（`DirectoryProvider._find_main_exe`）。原来用「目录里第一个非卸载器 exe」，实测 MuMu 选中随附的 `7za.exe`、Wallpaper Engine 选中 `installer.exe`；现在分别指向 `MuMuNxMain.exe` 与 `wallpaper64.exe`。
- 安装包形态的 exe（`Git-2.56.0.2-64-bit.exe` 这类含版本号的）不算可启动本体。
- 无结果时记 info 级提示并说明该来源只是候选池、绿色版需靠快捷方式/目录补充。

**FR-04c 用户指定目录**

- Unity 指纹加二级校验：`xxx_Data` 下还有 `Managed` 才给满分，仅同名目录降档。
- GameMaker 指纹改为校验 `data.win` 文件头（`FORM` / 0x1234 标记），避免同名普通文件误判。
- 未识别到主程序的子目录汇总成一条 info 提示（不再逐条静默丢弃，也不再刷屏日志）。
- 新增 `build_game(dir)`：把一个目录当「单款游戏」处理，供「添加游戏」使用。

> **后续 UI 精简（按用户要求）**：设置页去掉「添加目录」按钮与「已添加的目录」清单，扫描来源收敛为 Steam / Epic / 本地 三个自动来源，不再有自定义扫描路径。`DirectoryProvider` 模块保留，但只由「添加游戏」调用 `build_game()` 识别单款游戏；`ScanCoordinator` 不再纳入目录扫描，扫描面板也去掉了「自定义扫描目录」一行。

**添加游戏改为「选文件夹自动识别」（按用户要求去掉手填表单）**

- 点「添加游戏」直接弹目录选择，自动识别主 exe、自动取显示名、建卡并选中，不再填任何字段。
- 显示名优先读 PE 版本信息的「文件说明」，所以放在 `games\新建文件夹` 里也能拿到真名（实测 MuMu → 「MuMu模拟器」、图吧工具箱 → 「图吧工具箱主程序」），读不到才回退目录名。
- 重复添加会被拦住：主程序相同、或安装目录互相包含（Steam/Epic 条目启动目标是协议 URI，只能靠目录前缀识别），提示「已在库中：xxx」且不新增卡片。
- 手工改动的入口仍在详情面板的「编辑」里（名称/启动目标/参数/工作目录/封面），`userEdited` 保护不变。

**顺带修掉的图标问题**（FR-06，原本图标全部退化成首字母）

| 问题 | 表现 | 修复 |
|---|---|---|
| `LoadImageW` 缺 `LR_LOADFROMFILE` | 按资源名查找，返回 1814，图标画不出来 | 传 `0x10` 标志 |
| GDI 调用未声明 `argtypes` | 64 位句柄被截断，`SelectObject` 失败 | 全量声明签名 |
| 缓存 BMP 头 `biHeight` 写成 `h*2` | 旧式「DIB+AND 掩码」语义，尺寸解析错误 | 写真实高度与 `biSizeImage` |
| 图标无 alpha 通道 | 画出来是黑底方块 | 读 AND 掩码合成 alpha，绘制改用 `AlphaBlend` |
| 缓存图标时调 `store.update()` | 条目被置 `user_edited`，陈旧条目永远删不掉 | 新增 `store.set_icon_path()`，不动 `user_edited` |

## M4 补齐（FR-06 / FR-08 / FR-12）

**FR-06 缓存与图标质量**

- 图标不再走 `ExtractIconExW`（只会给系统默认的 32×16，画到卡片上必然发虚）。改为先读 exe 的 `RT_GROUP_ICON` 资源拿到**真实提供的尺寸清单**，再用 `PrivateExtractIconsW` 按清单里最大的一档提取，MuMu / 胖5 / QQ / WorkBuddy / Warframe 实测都拿到了 **256×256**。
- AC-06.2 的「不能拿 32×32 放大冒充大图标」由尺寸清单保证：只请求清单里存在的尺寸，绝不请求更大的；清单最大只有 16/32 时按错误矩阵降级用该尺寸（Stardew Valley 就是这种，官方 exe 只带 32）。
- 缓存命中判断：文件存在且 mtime 不早于源 exe 才复用；exe 重装/更新后自动重提。缓存名带 `CACHE_VERSION`，改格式或尺寸策略时旧文件自然失效。
- 重扫后回收不再被引用的图标（`prune_cache`），目录只增不减的问题消失。
- AC-06.3 实测：连续提取 500 次，GDI 对象稳定在 4（一次性的 GDI 初始化），无增长。

**FR-08 搜索 / 筛选 / 排序**

- 名称排序改用 `CompareStringEx`（系统区域规则），中文按拼音。原实现按 Unicode 码位排，中文顺序等于乱序。实测顺序：Black Myth → … → 胖5 → 图吧工具箱（p 在 t 前），与资源管理器一致。
- 搜索去掉首尾空格、大小写不敏感、中文子串匹配（「模」→ MuMu模拟器、「工具箱」→ 图吧工具箱）。
- 来源筛选与「收藏」页可叠加；体积排序把未知体积放最后。
- 搜索框加了 `EM_SETCUEBANNER` 提示文字，空态不再是白框。

**FR-12 刷新**

- 扫描进度回调扩展为 `(provider, status, count, detail)`，界面顶部面板逐行列出每个 provider 的状态（扫描中/完成·N 条/失败已跳过/跳过无结果）与耗时，provider 顺序固定不受线程调度影响。
- 面板在扫描结束后保留，点一下即收起；新一次扫描自动重置。
- 首扫（库为空）改走与「刷新」同一条路径：显示骨架屏 + 进度面板，不再是空白网格。
- 修掉一个会造成数据错觉的 bug：`set_results` 原来把**扫描结果**直接当作界面数据，导致手动添加的条目在刷新后从界面消失（库里还在）。现在统一以库为准。

## 视觉风格（深色游戏工具风）

`launcher/theme.py` 集中定义视觉语言：深灰蓝渐变画布（#181B20 → #111317）、深色圆角卡片 #23272E（14px 圆角 + 暗边 + 近黑接触阴影）、绿色 #34C759 单一强调色、近白正文 / 灰色次要文字。侧栏、顶栏、状态栏用略亮实色近似玻璃层（避免 GDI AlphaBlend 在窗口 DC 上的透明穿透）。封面渐变也改为低饱和深色同色系（按游戏名哈希派生），无图标时用亮色字母块兜底。编辑对话框保留系统原生控件，未做深色化。

> 说明：真正的 AlphaBlend 叠加层在 GDI 窗口 DC 上会透出桌面背景、把卡片阴影变黑块，因此玻璃层改用「不透明实色近似」，视觉一致且无穿透。圆角/描边/渐变用 gdi32 的 `RoundRect` / `CreatePen` / `msimg32.GradientFill`，圆角裁剪用 `CreateRoundRectRgn + SelectClipRgn`。

### 这一轮重做的东西

界面原本只有「白卡片 + 系统控件」，观感简陋。这轮重排控件体系与布局（当前配色为深色游戏工具风），核心有四点：

1. **去掉所有原生控件**。顶部的 ComboBox（全部/Steam/Epic/本地、排序）和 Button（刷新）换成了自绘的来源筛选片、排序片、圆形刷新钮；连搜索框也不再放 Edit 子控件，改成完全自绘的输入胶囊（自己处理 WM_CHAR、退格、Ctrl+V、Esc、闪烁光标 ✕ 清除）。系统灰色下拉框和整体设计语言冲突，是之前显得简陋的主因。
2. **卡片改成「封面上、信息下」**。顶部是同色系极淡渐变封面块（色相由游戏名 CRC32 派生，低饱和、克制）+ 居中 54px 真实图标；下方名称、来源胶囊、体积。收藏星浮在封面右上角（悬停才露出），卡片悬停有亮绿描边。
3. **详情面板加了主视觉**。顶部是同色系渐变卡 + 64px 图标 + 名称 + 平台标签，下面是「安装体积 / 最近启动」两块数据砖、「位置 / 启动方式」常驻行、「更多信息」折叠区（ID、启动参数）、「打开安装目录」，底部固定启动按钮 + 收藏/编辑/删除三连。
4. **网格自适应 + 可滚动**。列宽按可用宽度均分（不再右侧空出一整列），内容溢出时支持滚轮滚动 + 右侧细胶囊滚动条；空状态改成居中图标 + 说明。

顺带修掉两个只有真机才暴露的问题：

- **滚动内容溢出到工具条**：窗口 DC 上的 `SetClipRgn` 在这套自绘流程里不可靠，卡片会画到顶部工具条上。改为「内容先画、框架后画」，并按画布渐变补画内容区上下的留白带，彻底遮住溢出。
- **Steam 游戏没有图标**：原来 `extract_icons_for` 直接跳过 `source == "steam"`（启动目标是 `steam://` 协议，没有可读的 exe），卡片只有首字母。现在用目录指纹在 `install_dir` 里挑主程序再提图标，10 款游戏全部有真实图标（挑错也只影响图标，启动仍走协议）。

> **DPI 说明（已知限制）**：这台机器是 200% 缩放。尝试过声明 per-monitor 感知 + GDI 各向异性映射自动缩放，但会出现窗口被系统二次缩放、视口映射再叠加的问题（内容压到一角、列数错乱），排查成本高于收益，已回退为 1:1 渲染（交给系统整体缩放，布局可靠、观感略软）。相关代码与结论都留在 `ui.py` 顶部注释与 `ENABLE_DPI_SCALING` 开关里，后续要重做时有据可依。

开发辅助脚本：`_shot.py`（抓窗口截图，屏幕 BitBlt + 手写 PNG，支持裁剪）、`_click.py`（按逻辑坐标向窗口投递左键点击），用于无鼠标的自动化验收。

## 技术选型说明

本机无 .NET SDK / Rust / C++ 编译器，无法采用规格里隐含的原生方案。实际采用：

- **Python 3.13 标准库 + pywin32**：注册表走 `winreg`，GUI 走 `win32gui` + GDI 自绘，零额外 GUI 运行时。
- NFR-05 体积指标已验证：PyInstaller 单文件 exe 实测 **9.66MB**（≤30MB 达标）；空闲内存未做专项测量。

## 对规格 v1.0 的修正（实现中已采纳）

1. **Game 表格字段名缺失**：按说明列补齐为 `id/name/source/install_dir/launch_method/launch_target/launch_args/work_dir/icon_path/cover_path/external_id/is_favorite/last_launched_at/user_edited`，见 `launcher/models.py`。
2. **FR-02 联网判重与 NFR-03 冲突**：不查询 Steam 官方库列表，仅按本地清单去重，零额外网络请求。
3. **FR-06 封面 CDN 与「不下载」定位冲突**：本期不实现封面下载；后续若实现，需明确写为「仅封面资源为例外」。
4. **FR-10「8 秒成功信号」无定义**：改为以 ShellExecute/Popen 调用返回为成功信号；8 秒仅作耗时提示阈值，不监控游戏进程。
5. **FR-05 前缀判重边界**：`is_path_prefix()` 强制路径边界匹配，避免 `C:\Games\A` 误吞 `C:\Games\A2`。
6. **AC-01.3 笔误**：`C:\Steam` 不是非默认盘，验收应改用 D:/E: 盘。
7. **Provider 顺序**：快捷方式排在注册表卸载项之前——其启动目标由安装器设定，比注册表启发式更准确（实测 MuMu 模拟器因此正确指向 `MuMuNxMain.exe` 而非 `uninstall.exe`）。
8. **失效快捷方式静默跳过**：开始菜单中的失效 .lnk 是系统常态，不记入日志（NFR-07）。
9. **图标 API 替代**：本机 pywin32 缺 `SHIL_*`/`IImageList`，改用 ctypes 直调「`RT_GROUP_ICON` 读尺寸清单 + `PrivateExtractIconsW` 按尺寸提取」，同样实现了「识别小图标被放大冒充」与 `DestroyIcon` 释放。
10. **详情面板坐标修正**：`_draw_detail` 的 `dw` 原传入窗口宽（1104）导致底部按钮宽三倍溢出、后两列不可见；改为面板宽（260），分隔线右端改用绝对坐标 `dx+dw-16`。
11. **玻璃质感实现**：GDI `AlphaBlend` 在窗口 DC 上会透明穿透（桌面背景透出），改用实色近似；圆角描边用 `NULL_BRUSH` + `CreatePen`，避免画刷残留导致的黑边。
12. **设置页按钮宽度**：`add_game`/`add_dir` 矩形第三项原写成绝对宽度 160 而非 `x+160`，导致按钮只有 36px 宽、文字不显示；已修正。
13. **FR-11「选目录或选 exe」收窄为「选目录」**：按用户要求「不要手填，直接在文件夹里找」，添加流程只保留选文件夹自动识别；需要指定具体 exe 时走详情面板「编辑」修改启动目标。
14. **图标 alpha 来源**：`ExtractIconExW` 拿到的大图标常无 alpha 通道，透明信息只在 AND 掩码里，因此缓存时把掩码合成进 alpha 并用 `AlphaBlend` 绘制；否则卡片上是一个黑底方块。
15. **`WM_COMMAND` 的控件句柄在 lparam**：原来拿 `hwnd`（始终是主窗口）去比控件句柄，四个顶部控件（搜索/来源/排序/刷新）的事件全部失效。改为比较 `lparam` 后逐一实测通过。
16. **`RoundRect` 会顺着当前画笔描边**：`fill_round` 未选 `NULL_PEN`，每块纯色圆角都带一道黑边（骨架屏灰块、来源胶囊尤其明显）。已补 `NULL_PEN`。
17. **主窗口必须 `WS_CLIPCHILDREN`**：父窗口每帧重绘整块背景会盖掉搜索框文字（输入后文字与提示语同时消失）。加上该样式后子控件区域不再被子窗口绘制覆盖，搜索框内缩一圈以融入圆角底。
18. **`set_icon_path` 与对象赋值顺序**：`extract_icons_for` 先改 `g.icon_path` 再调 `store.set_icon_path`，而 `g` 往往就是库里那个实例——判等命中后直接跳过落盘，结果是「内存有新图标、磁盘还是旧路径」。改为先写库再改对象。
19. **`ReleaseDC` 未声明 argtypes**：HDC 是 64 位指针，值超过 32 位有符号范围时 ctypes 抛 `OverflowError`，被 `_save_hicon` 的 `except` 吞掉后表现为「BMP 已写成功但返回 False」。已补全签名，并把清理逻辑移进 `finally`、写入结果单独记录。

## 实测结果

命令行扫描识别出 **11 款游戏**：6 款 Steam（Warframe、黑神话：悟空、Salt Player、影之刃零、星露谷物语、Wallpaper Engine）+ 5 款本地（MuMu模拟器、胖5、图吧工具箱、QQ、WorkBuddy）。Epic 未安装按规格静默跳过并给出 info 级提示。

> 本地来源按规格定位是「候选池」：注册表里 QQ / WorkBuddy 这类非游戏应用没有可靠信号可区分，需要用户在详情面板点「删除」剔掉。反过来绿色版/便携版游戏没有任何注册表条目，只能靠快捷方式，或用「添加游戏」手动指定某一个游戏文件夹补进来。

GUI 逐项验证：卡片网格渲染、真实图标显示、点击选中与详情面板、编辑对话框、设置页（添加游戏 + 来源清单）、收藏持久化均通过。添加游戏端到端实测：选文件夹 → 自动识别主 exe → 建卡并选中，状态栏提示「已添加：xxx」；重复选同一文件夹提示「已在库中」，卡片数不变。

FR-04c 去重（AC-04.5）实测（目录扫描入口移除前）：把 `E:\Steam\steamapps\common` 作为扫描目录加入后，6 款 Steam 游戏全部只出现一次卡片，来源徽标仍为 Steam（`Steamworks Shared` 被正确识别为非游戏并跳过）。该能力现在仍由 `DirectoryProvider` 内部逻辑保证（去掉目录扫描后自然也成立）。

并行扫描实测：串行 0.171s → 并行 0.079s（2.17x），两者结果一致。体积按需计算：10 款 0.35s，数值符合实际（黑神话 139.6GB / Warframe 52GB），二次调用命中缓存不重算。图标缓存位于 `%APPDATA%\LanGameLauncher\icons\`。

M4 实测：刷新面板显示 4 个 provider（Steam 库 6 条 / Epic 库跳过 / 快捷方式 3 条 / 注册表 11 条）与各自耗时，总耗时约 0.3s；搜索「模」筛出 1 张卡，来源筛选 Steam 得到 6 张，名称排序为 Black Myth → MuMu → Phantom → QQ → Salt → Stardew → Wallpaper → Warframe → WorkBuddy → 胖5 → 图吧工具箱；图标缓存全部升级到 256×256（图吧工具箱官方只带 48，按真实尺寸保存）。
