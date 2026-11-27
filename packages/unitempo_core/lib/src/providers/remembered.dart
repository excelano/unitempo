// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

/// The last answer of a read, kept until the read is made again. A read
/// that fails is not kept.
class Remembered<T> {
  Remembered(this._read);

  final Future<T> Function() _read;
  Future<T>? _last;

  /// The kept answer, or a new read when [fresh] or none is kept.
  Future<T> call({bool fresh = false}) {
    if (!fresh && _last != null) return _last!;
    final read = _read();
    _last = read;
    read.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_last, read)) _last = null;
      },
    );
    return read;
  }
}
