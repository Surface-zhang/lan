// 应用元信息：版本号、仓库地址、更新检查与日志地址。
// 版本号必须与 pubspec.yaml 的 version 一致（test/release_test.dart 会断言）。

/// 当前版本（语义化，不带构建号）。发布脚本会自动同步这一行。
const String kAppVersion = '0.1.1';

const String kAppName = 'lan';
const String kAppTagline = '本地游戏聚合启动器';

/// GitHub 仓库（用于发布页、更新检查、更新日志）。
const String kRepoOwner = 'Surface-zhang';
const String kRepoName = 'lan';
const String kRepoUrl = 'https://github.com/$kRepoOwner/$kRepoName';
const String kReleasesUrl = '$kRepoUrl/releases';
const String kLatestReleaseApi =
    'https://api.github.com/repos/$kRepoOwner/$kRepoName/releases/latest';
const String kChangelogRawUrl =
    'https://raw.githubusercontent.com/$kRepoOwner/$kRepoName/main/changelog.json';

/// 安装包命名规范：lan-<版本>-<平台>-<架构>-setup.exe
const String kPlatformTag = 'windows-x64';
