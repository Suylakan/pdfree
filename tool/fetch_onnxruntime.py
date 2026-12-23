"""ONNX Runtime'ı Microsoft'un RESMÎ NuGet paketinden hazırlar (Windows, Linux, iPhone, Mac).

flutter_onnxruntime eklentisi ikili dosyaları üçüncü taraf depolardan indirir; PDFree bunun
yerine nuget.org'daki Microsoft.ML.OnnxRuntime paketini kullanır:
- Windows / Linux: eklentinin "sistemde kurulu ONNX Runtime" yolu beslenir (CMakeLists.txt).
- iPhone / Mac: projedeki eklenti kopyasının içine xcframework kurulur (Package.swift).
  Kitaplık baytları değişmez; yalnızca klasör düzeni ve Info.plist burada yazılır.
Android, Microsoft'un Maven paketini Gradle ile kendisi alır.

Kullanım (bir kez, derlemeden önce; her bilgisayarda çalışır):
    python tool/fetch_onnxruntime.py            # yalnızca bu bilgisayarın platformu
    python tool/fetch_onnxruntime.py windows linux ios macos
    python tool/fetch_onnxruntime.py --paket indirilen.nupkg ios   # indirmeden (özet yine denetlenir)

Çıktı (git'e eklenmez):
    windows/third_party/onnxruntime/{include,lib}
    linux/third_party/onnxruntime/{include,x64,arm64}
    third_party/flutter_onnxruntime-*/{ios,macos}/flutter_onnxruntime/onnxruntime-<sürüm>/
"""

import hashlib
import io
import os
import plistlib
import shutil
import struct
import sys
import urllib.request
import zipfile

VERSION = '1.28.0'  # flutter_onnxruntime 1.10.0'ın derlendiği sürüm
URL = f'https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/{VERSION}/microsoft.ml.onnxruntime.{VERSION}.nupkg'

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# İlk indirmede ölçülen özet: sonraki indirmeler birebir aynı paketi almalı.
PIN = os.path.join(ROOT, 'tool', 'onnxruntime.sha256')

# platform → {paketteki klasör: hedef alt klasör}
NATIVE = {
    'windows': {'runtimes/win-x64/native/': 'lib'},
    'linux': {'runtimes/linux-x64/native/': 'x64', 'runtimes/linux-arm64/native/': 'arm64'},
}
REQUIRED = {
    'windows': ('include/onnxruntime_cxx_api.h', 'lib/onnxruntime.lib', 'lib/onnxruntime.dll'),
    'linux': ('include/onnxruntime_cxx_api.h', 'x64/libonnxruntime.so', 'arm64/libonnxruntime.so'),
}


def extract(pkg: zipfile.ZipFile, platform: str) -> bool:
    dest = os.path.join(ROOT, platform, 'third_party', 'onnxruntime')
    copied = 0
    for name in pkg.namelist():
        low = name.lower()
        folder = None
        if low.startswith('build/native/include/') and low.endswith('.h'):
            folder = 'include'
        elif low in ('license', 'license.txt', 'thirdpartynotices.txt'):
            folder = ''
        elif low.endswith(('.dll', '.lib', '.so')):
            folder = next((sub for src, sub in NATIVE[platform].items() if low.startswith(src)), None)
        if folder is None:
            continue
        os.makedirs(os.path.join(dest, folder), exist_ok=True)
        with open(os.path.join(dest, folder, os.path.basename(name)), 'wb') as out:
            out.write(pkg.read(name))
        copied += 1
    print(f'{platform}: {copied} dosya → {dest}')
    missing = [need for need in REQUIRED[platform] if not os.path.exists(os.path.join(dest, need))]
    for need in missing:
        print(f'HATA: {need} bulunamadı', file=sys.stderr)
    return not missing


# --- iPhone ve Mac ---------------------------------------------------------------------------
PLUGIN = os.path.join(ROOT, 'third_party', 'flutter_onnxruntime-1.10.0')
BINDINGS = os.path.join(ROOT, 'third_party', f'onnxruntime_objectivec-{VERSION}')
IOS_ZIP = 'runtimes/ios/native/onnxruntime.xcframework.zip'
IOS_SLICES = ('ios-arm64', 'ios-arm64_x86_64-simulator')  # Mac Catalyst dilimi kullanılmıyor
MAC_DYLIB = 'runtimes/osx-arm64/native/libonnxruntime.dylib'
APPLE = ('ios', 'macos')

_CPU = {0x0100000C: 'arm64', 0x01000007: 'x86_64'}
_PLATFORM = {1: ('macos', None), 2: ('ios', None), 7: ('ios', 'simulator')}
_LC_BUILD_VERSION, _LC_ID_DYLIB = 0x32, 0x0D


def macho_info(data: bytes):
    """Kitaplığın platformunu, türevini, mimarilerini ve (dinamikse) kurulum adını okur."""
    parts = [data]
    if data[:4] == b'\xca\xfe\xba\xbe':  # birden çok mimarili kapsayıcı
        count = struct.unpack_from('>I', data, 4)[0]
        ranges = (struct.unpack_from('>5I', data, 8 + 20 * i)[2:4] for i in range(count))
        parts = [data[offset:offset + size] for offset, size in ranges]
    targets, archs, install_name = set(), [], None
    for part in parts:
        start = part.index(b'\xcf\xfa\xed\xfe')  # durağan arşivde ilk nesne dosyası
        archs.append(_CPU[struct.unpack_from('<I', part, start + 4)[0]])
        pos = start + 32
        for _ in range(struct.unpack_from('<I', part, start + 16)[0]):
            command, size = struct.unpack_from('<2I', part, pos)
            if command == _LC_BUILD_VERSION:
                targets.add(_PLATFORM[struct.unpack_from('<I', part, pos + 8)[0]])
            elif command == _LC_ID_DYLIB:
                name = pos + struct.unpack_from('<I', part, pos + 8)[0]
                install_name = part[name:pos + size].split(b'\0')[0].decode()
            pos += size
    if len(targets) != 1:
        raise ValueError(f'beklenmeyen platform: {targets}')
    platform, variant = targets.pop()
    return platform, variant, sorted(archs), install_name


def write_xcframework(dest: str, libraries: list, headers: dict) -> None:
    """Kitaplık biçiminde xcframework yazar.

    Microsoft'un iOS paketi .framework biçimindedir; Xcode onu uygulamaya gömer ve App Store
    reddeder (ITMS-90208). Kitaplık biçimindeki durağan .a ise yalnızca bağlanır.
    """
    available = []
    for name, data in libraries:
        platform, variant, archs, _ = macho_info(data)
        ident = f"{platform}-{'_'.join(archs)}" + (f'-{variant}' if variant else '')
        # Köprü kaynağı başlıkları "onnxruntime/..." önekiyle ister.
        include = os.path.join(dest, ident, 'Headers', 'onnxruntime')
        os.makedirs(include)
        with open(os.path.join(dest, ident, name), 'wb') as out:
            out.write(data)
        for header, text in headers.items():
            with open(os.path.join(include, header), 'wb') as out:
                out.write(text)
        entry = {
            'BinaryPath': name,
            'HeadersPath': 'Headers',
            'LibraryIdentifier': ident,
            'LibraryPath': name,
            'SupportedArchitectures': archs,
            'SupportedPlatform': platform,
        }
        if variant:
            entry['SupportedPlatformVariant'] = variant
        available.append(entry)
    # En son yazılır: yarım kalan klasörü Xcode geçerli saymasın.
    with open(os.path.join(dest, 'Info.plist'), 'wb') as out:
        plistlib.dump(
            {'AvailableLibraries': available, 'CFBundlePackageType': 'XFWK', 'XCFrameworkFormatVersion': '1.0'}, out)


def install_apple(pkg: zipfile.ZipFile, platform: str) -> bool:
    inner = zipfile.ZipFile(io.BytesIO(pkg.read(IOS_ZIP)))
    framework = 'onnxruntime.xcframework/{}/onnxruntime.framework/'
    folder = framework.format(IOS_SLICES[0]) + 'Headers/'
    headers = {n[len(folder):]: inner.read(n) for n in inner.namelist() if n.startswith(folder) and n.endswith('.h')}
    if platform == 'ios':
        libraries = [('libonnxruntime.a', inner.read(framework.format(s) + 'onnxruntime')) for s in IOS_SLICES]
    else:
        data = pkg.read(MAC_DYLIB)
        # Dosya adı kurulum adıyla aynı olmalı; yoksa uygulama derlenir ama açılışta çöker.
        libraries = [(os.path.basename(macho_info(data)[3]), data)]

    package = os.path.join(PLUGIN, platform, 'flutter_onnxruntime')
    for old in os.listdir(package):  # önceki sürümlerden kalanlar
        if old.startswith('onnxruntime-'):
            shutil.rmtree(os.path.join(package, old))
    dest = os.path.join(package, f'onnxruntime-{VERSION}')
    shutil.copytree(BINDINGS, os.path.join(dest, 'objectivec'), ignore=shutil.ignore_patterns('*.md'))
    write_xcframework(os.path.join(dest, 'onnxruntime.xcframework'), libraries, headers)
    print(f'{platform}: {", ".join(name for name, _ in libraries)}, {len(headers)} başlık → {dest}')
    return True


def main() -> int:
    # Çıktı bir dosyaya / CI'a yönlendirilince Windows'ta eski kod sayfası kullanılır: Türkçe
    # harfler ve ok işareti betiği yarıda keserdi.
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(encoding='utf-8')
    args = sys.argv[1:]
    local = None
    if args[:1] == ['--paket'] and len(args) > 1:
        local, args = args[1], args[2:]
    host = {'win32': ['windows'], 'darwin': list(APPLE)}.get(sys.platform, ['linux'])
    platforms = args or host
    if any(p not in NATIVE and p not in APPLE for p in platforms):
        names = '|'.join([*NATIVE, *APPLE])
        print(f'Kullanım: python tool/fetch_onnxruntime.py [--paket dosya.nupkg] [{names}] ...', file=sys.stderr)
        return 2

    if local:
        with open(local, 'rb') as package:
            data = package.read()
    else:
        print(f'İndiriliyor: {URL}')
        data = urllib.request.urlopen(URL, timeout=120).read()
    digest = hashlib.sha256(data).hexdigest()
    with open(PIN, encoding='utf-8') as pin:
        expected = pin.read().split()[0]
    if expected != digest:
        print(f'HATA: SHA-256 uyuşmuyor ({digest} != {expected})', file=sys.stderr)
        return 1

    pkg = zipfile.ZipFile(io.BytesIO(data))
    ok = all([install_apple(pkg, p) if p in APPLE else extract(pkg, p) for p in platforms])
    # ONNX Runtime'a derlenmiş kitaplıkların bildirimleri uygulamaya gömülür ("Lisanslar" sayfası).
    notices = next(n for n in pkg.namelist() if n.lower() == 'thirdpartynotices.txt')
    target = os.path.join(ROOT, 'assets', 'licenses', 'onnxruntime_third_party_notices.txt')
    with open(target, 'wb') as out:
        out.write(pkg.read(notices).replace(b'\r\n', b'\n'))
    return 0 if ok else 1


if __name__ == '__main__':
    sys.exit(main())
