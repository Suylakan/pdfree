import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:pdfium_flutter/pdfium_flutter.dart';

/// PDFium worker isolate'indeki ham çağrılar için küçük yardımcılar.
///
/// Bu dosyadaki her şey YALNIZCA pdfrx'in PDFium worker isolate'inde, bir
/// `BackgroundWorkerTask` adımı içinde çalıştırılmalıdır.

PDFium get pdfium => pdfiumBindings;

/// İşleme açılacak bir PDF dosyası (isolate'ler arası gönderilebilir).
class NativeSource {
  const NativeSource(this.path, this.password);

  final String path;

  /// Kullanıcının açarken girdiği şifre (yalnızca bellekte).
  final String? password;
}

/// [source] dosyasını yeni, bağımsız bir PDFium belgesi olarak açar. Olmazsa `null`.
FPDF_DOCUMENT? loadNativeDocument(NativeSource source) {
  final path = source.path.toNativeUtf8();
  final password = source.password?.toNativeUtf8();
  try {
    final doc = pdfium.FPDF_LoadDocument(path.cast(), password?.cast() ?? ffi.nullptr);
    return doc == ffi.nullptr ? null : doc;
  } finally {
    calloc.free(path);
    if (password != null) calloc.free(password);
  }
}

/// UTF-16LE, sıfır sonlu dize (FPDF_WIDESTRING). Çağıran `calloc.free` ile bırakır.
ffi.Pointer<FPDF_WCHAR> toWide(String s) {
  final units = s.codeUnits;
  final ptr = calloc<FPDF_WCHAR>(units.length + 1);
  for (var i = 0; i < units.length; i++) {
    ptr[i] = units[i];
  }
  ptr[units.length] = 0;
  return ptr;
}

/// "Önce uzunluğu sor, sonra doldur" biçimindeki PDFium UTF-16 dize fonksiyonlarını okur.
/// [read] tampon (bayt) uzunluğunu alır ve gereken bayt sayısını döndürür.
String readWide(int Function(ffi.Pointer<FPDF_WCHAR> buffer, int byteLength) read) {
  final needed = read(ffi.nullptr, 0);
  if (needed <= 2) return '';
  final buffer = calloc<ffi.Uint8>(needed);
  try {
    read(buffer.cast(), needed);
    final units = buffer.cast<ffi.Uint16>().asTypedList(needed ~/ 2);
    final end = units.indexOf(0);
    return String.fromCharCodes(end < 0 ? units : units.sublist(0, end));
  } finally {
    calloc.free(buffer);
  }
}

/// Belgeyi [path] dosyasına TAM (artımsız) ve ŞİFRESİZ kaydeder. Başarılıysa `true`.
///
/// PDFium'un yazma geri çağırımı aynı iş parçacığında, eşzamanlı çalışır;
/// veriler doğrudan diske akar (bellekte tüm dosya tutulmaz).
bool saveNativeDocument(FPDF_DOCUMENT doc, String path) {
  final file = File(path).openSync(mode: FileMode.writeOnly);
  _sink = file;
  final callback = ffi.NativeCallable<_WriteBlockNative>.isolateLocal(_writeBlock, exceptionalReturn: 0);
  final writer = calloc<FPDF_FILEWRITE>();
  try {
    writer.ref
      ..version = 1
      ..WriteBlock = callback.nativeFunction;
    // 3 = FPDF_REMOVE_SECURITY: şifre katmanı burada kaldırılır; gerekirse
    // son işlemde (pdf_rewriter) AES-256 ile yeniden şifrelenir.
    final ok = pdfium.FPDF_SaveAsCopy(doc, writer, 3) != 0;
    file.flushSync();
    return ok;
  } finally {
    _sink = null;
    callback.close();
    calloc.free(writer);
    file.closeSync();
  }
}

RandomAccessFile? _sink;

typedef _WriteBlockNative = ffi.Int Function(ffi.Pointer<FPDF_FILEWRITE>, ffi.Pointer<ffi.Void>, ffi.UnsignedLong);

int _writeBlock(ffi.Pointer<FPDF_FILEWRITE> self, ffi.Pointer<ffi.Void> data, int size) {
  final sink = _sink;
  if (sink == null) return 0;
  if (size > 0) sink.writeFromSync(Uint8List.fromList(data.cast<ffi.Uint8>().asTypedList(size)));
  return 1;
}
