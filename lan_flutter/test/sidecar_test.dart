// Sidecar 链路无头测试：不经 UI 直接验证 Dart→Python 通道。
// 需要 Python 环境（LAN_PYTHON 或 PATH），没有就跳过。
import 'package:flutter_test/flutter_test.dart';

import 'package:lan_game_launcher/services/sidecar.dart';

void main() {
  test('sidecar setModDir round-trip', () async {
    String py;
    try {
      py = await Sidecar.python();
    } catch (_) {
      return; // 无 Python 环境的机器上跳过
    }
    if (py.isEmpty) return;

    const id = 'steam:413150';
    const dir = r'E:\__sidecar_test_mods__';
    final lib = await Sidecar.setModDir(id, dir);
    final g = lib.firstWhere((x) => x['id'] == id);
    expect(g['mod_dir'], dir);

    // 恢复：清空，不影响真实库
    final lib2 = await Sidecar.setModDir(id, '');
    final g2 = lib2.firstWhere((x) => x['id'] == id);
    expect(g2['mod_dir'], '');
  });
}
