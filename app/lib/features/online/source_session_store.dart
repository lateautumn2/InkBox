import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter/services.dart';

import '../../data/db/app_database.dart';
import '../../data/platform/platform_bridge.dart';

/// Computes the stable per-source isolation key for session storage, cookies,
/// WebView profiles, and encrypted credentials.
String computeSourceSiteKey(OnlineSource source) {
  final raw = jsonEncode([
    source.engine,
    source.identity,
    source.id,
    source.revision,
  ]);
  return sha256.convert(utf8.encode(raw)).toString();
}

abstract class SourceSecretStore {
  Future<void> write(String key, String value);
  Future<String?> read(String key);
  Future<void> delete(String key);
}

class MemorySourceSecretStore implements SourceSecretStore {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}

class PlatformSourceSecretStore implements SourceSecretStore {
  PlatformSourceSecretStore([PlatformBridge? bridge])
    : _bridge = bridge ?? MethodChannelPlatformBridge();

  final PlatformBridge _bridge;
  final Map<String, String> _fallback = <String, String>{};

  @override
  Future<void> write(String key, String value) async {
    _fallback[key] = value;
    try {
      await _bridge.saveSecret(key, value);
    } on MissingPluginException {
      // Tests and platforms without native keystore keep the in-memory copy.
    } catch (_) {
      // Headless unit tests without ServicesBinding keep the in-memory copy.
    }
  }

  @override
  Future<String?> read(String key) async {
    try {
      final stored = await _bridge.readSecret(key);
      if (stored != null) {
        _fallback[key] = stored;
        return stored;
      }
    } on MissingPluginException {
      // Fall through to in-memory copy.
    } catch (_) {
      // Headless unit tests without ServicesBinding keep the in-memory copy.
    }
    return _fallback[key];
  }

  @override
  Future<void> delete(String key) async {
    _fallback.remove(key);
    try {
      await _bridge.deleteSecret(key);
    } on MissingPluginException {
      // Ignore missing native implementation.
    } catch (_) {
      // Ignore missing native binding.
    }
  }
}

class SourceScriptStateSnapshot {
  SourceScriptStateSnapshot({
    required this.sourceKey,
    required Map<String, String> loginInfo,
    required Map<String, String> loginHeader,
    required Map<String, Map<String, String>> cookiesByHost,
    required this.sourceVariable,
    required Map<String, String> kv,
    required Map<String, SourceCacheEntry> cache,
    required Map<String, Object?> memoryCache,
  }) : loginInfo = Map<String, String>.from(loginInfo),
       loginHeader = Map<String, String>.from(loginHeader),
       cookiesByHost = {
         for (final entry in cookiesByHost.entries)
           entry.key: Map<String, String>.from(entry.value),
       },
       kv = Map<String, String>.from(kv),
       cache = Map<String, SourceCacheEntry>.from(cache),
       memoryCache = Map<String, Object?>.from(memoryCache);

  final String sourceKey;
  Map<String, String> loginInfo;
  bool loginInfoDirty = false;
  bool loginInfoRemoved = false;

  Map<String, String> loginHeader;
  bool loginHeaderDirty = false;
  bool loginHeaderRemoved = false;

  final Map<String, Map<String, String>> cookiesByHost;
  final Set<String> dirtyCookieHosts = <String>{};
  final Set<String> removedCookieHosts = <String>{};

  String sourceVariable;
  bool sourceVariableDirty = false;

  final Map<String, String> kv;
  final Set<String> dirtyKvKeys = <String>{};
  final Set<String> removedKvKeys = <String>{};

  final Map<String, SourceCacheEntry> cache;
  final Set<String> dirtyCacheKeys = <String>{};
  final Set<String> removedCacheKeys = <String>{};

  final Map<String, Object?> memoryCache;
}

class SourceCacheEntry {
  const SourceCacheEntry(this.value, this.expiresAtMs);

  final String value;
  final int? expiresAtMs;

  bool isExpired(int nowMs) => expiresAtMs != null && expiresAtMs! <= nowMs;
}

class _SourceMemoryBucket {
  bool loadedFromDb = false;
  bool loadedLoginInfo = false;
  Map<String, String> loginInfo = <String, String>{};
  Map<String, String> loginHeader = <String, String>{};
  final Map<String, Map<String, String>> cookiesByHost =
      <String, Map<String, String>>{};
  String sourceVariable = '';
  final Map<String, String> kv = <String, String>{};
  final Map<String, SourceCacheEntry> cache = <String, SourceCacheEntry>{};
  final Map<String, Object?> memoryCache = <String, Object?>{};
}

/// Persistent per-source store for Legado & Qingyue login credentials
/// (encrypted via [SourceSecretStore]), login headers, cookies, variables,
/// key-value pairs, and TTL cache entries.
class SourceSessionStore {
  SourceSessionStore({
    AppDatabase? db,
    SourceSecretStore? secrets,
    DateTime Function()? now,
  }) : _db = db,
       _secrets = secrets ??
           (db == null
               ? MemorySourceSecretStore()
               : PlatformSourceSecretStore()),
       _now = now ?? DateTime.now;

  final AppDatabase? _db;
  final SourceSecretStore _secrets;
  final DateTime Function() _now;
  final Map<String, _SourceMemoryBucket> _buckets =
      <String, _SourceMemoryBucket>{};

  static const _cookieAttrs = <String>{
    'path',
    'domain',
    'expires',
    'max-age',
    'secure',
    'httponly',
    'samesite',
    'priority',
    'partitioned',
  };

  _SourceMemoryBucket _bucket(OnlineSource source) =>
      _buckets.putIfAbsent(computeSourceSiteKey(source), _SourceMemoryBucket.new);

  String _secretKey(String siteKey) => 'online_login_info_$siteKey';

  int get _nowMs => _now().millisecondsSinceEpoch;

  /// Ensures persisted database rows and encrypted login info for [source]
  /// are loaded into the in-memory working bucket.
  Future<void> ensureLoaded(OnlineSource source) async {
    final siteKey = computeSourceSiteKey(source);
    final bucket = _bucket(source);
    final db = _db;
    if (db != null && !bucket.loadedFromDb) {
      final rows = await (db.select(db.onlineSourceStates)
            ..where((t) => t.sourceKey.equals(siteKey)))
          .get();
      final nowMs = _nowMs;
      for (final row in rows) {
        if (row.expiresAtMs != null && row.expiresAtMs! <= nowMs) {
          await (db.delete(db.onlineSourceStates)..where(
                (t) =>
                    t.sourceKey.equals(siteKey) &
                    t.kind.equals(row.kind) &
                    t.itemKey.equals(row.itemKey),
              ))
              .go();
          continue;
        }
        switch (row.kind) {
          case 'login_header':
            bucket.loginHeader = _decodeStringMap(row.value);
          case 'cookie':
            final map = _decodeStringMap(row.value);
            if (map.isNotEmpty) {
              bucket.cookiesByHost[row.itemKey] = map;
            }
          case 'source_var':
            bucket.sourceVariable = row.value;
          case 'kv':
            bucket.kv[row.itemKey] = row.value;
          case 'cache':
            bucket.cache[row.itemKey] = SourceCacheEntry(
              row.value,
              row.expiresAtMs,
            );
        }
      }
      bucket.loadedFromDb = true;
    }

    if (!bucket.loadedLoginInfo) {
      final secretJson = await _secrets.read(_secretKey(siteKey));
      if (secretJson != null && secretJson.trim().isNotEmpty) {
        bucket.loginInfo = _decodeStringMap(secretJson);
      }
      bucket.loadedLoginInfo = true;
    }
  }

  Future<void> _upsertRow(
    OnlineSource source, {
    required String kind,
    required String itemKey,
    required String value,
    int? expiresAtMs,
  }) async {
    final db = _db;
    if (db == null || source.id <= 0) return;
    final siteKey = computeSourceSiteKey(source);
    await db
        .into(db.onlineSourceStates)
        .insertOnConflictUpdate(
          OnlineSourceStatesCompanion.insert(
            sourceKey: siteKey,
            sourceId: source.id,
            kind: kind,
            itemKey: itemKey,
            value: value,
            expiresAtMs: Value(expiresAtMs),
          ),
        );
  }

  Future<void> _deleteRow(
    OnlineSource source, {
    required String kind,
    required String itemKey,
  }) async {
    final db = _db;
    if (db == null) return;
    final siteKey = computeSourceSiteKey(source);
    await (db.delete(db.onlineSourceStates)..where(
          (t) =>
              t.sourceKey.equals(siteKey) &
              t.kind.equals(kind) &
              t.itemKey.equals(itemKey),
        ))
        .go();
  }

  // --- Encrypted Login Info ---

  Future<Map<String, String>> loadLoginInfoMap(OnlineSource source) async {
    await ensureLoaded(source);
    return Map<String, String>.unmodifiable(_bucket(source).loginInfo);
  }

  Map<String, String> getLoginInfoMapSync(OnlineSource source) =>
      Map<String, String>.from(_bucket(source).loginInfo);

  Future<String?> getLoginInfoJson(OnlineSource source) async {
    final map = await loadLoginInfoMap(source);
    if (map.isEmpty) return null;
    return jsonEncode(map);
  }

  String? getLoginInfoJsonSync(OnlineSource source) {
    final map = _bucket(source).loginInfo;
    if (map.isEmpty) return null;
    return jsonEncode(map);
  }

  Future<void> putLoginInfo(OnlineSource source, Object? raw) async {
    await ensureLoaded(source);
    final bucket = _bucket(source);
    final siteKey = computeSourceSiteKey(source);
    final parsed = _coerceStringMap(raw);
    bucket.loginInfo = parsed;
    bucket.loadedLoginInfo = true;
    if (parsed.isEmpty) {
      await _secrets.delete(_secretKey(siteKey));
      return;
    }
    await _secrets.write(_secretKey(siteKey), jsonEncode(parsed));
  }

  Future<void> removeLoginInfo(OnlineSource source) async {
    final bucket = _bucket(source);
    bucket.loginInfo = <String, String>{};
    bucket.loadedLoginInfo = true;
    await _secrets.delete(_secretKey(computeSourceSiteKey(source)));
  }

  // --- Login Header ---

  Future<Map<String, String>> loadLoginHeaderMap(OnlineSource source) async {
    await ensureLoaded(source);
    return Map<String, String>.unmodifiable(_bucket(source).loginHeader);
  }

  Map<String, String> getLoginHeaderMapSync(OnlineSource source) =>
      Map<String, String>.from(_bucket(source).loginHeader);

  Future<String?> getLoginHeaderJson(OnlineSource source) async {
    final map = await loadLoginHeaderMap(source);
    if (map.isEmpty) return null;
    return jsonEncode(map);
  }

  String? getLoginHeaderJsonSync(OnlineSource source) {
    final map = _bucket(source).loginHeader;
    if (map.isEmpty) return null;
    return jsonEncode(map);
  }

  Future<void> putLoginHeader(OnlineSource source, Object? raw) async {
    await ensureLoaded(source);
    final cleaned = _sanitizeHeaders(_coerceStringMap(raw));
    final bucket = _bucket(source);
    bucket.loginHeader = cleaned;
    if (cleaned.isEmpty) {
      await _deleteRow(source, kind: 'login_header', itemKey: 'default');
      return;
    }
    await _upsertRow(
      source,
      kind: 'login_header',
      itemKey: 'default',
      value: jsonEncode(cleaned),
    );
    final baseUri = Uri.tryParse(source.sourceUrl);
    if (baseUri != null && baseUri.hasAuthority) {
      final cookieHeader = cleaned['Cookie'] ?? cleaned['cookie'];
      if (cookieHeader != null && cookieHeader.trim().isNotEmpty) {
        await setCookie(source, baseUri, cookieHeader);
      }
    }
  }

  Future<void> removeLoginHeader(OnlineSource source) async {
    _bucket(source).loginHeader = <String, String>{};
    await _deleteRow(source, kind: 'login_header', itemKey: 'default');
  }

  // --- Source Variable & KV ---

  Future<String> loadVariable(OnlineSource source) async {
    await ensureLoaded(source);
    return _bucket(source).sourceVariable;
  }

  String getVariableSync(OnlineSource source) => _bucket(source).sourceVariable;

  Future<void> setVariable(OnlineSource source, String? value) async {
    await ensureLoaded(source);
    final text = value ?? '';
    _bucket(source).sourceVariable = text;
    if (text.isEmpty) {
      await _deleteRow(source, kind: 'source_var', itemKey: 'default');
    } else {
      await _upsertRow(
        source,
        kind: 'source_var',
        itemKey: 'default',
        value: text,
      );
    }
  }

  Future<String?> getKv(OnlineSource source, String key) async {
    await ensureLoaded(source);
    return _bucket(source).kv[key];
  }

  String? getKvSync(OnlineSource source, String key) =>
      _bucket(source).kv[key];

  Map<String, String> allKvSync(OnlineSource source) =>
      Map<String, String>.unmodifiable(_bucket(source).kv);

  Future<void> putKv(OnlineSource source, String key, Object? value) async {
    await ensureLoaded(source);
    final bucket = _bucket(source);
    if (value == null) {
      bucket.kv.remove(key);
      await _deleteRow(source, kind: 'kv', itemKey: key);
      return;
    }
    final text = '$value';
    bucket.kv[key] = text;
    await _upsertRow(source, kind: 'kv', itemKey: key, value: text);
  }

  // --- Cookie Store (per-source, host-scoped) ---

  static Map<String, String> parseCookieString(String? raw) {
    final result = <String, String>{};
    if (raw == null || raw.trim().isEmpty) return result;
    for (final part in raw.split(';')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final eq = trimmed.indexOf('=');
      if (eq <= 0) continue;
      final key = trimmed.substring(0, eq).trim();
      if (key.isEmpty || _cookieAttrs.contains(key.toLowerCase())) continue;
      final value = trimmed.substring(eq + 1).trim();
      result[key] = value;
    }
    return result;
  }

  static String formatCookieMap(Map<String, String> map) {
    if (map.isEmpty) return '';
    return map.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  static String _cookieDomainKey(Uri url) {
    final host = url.host.trim().toLowerCase();
    return host;
  }

  static List<String> _matchingCookieDomains(Uri url) {
    final host = url.host.trim().toLowerCase();
    if (host.isEmpty) return const [];
    final keys = <String>[host];
    final parts = host.split('.');
    if (parts.length > 2) {
      for (var i = 1; i <= parts.length - 2; i++) {
        keys.add(parts.sublist(i).join('.'));
      }
    }
    return keys;
  }

  Future<void> setCookie(OnlineSource source, Uri url, String? cookie) async {
    await ensureLoaded(source);
    final host = _cookieDomainKey(url);
    if (host.isEmpty) return;
    final parsed = parseCookieString(cookie);
    final bucket = _bucket(source);
    if (parsed.isEmpty) {
      bucket.cookiesByHost.remove(host);
      await _deleteRow(source, kind: 'cookie', itemKey: host);
      return;
    }
    bucket.cookiesByHost[host] = parsed;
    await _upsertRow(
      source,
      kind: 'cookie',
      itemKey: host,
      value: jsonEncode(parsed),
    );
  }

  Future<void> replaceCookie(
    OnlineSource source,
    Uri url,
    String? cookie,
  ) async {
    await ensureLoaded(source);
    final host = _cookieDomainKey(url);
    if (host.isEmpty) return;
    final bucket = _bucket(source);
    final current = Map<String, String>.from(
      bucket.cookiesByHost[host] ?? const {},
    );
    current.addAll(parseCookieString(cookie));
    if (current.isEmpty) {
      bucket.cookiesByHost.remove(host);
      await _deleteRow(source, kind: 'cookie', itemKey: host);
      return;
    }
    bucket.cookiesByHost[host] = current;
    await _upsertRow(
      source,
      kind: 'cookie',
      itemKey: host,
      value: jsonEncode(current),
    );
  }

  Future<void> mergeCookieMap(
    OnlineSource source,
    Uri url,
    Map<String, String> values,
  ) async {
    if (values.isEmpty) return;
    await replaceCookie(source, url, formatCookieMap(values));
  }

  Future<void> mergeSetCookies(
    OnlineSource source,
    Uri url,
    Iterable<String> setCookieHeaders, {
    bool skipHttpOnly = false,
  }) async {
    await ensureLoaded(source);
    final host = _cookieDomainKey(url);
    if (host.isEmpty) return;
    final additions = <String, Map<String, String>>{};
    for (final raw in setCookieHeaders) {
      final parts = raw
          .split(';')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (parts.isEmpty) continue;
      final first = parts.first;
      final eq = first.indexOf('=');
      if (eq <= 0) continue;
      final name = first.substring(0, eq).trim();
      final value = first.substring(eq + 1).trim();
      if (name.isEmpty) continue;
      var targetHost = host;
      var isHttpOnly = false;
      for (final attr in parts.skip(1)) {
        final lower = attr.toLowerCase();
        if (lower == 'httponly') {
          isHttpOnly = true;
        } else if (lower.startsWith('domain=')) {
          final domain = lower.substring(7).trim().replaceFirst(RegExp(r'^\.+'), '');
          if (domain.isNotEmpty &&
              (host == domain || host.endsWith('.$domain'))) {
            targetHost = domain;
          }
        }
      }
      if (skipHttpOnly && isHttpOnly) continue;
      additions.putIfAbsent(targetHost, () => <String, String>{})[name] = value;
    }
    if (additions.isEmpty) return;
    final bucket = _bucket(source);
    for (final entry in additions.entries) {
      final current = Map<String, String>.from(
        bucket.cookiesByHost[entry.key] ?? const {},
      )..addAll(entry.value);
      bucket.cookiesByHost[entry.key] = current;
      await _upsertRow(
        source,
        kind: 'cookie',
        itemKey: entry.key,
        value: jsonEncode(current),
      );
    }
  }

  Future<void> removeCookie(OnlineSource source, Uri url) async {
    await ensureLoaded(source);
    final bucket = _bucket(source);
    for (final domain in _matchingCookieDomains(url)) {
      if (bucket.cookiesByHost.remove(domain) != null) {
        await _deleteRow(source, kind: 'cookie', itemKey: domain);
      }
    }
  }

  Future<String> getCookie(OnlineSource source, Uri url) async {
    await ensureLoaded(source);
    return getCookieSync(source, url);
  }

  String getCookieSync(OnlineSource source, Uri url) {
    final bucket = _bucket(source);
    final merged = <String, String>{};
    for (final domain in _matchingCookieDomains(url).reversed) {
      final entries = bucket.cookiesByHost[domain];
      if (entries != null) merged.addAll(entries);
    }
    return formatCookieMap(merged);
  }

  Map<String, String> getCookieMapSync(OnlineSource source, Uri url) {
    final bucket = _bucket(source);
    final merged = <String, String>{};
    for (final domain in _matchingCookieDomains(url).reversed) {
      final entries = bucket.cookiesByHost[domain];
      if (entries != null) merged.addAll(entries);
    }
    return merged;
  }

  Future<Map<String, String>> allCookies(OnlineSource source) async {
    await ensureLoaded(source);
    final merged = <String, String>{};
    for (final map in _bucket(source).cookiesByHost.values) {
      merged.addAll(map);
    }
    return merged;
  }

  Map<String, Map<String, String>> allCookiesByHostSync(OnlineSource source) {
    final cookies = _bucket(source).cookiesByHost;
    return {
      for (final entry in cookies.entries)
        entry.key: Map<String, String>.unmodifiable(entry.value),
    };
  }

  Future<void> clearCookies(OnlineSource source) async {
    final siteKey = computeSourceSiteKey(source);
    _bucket(source).cookiesByHost.clear();
    final db = _db;
    if (db == null) return;
    await (db.delete(db.onlineSourceStates)..where(
          (t) => t.sourceKey.equals(siteKey) & t.kind.equals('cookie'),
        ))
        .go();
  }

  // --- TTL Cache & Memory Cache ---

  Future<void> putCache(
    OnlineSource source,
    String key,
    String value, {
    int saveTimeSeconds = 0,
  }) async {
    await ensureLoaded(source);
    final expiresAtMs = saveTimeSeconds > 0
        ? _nowMs + saveTimeSeconds * 1000
        : null;
    _bucket(source).cache[key] = SourceCacheEntry(value, expiresAtMs);
    await _upsertRow(
      source,
      kind: 'cache',
      itemKey: key,
      value: value,
      expiresAtMs: expiresAtMs,
    );
  }

  Future<String?> getCache(OnlineSource source, String key) async {
    await ensureLoaded(source);
    final bucket = _bucket(source);
    final entry = bucket.cache[key];
    if (entry == null) return null;
    if (entry.isExpired(_nowMs)) {
      bucket.cache.remove(key);
      await _deleteRow(source, kind: 'cache', itemKey: key);
      return null;
    }
    return entry.value;
  }

  Future<void> deleteCache(OnlineSource source, String key) async {
    _bucket(source).cache.remove(key);
    await _deleteRow(source, kind: 'cache', itemKey: key);
  }

  Future<void> clearAuth(OnlineSource source) async {
    await removeLoginInfo(source);
    await removeLoginHeader(source);
    await clearCookies(source);
  }

  Future<void> clearAll(OnlineSource source) async {
    final siteKey = computeSourceSiteKey(source);
    await _secrets.delete(_secretKey(siteKey));
    _buckets.remove(siteKey);
    final db = _db;
    if (db == null) return;
    await (db.delete(
      db.onlineSourceStates,
    )..where((t) => t.sourceKey.equals(siteKey)))
        .go();
  }

  // --- Synchronous JS Script Session Snapshot ---

  Future<SourceScriptStateSnapshot> beginScriptSession(
    OnlineSource source,
  ) async {
    await ensureLoaded(source);
    final bucket = _bucket(source);
    final nowMs = _nowMs;
    bucket.cache.removeWhere((_, entry) => entry.isExpired(nowMs));
    return SourceScriptStateSnapshot(
      sourceKey: computeSourceSiteKey(source),
      loginInfo: bucket.loginInfo,
      loginHeader: bucket.loginHeader,
      cookiesByHost: bucket.cookiesByHost,
      sourceVariable: bucket.sourceVariable,
      kv: bucket.kv,
      cache: bucket.cache,
      memoryCache: bucket.memoryCache,
    );
  }

  Future<void> commitScriptSession(
    OnlineSource source,
    SourceScriptStateSnapshot snapshot,
  ) async {
    await ensureLoaded(source);
    final bucket = _bucket(source);
    final siteKey = computeSourceSiteKey(source);
    if (snapshot.sourceKey != siteKey) return;

    if (snapshot.loginInfoRemoved) {
      await removeLoginInfo(source);
    } else if (snapshot.loginInfoDirty) {
      await putLoginInfo(source, snapshot.loginInfo);
    }

    if (snapshot.loginHeaderRemoved) {
      await removeLoginHeader(source);
    } else if (snapshot.loginHeaderDirty) {
      await putLoginHeader(source, snapshot.loginHeader);
    }

    for (final host in snapshot.removedCookieHosts) {
      bucket.cookiesByHost.remove(host);
      await _deleteRow(source, kind: 'cookie', itemKey: host);
    }
    for (final host in snapshot.dirtyCookieHosts) {
      final cookies = snapshot.cookiesByHost[host];
      if (cookies == null || cookies.isEmpty) {
        bucket.cookiesByHost.remove(host);
        await _deleteRow(source, kind: 'cookie', itemKey: host);
      } else {
        bucket.cookiesByHost[host] = Map<String, String>.from(cookies);
        await _upsertRow(
          source,
          kind: 'cookie',
          itemKey: host,
          value: jsonEncode(cookies),
        );
      }
    }

    if (snapshot.sourceVariableDirty) {
      await setVariable(source, snapshot.sourceVariable);
    }

    for (final key in snapshot.removedKvKeys) {
      bucket.kv.remove(key);
      await _deleteRow(source, kind: 'kv', itemKey: key);
    }
    for (final key in snapshot.dirtyKvKeys) {
      final val = snapshot.kv[key];
      if (val != null) {
        await putKv(source, key, val);
      }
    }

    for (final key in snapshot.removedCacheKeys) {
      bucket.cache.remove(key);
      await _deleteRow(source, kind: 'cache', itemKey: key);
    }
    for (final key in snapshot.dirtyCacheKeys) {
      final entry = snapshot.cache[key];
      if (entry != null && !entry.isExpired(_nowMs)) {
        bucket.cache[key] = entry;
        await _upsertRow(
          source,
          kind: 'cache',
          itemKey: key,
          value: entry.value,
          expiresAtMs: entry.expiresAtMs,
        );
      }
    }

    bucket.memoryCache
      ..clear()
      ..addAll(snapshot.memoryCache);
  }

  /// Applies mutation directives returned from a script execution batch to [snapshot].
  void applyScriptMutations(
    SourceScriptStateSnapshot snapshot,
    Map<String, Object?>? mutations, {
    Uri? defaultBaseUri,
  }) {
    if (mutations == null || mutations.isEmpty) return;

    if (mutations['loginInfoRemoved'] == true) {
      snapshot.loginInfo = <String, String>{};
      snapshot.loginInfoRemoved = true;
      snapshot.loginInfoDirty = false;
    } else if (mutations['loginInfo'] != null) {
      snapshot.loginInfo = _coerceStringMap(mutations['loginInfo']);
      snapshot.loginInfoDirty = true;
      snapshot.loginInfoRemoved = false;
    }

    if (mutations['loginHeaderRemoved'] == true) {
      snapshot.loginHeader = <String, String>{};
      snapshot.loginHeaderRemoved = true;
      snapshot.loginHeaderDirty = false;
    } else if (mutations['loginHeader'] != null) {
      snapshot.loginHeader = _sanitizeHeaders(
        _coerceStringMap(mutations['loginHeader']),
      );
      snapshot.loginHeaderDirty = true;
      snapshot.loginHeaderRemoved = false;
    }

    if (mutations.containsKey('sourceVariable')) {
      snapshot.sourceVariable = '${mutations['sourceVariable'] ?? ''}';
      snapshot.sourceVariableDirty = true;
    }

    final cookiesOp = mutations['cookies'];
    if (cookiesOp is List) {
      for (final item in cookiesOp.whereType<Map>()) {
        final op = '${item['op'] ?? ''}';
        final rawUrl = '${item['url'] ?? ''}';
        final uri =
            Uri.tryParse(rawUrl) ??
            (defaultBaseUri != null && rawUrl.isNotEmpty
                ? defaultBaseUri.resolve(rawUrl)
                : defaultBaseUri);
        final host = uri?.host.trim().toLowerCase() ?? rawUrl.trim().toLowerCase();
        if (host.isEmpty) continue;
        if (op == 'remove') {
          snapshot.cookiesByHost.remove(host);
          snapshot.dirtyCookieHosts.remove(host);
          snapshot.removedCookieHosts.add(host);
        } else if (op == 'set') {
          final parsed = parseCookieString(item['value'] as String?);
          if (parsed.isEmpty) {
            snapshot.cookiesByHost.remove(host);
            snapshot.dirtyCookieHosts.remove(host);
            snapshot.removedCookieHosts.add(host);
          } else {
            snapshot.cookiesByHost[host] = parsed;
            snapshot.dirtyCookieHosts.add(host);
            snapshot.removedCookieHosts.remove(host);
          }
        } else if (op == 'replace') {
          final current = Map<String, String>.from(
            snapshot.cookiesByHost[host] ?? const {},
          )..addAll(parseCookieString(item['value'] as String?));
          if (current.isEmpty) {
            snapshot.cookiesByHost.remove(host);
            snapshot.dirtyCookieHosts.remove(host);
            snapshot.removedCookieHosts.add(host);
          } else {
            snapshot.cookiesByHost[host] = current;
            snapshot.dirtyCookieHosts.add(host);
            snapshot.removedCookieHosts.remove(host);
          }
        }
      }
    }

    final kvOp = mutations['kv'];
    if (kvOp is Map) {
      for (final entry in kvOp.entries) {
        final k = '${entry.key}';
        if (entry.value == null) {
          snapshot.kv.remove(k);
          snapshot.dirtyKvKeys.remove(k);
          snapshot.removedKvKeys.add(k);
        } else {
          snapshot.kv[k] = '${entry.value}';
          snapshot.dirtyKvKeys.add(k);
          snapshot.removedKvKeys.remove(k);
        }
      }
    }

    final cacheOp = mutations['cache'];
    if (cacheOp is Map) {
      final nowMs = _nowMs;
      for (final entry in cacheOp.entries) {
        final k = '${entry.key}';
        final val = entry.value;
        if (val == null) {
          snapshot.cache.remove(k);
          snapshot.dirtyCacheKeys.remove(k);
          snapshot.removedCacheKeys.add(k);
        } else if (val is Map) {
          final text = '${val['value'] ?? ''}';
          final ttl = (val['ttlSeconds'] as num?)?.toInt() ?? 0;
          final exp = ttl > 0 ? nowMs + ttl * 1000 : null;
          snapshot.cache[k] = SourceCacheEntry(text, exp);
          snapshot.dirtyCacheKeys.add(k);
          snapshot.removedCacheKeys.remove(k);
        }
      }
    }

    final memoryOp = mutations['memoryCache'];
    if (memoryOp is Map) {
      for (final entry in memoryOp.entries) {
        final k = '${entry.key}';
        if (entry.value == null) {
          snapshot.memoryCache.remove(k);
        } else {
          snapshot.memoryCache[k] = entry.value;
        }
      }
    }
  }

  static Map<String, String> _decodeStringMap(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return _coerceStringMap(decoded);
    } catch (_) {
      return <String, String>{};
    }
  }

  static Map<String, String> _coerceStringMap(Object? raw) {
    if (raw == null) return <String, String>{};
    Object? decoded = raw;
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return <String, String>{};
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        return <String, String>{};
      }
    }
    if (decoded is Map) {
      return <String, String>{
        for (final entry in decoded.entries)
          if (entry.value != null) '${entry.key}': '${entry.value}',
      };
    }
    return <String, String>{};
  }

  static Map<String, String> _sanitizeHeaders(Map<String, String> headers) {
    final result = <String, String>{};
    for (final entry in headers.entries) {
      final k = entry.key.replaceAll(RegExp(r'[\r\n]'), '').trim();
      if (k.isEmpty) continue;
      final v = entry.value.replaceAll(RegExp(r'[\r\n]'), '');
      result[k] = v;
    }
    return result;
  }
}
