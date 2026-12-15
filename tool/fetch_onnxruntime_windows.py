"""Windows için ONNX Runtime'ı Microsoft'un RESMÎ NuGet paketinden hazırlar.

flutter_onnxruntime eklentisi Windows'ta ikili dosyaları üçüncü taraf bir aynadan indirir;
PDFree bunun yerine nuget.org'daki Microsoft.ML.OnnxRuntime paketini kullanır ve eklentinin
"sistemde kurulu ONNX Runtime" yolunu (ONNXRUNTIME_ROOT_DIR) besler.

Kullanım (bir kez, derlemeden önce):
    python tool/fetch_onnxruntime_windows.py

Çıktı: windows/third_party/onnxruntime/{include,lib}, LICENSE, ThirdPartyNotices.txt  (git'e eklenmez)
"""

import hashlib
import io
import os
import sys
import urllib.request
import zipfile

VERSION = '1.28.0'  # flutter_onnxruntime 1.10.0'ın derlendiği sürüm
URL = f'https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/{VERSION}/microsoft.ml.onnxruntime.{VERSION}.nupkg'
# İlk indirmede ölçülen özet: sonraki indirmeler birebir aynı paketi almalı.
SHA256 = None  # tool/onnxruntime_windows.sha256 dosyasından okunur

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEST = os.path.join(ROOT, 'windows', 'third_party', 'onnxruntime')
PIN = os.path.join(ROOT, 'tool', 'onnxruntime_windows.sha256')


def main() -> int:
    print(f'İndiriliyor: {URL}')
    data = urllib.request.urlopen(URL, timeout=120).read()
    digest = hashlib.sha256(data).hexdigest()
    expected = open(PIN, encoding='utf-8').read().split()[0] if os.path.exists(PIN) else None
    if expected and expected != digest:
        print(f'HATA: SHA-256 uyuşmuyor ({digest} != {expected})', file=sys.stderr)
        return 1
    if not expected:
        open(PIN, 'w', encoding='utf-8').write(f'{digest}  microsoft.ml.onnxruntime.{VERSION}.nupkg\n')
        print(f'Özet kaydedildi: {digest}')

    pkg = zipfile.ZipFile(io.BytesIO(data))
    os.makedirs(os.path.join(DEST, 'include'), exist_ok=True)
    os.makedirs(os.path.join(DEST, 'lib'), exist_ok=True)
    copied = 0
    for name in pkg.namelist():
        low = name.lower()
        if low.startswith('build/native/include/') and low.endswith('.h'):
            target = os.path.join(DEST, 'include', os.path.basename(name))
        elif low.startswith('runtimes/win-x64/native/') and (low.endswith('.dll') or low.endswith('.lib')):
            target = os.path.join(DEST, 'lib', os.path.basename(name))
        elif low in ('license', 'license.txt', 'thirdpartynotices.txt'):
            # Lisans ve üçüncü taraf bildirimleri (uygulamadaki "Lisanslar" sayfası için)
            target = os.path.join(DEST, os.path.basename(name))
        else:
            continue
        with open(target, 'wb') as out:
            out.write(pkg.read(name))
        copied += 1
    print(f'{copied} dosya → {DEST}')
    # Bildirimler uygulamaya da gömülür (tüm platformlarda aynı ONNX Runtime kullanılır).
    notices = os.path.join(DEST, 'ThirdPartyNotices.txt')
    if os.path.exists(notices):
        target = os.path.join(ROOT, 'assets', 'licenses', 'onnxruntime_third_party_notices.txt')
        with open(notices, 'rb') as src, open(target, 'wb') as out:
            out.write(src.read())
        print(f'Bildirimler → {target}')
    for need in ('include/onnxruntime_cxx_api.h', 'lib/onnxruntime.lib', 'lib/onnxruntime.dll'):
        if not os.path.exists(os.path.join(DEST, need)):
            print(f'HATA: {need} bulunamadı', file=sys.stderr)
            return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
