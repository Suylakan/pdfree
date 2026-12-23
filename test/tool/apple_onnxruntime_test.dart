import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// iPhone ve Mac'te ONNX Runtime yalnızca Microsoft'un dosyalarından gelmeli. Eklenti
/// güncellenirken üçüncü taraf adresi geri gelirse derleme yine başarılı olurdu: burada yakalanır.
void main() {
  String read(String path) => File(path).readAsStringSync();

  final version = RegExp(r"^VERSION = '([\d.]+)'", multiLine: true).firstMatch(read('tool/fetch_onnxruntime.py'))![1]!;
  final plugin = RegExp(r'path: (third_party/flutter_onnxruntime-\S+)').firstMatch(read('pubspec.yaml'))![1]!;

  String packageDir(String platform) => p.join(plugin, platform, 'flutter_onnxruntime');

  test('pubspec projedeki kopyayı kullanır; kopyanın sürümü klasör adıyla aynı', () {
    final pluginVersion = RegExp(r'^version: (\S+)', multiLine: true).firstMatch(read('$plugin/pubspec.yaml'))![1];
    expect(p.basename(plugin), 'flutter_onnxruntime-$pluginVersion');
    expect(read('tool/fetch_onnxruntime.py'), contains("'${p.basename(plugin)}'"));
  });

  for (final platform in ['ios', 'macos']) {
    test('$platform: uzak paket yok, sürüm indirme betiğiyle aynı', () {
      final manifest = read(p.join(packageDir(platform), 'Package.swift'));
      expect(manifest, isNot(contains('http')));
      expect(manifest, isNot(contains('.package(')));
      expect(manifest, contains('let ort = "onnxruntime-$version"'));
    });

    test('$platform: hazırlanan kitaplık eksiksiz', () {
      final dir = p.join(packageDir(platform), 'onnxruntime-$version');
      if (!Directory(dir).existsSync()) {
        markTestSkipped('Önce: python tool/fetch_onnxruntime.py $platform');
        return;
      }
      final xcframework = p.join(dir, 'onnxruntime.xcframework');
      final plist = read(p.join(xcframework, 'Info.plist'));
      List<String> values(String key) =>
          [for (final m in RegExp('<key>$key</key>\\s*<string>([^<]+)</string>').allMatches(plist)) m[1]!];
      final slices = values('LibraryIdentifier');
      final libraries = values('LibraryPath');
      expect(slices, platform == 'ios' ? ['ios-arm64', 'ios-arm64_x86_64-simulator'] : ['macos-arm64']);
      for (final (i, slice) in slices.indexed) {
        expect(File(p.join(xcframework, slice, libraries[i])).lengthSync(), greaterThan(10 << 20));
        expect(File(p.join(xcframework, slice, 'Headers', 'onnxruntime', 'onnxruntime_cxx_api.h')).existsSync(), isTrue);
      }
      // Mac: dosya adı kitaplığın kurulum adıyla aynı değilse uygulama açılışta çöker.
      if (platform == 'macos') expect(libraries, ['libonnxruntime.1.dylib']);

      // Köprü kaynağı Microsoft'un dosyalarıyla birebir aynı.
      final source = Directory('third_party/onnxruntime_objectivec-$version');
      final files = source.listSync(recursive: true).whereType<File>().where((f) => !f.path.endsWith('.md')).toList();
      expect(files, hasLength(24));
      for (final file in files) {
        final copy = File(p.join(dir, 'objectivec', p.relative(file.path, from: source.path)));
        expect(copy.readAsBytesSync(), file.readAsBytesSync(), reason: copy.path);
      }
    });
  }

  test('CocoaPods tarifi yok (başka bir ikili dosya getirirdi)', () {
    final specs = Directory(plugin).listSync(recursive: true).where((f) => f.path.endsWith('.podspec'));
    expect(specs, isEmpty);
  });

  test('Mac yalnızca Apple silicon için derlenir (Flutter ve Xcode ayarı)', () {
    expect(read('pubspec.yaml'), contains('enable-macos-arm64-only: true'));
    final project = read('macos/Runner.xcodeproj/project.pbxproj');
    expect('EXCLUDED_ARCHS = x86_64;'.allMatches(project), hasLength(3)); // Debug, Release, Profile
  });

  test('iPhone gizlilik bildirimi uygulamaya eklenir', () {
    expect(read('ios/Runner/PrivacyInfo.xcprivacy'), contains('NSPrivacyAccessedAPICategoryFileTimestamp'));
    expect(read('ios/Runner.xcodeproj/project.pbxproj'), contains('PrivacyInfo.xcprivacy in Resources */,'));
  });
}
