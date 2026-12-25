import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

Uint8List? _decodeBase64Payload(String b64) {
  try {
    return base64Decode(b64);
  } catch (_) {
    return null;
  }
}

/// Shared non-blocking media caches and pooled HTTP client to keep UI builds
/// free of repeated synchronous `File.existsSync()` checks and heavy
/// `base64Decode()` work on the Dart UI isolate.
class MediaDecodeCache {
  MediaDecodeCache._();

  static const int _maxExistsEntries = 512;
  static const int _maxImageEntries = 120;
  static const int _asyncDecodeThreshold = 24 * 1024;

  static final LinkedHashMap<String, bool> _existsCache =
      LinkedHashMap<String, bool>();
  static final Set<String> _existsInflight = <String>{};

  static final LinkedHashMap<String, Uint8List> _dataUriCache =
      LinkedHashMap<String, Uint8List>();
  static final Set<String> _dataUriInflight = <String>{};

  static final HttpClient sharedHttpClient = HttpClient()
    ..connectionTimeout = const Duration(seconds: 6);

  /// Returns cached existence result immediately (null while resolving).
  /// Never blocks the UI isolate with synchronous disk I/O.
  static bool? fileExistsCached(String path, {VoidCallback? onResolved}) {
    final clean = path.trim();
    if (clean.isEmpty) return false;
    final cached = _existsCache.remove(clean);
    if (cached != null) {
      _existsCache[clean] = cached;
      return cached;
    }
    if (_existsInflight.add(clean)) {
      File(clean)
          .exists()
          .then((exists) {
            _existsInflight.remove(clean);
            _existsCache[clean] = exists;
            if (_existsCache.length > _maxExistsEntries) {
              _existsCache.remove(_existsCache.keys.first);
            }
            onResolved?.call();
          })
          .catchError((Object _) {
            _existsInflight.remove(clean);
            _existsCache[clean] = false;
            onResolved?.call();
          });
    }
    return null;
  }

  /// Decodes a `data:image/...;base64,...` URI with bounded LRU caching.
  /// Large payloads (>24 KB) are decoded off the UI isolate via `compute()`.
  static Uint8List? decodeDataUri(String dataUri, {VoidCallback? onDecoded}) {
    final cached = _dataUriCache.remove(dataUri);
    if (cached != null) {
      _dataUriCache[dataUri] = cached;
      return cached;
    }
    final comma = dataUri.indexOf(',');
    if (comma < 0) return null;
    final payload = dataUri.substring(comma + 1);
    if (payload.isEmpty) return null;

    if (payload.length <= _asyncDecodeThreshold) {
      final bytes = _decodeBase64Payload(payload);
      if (bytes != null) {
        _dataUriCache[dataUri] = bytes;
        if (_dataUriCache.length > _maxImageEntries) {
          _dataUriCache.remove(_dataUriCache.keys.first);
        }
      }
      return bytes;
    }

    if (_dataUriInflight.add(dataUri)) {
      compute(_decodeBase64Payload, payload)
          .then((bytes) {
            _dataUriInflight.remove(dataUri);
            if (bytes != null) {
              _dataUriCache[dataUri] = bytes;
              if (_dataUriCache.length > _maxImageEntries) {
                _dataUriCache.remove(_dataUriCache.keys.first);
              }
              onDecoded?.call();
            }
          })
          .catchError((Object _) {
            _dataUriInflight.remove(dataUri);
          });
    }
    return null;
  }
}
