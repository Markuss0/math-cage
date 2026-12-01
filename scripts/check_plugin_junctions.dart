import 'dart:convert';
import 'dart:io';

// Verify the exact Link API checks used by Flutter's createPluginSymlinks.
void main() {
  final project = File(Platform.script.toFilePath()).parent.parent;
  final metadata = jsonDecode(
    File('${project.path}/.flutter-plugins-dependencies').readAsStringSync(),
  ) as Map<String, dynamic>;
  final plugins = metadata['plugins'] as Map<String, dynamic>;
  var checked = 0;
  for (final platform in ['windows', 'linux']) {
    if (!File('${project.path}/$platform/CMakeLists.txt').existsSync()) continue;
    for (final rawPlugin in plugins[platform] as List<dynamic>? ?? []) {
      final plugin = rawPlugin as Map<String, dynamic>;
      final link = Link(
        '${project.path}/$platform/flutter/ephemeral/.plugin_symlinks/${plugin['name']}',
      );
      if (FileSystemEntity.typeSync(link.path, followLinks: false) !=
              FileSystemEntityType.link ||
          !link.existsSync()) {
        stderr.writeln('Flutter-compatible directory link missing: ${plugin['name']}');
        exitCode = 1;
        return;
      }
      final expected = Directory(plugin['path'] as String).resolveSymbolicLinksSync();
      final actual = Directory(link.targetSync()).resolveSymbolicLinksSync();
      if (expected.toLowerCase() != actual.toLowerCase()) {
        stderr.writeln('Plugin link target mismatch: ${plugin['name']}');
        exitCode = 1;
        return;
      }
      checked++;
    }
  }
  stdout.writeln('$checked Flutter-compatible directory links verified.');
}
