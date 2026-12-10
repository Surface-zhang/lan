// 版本号比较：只需要「谁更新」，不追求完整 semver。
// 支持 0.1.0 / 0.1.0+1 / 1.2.3-beta.4 这类写法，非数字段被忽略。

List<int> parseVersion(String raw) {
  final core = raw.split('+').first.split('-').first;
  final nums = RegExp(r'\d+')
      .allMatches(core)
      .map((m) => int.parse(m.group(0)!))
      .toList();
  return nums.isEmpty ? <int>[0] : nums;
}

/// a < b 返回负数，相等 0，a > b 正数。
int compareVersions(String a, String b) {
  final va = parseVersion(a);
  final vb = parseVersion(b);
  final n = va.length > vb.length ? va.length : vb.length;
  for (var i = 0; i < n; i++) {
    final x = i < va.length ? va[i] : 0;
    final y = i < vb.length ? vb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

bool isNewerVersion(String candidate, String current) =>
    compareVersions(candidate, current) > 0;
