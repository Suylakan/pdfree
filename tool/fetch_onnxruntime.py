"""Windows ve Linux için ONNX Runtime'ı Microsoft'un RESMÎ NuGet paketinden hazırlar.

flutter_onnxruntime eklentisi masaüstünde ikili dosyaları üçüncü taraf bir aynadan indirir;
PDFree bunun yerine nuget.org'daki Microsoft.ML.OnnxRuntime paketini kullanır ve eklentinin
"sistemde kurulu ONNX Runtime" yolunu besler (bkz. windows/CMakeLists.txt, linux/CMakeLists.txt).

Kullanım (bir kez, derlemeden önce):
    python tool/fetch_onnxruntime.py            # yalnızca bu bilgisayarın platformu
    python tool/fetch_onnxruntime.py windows linux

Çıktı (git'e eklenmez):
    windows/third_party/onnxruntime/{include,lib}
    linux/third_party/onnxruntime/{include,x64,arm64}
"""

import hashlib
import io
import os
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


def main() -> int:
    host = 'windows' if sys.platform == 'win32' else 'linux' if sys.platform.startswith('linux') else None
    platforms = sys.argv[1:] or ([host] if host else [])
    if not platforms or any(p not in NATIVE for p in platforms):
        print(f'Kullanım: python tool/fetch_onnxruntime.py [{"|".join(NATIVE)}] ...', file=sys.stderr)
        return 2

    print(f'İndiriliyor: {URL}')
    data = urllib.request.urlopen(URL, timeout=120).read()
    digest = hashlib.sha256(data).hexdigest()
    with open(PIN, encoding='utf-8') as pin:
        expected = pin.read().split()[0]
    if expected != digest:
        print(f'HATA: SHA-256 uyuşmuyor ({digest} != {expected})', file=sys.stderr)
        return 1

    pkg = zipfile.ZipFile(io.BytesIO(data))
    ok = all([extract(pkg, p) for p in platforms])
    # ONNX Runtime'a derlenmiş kitaplıkların bildirimleri uygulamaya gömülür ("Lisanslar" sayfası).
    notices = next(n for n in pkg.namelist() if n.lower() == 'thirdpartynotices.txt')
    target = os.path.join(ROOT, 'assets', 'licenses', 'onnxruntime_third_party_notices.txt')
    with open(target, 'wb') as out:
        out.write(pkg.read(notices).replace(b'\r\n', b'\n'))
    return 0 if ok else 1


if __name__ == '__main__':
    sys.exit(main())
