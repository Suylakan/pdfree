/// Genel geri al / yinele geçmişi.
///
/// Durum nesneleri değişmez (immutable) olduğundan her adımda tam bir anlık
/// görüntü saklamak ucuzdur: listeler ve haritalar yapısal olarak paylaşılır.
/// Geri al = önceki anlık görüntüye dönmek.
class UndoHistory<T> {
  UndoHistory(T initial, {this.limit = 100}) : assert(limit > 0), _present = initial;

  UndoHistory._(this.limit, List<T> past, this._present, List<T> future) {
    _past.addAll(past);
    _future.addAll(future);
  }

  /// Saklanacak en fazla geri alma adımı (bellek sınırı).
  final int limit;

  final List<T> _past = [];
  final List<T> _future = [];
  T _present;

  T get present => _present;
  bool get canUndo => _past.isNotEmpty;
  bool get canRedo => _future.isNotEmpty;
  int get undoDepth => _past.length;

  /// Yeni bir durumu kaydeder. Yinele yığını temizlenir.
  void push(T next) {
    if (identical(next, _present)) return;
    _past.add(_present);
    if (_past.length > limit) _past.removeAt(0);
    _future.clear();
    _present = next;
  }

  /// Geçmişe eklemeden mevcut durumu değiştirir (ör. sürükleme sırasındaki ara adımlar).
  void replace(T next) => _present = next;

  T undo() {
    if (!canUndo) return _present;
    _future.add(_present);
    _present = _past.removeLast();
    return _present;
  }

  T redo() {
    if (!canRedo) return _present;
    _past.add(_present);
    _present = _future.removeLast();
    return _present;
  }

  /// Geri al ve yinele adımlarıyla birlikte TÜM geçmişi [convert] ile dönüştürülmüş
  /// yeni bir geçmiş olarak döndürür. Konum ve sınır aynı kalır; bu geçmiş değişmez.
  UndoHistory<R> map<R>(R Function(T state) convert) => UndoHistory<R>._(
    limit,
    [for (final state in _past) convert(state)],
    convert(_present),
    [for (final state in _future) convert(state)],
  );

  /// Geçmişi sıfırlar (ör. yeni belge açıldığında veya kaydedildikten sonra değil).
  void reset(T initial) {
    _past.clear();
    _future.clear();
    _present = initial;
  }
}
