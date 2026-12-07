class TtlCache<K, V> {
  TtlCache({required this.ttl, this.maxEntries = 64});

  final Duration ttl;
  final int maxEntries;
  final Map<K, _TtlEntry<V>> _entries = {};

  V? read(K key) {
    final entry = _entries[key];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.storedAt) > ttl) {
      _entries.remove(key);
      return null;
    }
    return entry.value;
  }

  void write(K key, V value) {
    _entries.remove(key);
    _entries[key] = _TtlEntry(value, DateTime.now());
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  void clear() => _entries.clear();
}

class _TtlEntry<V> {
  _TtlEntry(this.value, this.storedAt);

  final V value;
  final DateTime storedAt;
}
