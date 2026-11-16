import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/helpers.dart'; // constantTimeBytesEquality

import '../../core/security/bruteforce_guard.dart';
import '../../data/repositories/vault_repository.dart';
import 'lan_cert_store.dart';

/// State exposed to the UI through the Riverpod [lanServerProvider].
enum LanServerStatus { stopped, starting, running, error }

class LanServerState {
  const LanServerState({
    required this.status,
    this.address,
    this.port,
    this.fingerprint,
    this.error,
  });

  const LanServerState.stopped()
    : status = LanServerStatus.stopped,
      address = null,
      port = null,
      fingerprint = null,
      error = null;

  final LanServerStatus status;

  /// LAN IP the server is bound to (e.g. '192.168.1.42').
  final String? address;

  /// Port the server is listening on.
  final int? port;

  /// SHA-256 fingerprint of the TLS certificate (XX:XX:XX:...).
  /// The user compares this with their browser's certificate viewer (TOFU).
  final String? fingerprint;

  /// Human-readable error when [status] is [LanServerStatus.error].
  final String? error;

  String get httpsUrl =>
      (address != null && port != null) ? 'https://$address:$port' : '';
}

/// Minimal read-only HTTPS server exposing the unlocked GhostKey vault to a
/// browser on the same LAN.
///
/// ── Authentication ──────────────────────────────────────────────────────────
/// The browser submits the master password over TLS (encrypted wire). The
/// server runs Argon2id locally (the same KDF the app uses) and checks the
/// result against the stored verifier. The password never leaves the phone's
/// memory in plaintext — the TLS session encrypts it in transit between the
/// browser and the phone's local server.
///
/// A one-time challenge nonce is included as defence-in-depth against request
/// replays. With TLS forward secrecy this is redundant but adds no complexity.
///
/// ── Entry data ──────────────────────────────────────────────────────────────
/// GET /api/entries returns id, title, username, url, category, updatedAt.
/// Passwords are only sent on an explicit GET /api/entry/:id/password with a
/// valid session token. This minimises data exposure per request.
///
/// ── Session lifecycle ────────────────────────────────────────────────────────
/// [onVaultLocked] is called by [LanServerNotifier] when [vaultSessionProvider]
/// becomes null. The session token is invalidated immediately. The HTTPS server
/// keeps running so the browser shows the unlock form without a connection
/// error; the user unlocks the vault on the phone and can then re-authenticate.
///
/// ── Transport ───────────────────────────────────────────────────────────────
/// TLS: ECDSA P-256 self-signed certificate (see [LanCertStore]).
/// The browser will show an "untrusted certificate" warning on first use.
/// The user must verify the SHA-256 fingerprint shown in the app before
/// entering their master password (trust-on-first-use / TOFU).
///
/// ── Known limitations (documented in-app) ───────────────────────────────────
/// 1. TOFU is not CA-verified trust. A MITM who intercepts the first TLS
///    connection before the user checks the fingerprint can substitute a cert.
///    Users must check the fingerprint before entering their password.
/// 2. The master password is transmitted (encrypted by TLS) to the phone's
///    local HTTPS server. It is not stored and is used only to verify the key.
/// 3. LAN-only binding is not enforced by OS firewall; a misconfigured router
///    could expose the port beyond the local network.
class LanServer {
  LanServer({
    required BruteforceGuard bruteforceGuard,
    required LanCertStore certStore,
    /// Callback provided by [LanServerNotifier] that runs Argon2id on the
    /// supplied password and returns true iff it matches the vault verifier.
    /// Keeping verification in the notifier prevents LanServer from importing
    /// crypto primitives and keeps its surface area minimal.
    required Future<bool> Function(String password) onVerifyPassword,
    this.port = 7437,
  }) : _guard = bruteforceGuard,
       _certStore = certStore,
       _onVerifyPassword = onVerifyPassword;

  final int port;
  final BruteforceGuard _guard;
  final LanCertStore _certStore;
  final Future<bool> Function(String password) _onVerifyPassword;

  // ── challenge management ──────────────────────────────────────────────────

  /// pending challenge_b64 → expiry. Single-use; pruned after each request.
  final Map<String, DateTime> _challenges = {};
  static const _challengeTtl = Duration(seconds: 60);
  static const _maxPendingChallenges = 10;
  DateTime? _lastChallengeIssuedAt;
  static const _challengeRateLimit = Duration(seconds: 2);

  // ── session ───────────────────────────────────────────────────────────────

  String? _sessionToken;
  DateTime? _lastActivity;
  static const _sessionIdleTimeout = Duration(minutes: 15);
  Timer? _idleTimer;

  // ── vault state (set by notifier, nulled on lock) ─────────────────────────

  VaultRepository? _repository;

  // ── server state ──────────────────────────────────────────────────────────

  HttpServer? _server;
  String? _boundAddress;

  // ── lifecycle ─────────────────────────────────────────────────────────────

  Future<LanServerState> start(VaultRepository repository) async {
    await _stopServer();
    _repository = repository;

    final ip = await _detectLanIp();
    if (ip == null) {
      return const LanServerState(
        status: LanServerStatus.error,
        error: 'No LAN interface found. Connect to a Wi-Fi network first.',
      );
    }

    try {
      final ctx = await _certStore.getOrCreate();
      final fingerprint = await _certStore.getFingerprint();
      _server = await HttpServer.bindSecure(ip, port, ctx, shared: false);
      _boundAddress = ip;
      _server!.listen(
        _handleRequest,
        onError: (Object _) {/* suppress TLS handshake noise */},
      );
      return LanServerState(
        status: LanServerStatus.running,
        address: ip,
        port: port,
        fingerprint: fingerprint,
      );
    } catch (e) {
      _repository = null;
      return LanServerState(
        status: LanServerStatus.error,
        error: 'Failed to start server: $e',
      );
    }
  }

  Future<void> stop() async {
    invalidateSession();
    _challenges.clear();
    _repository = null;
    _boundAddress = null;
    await _stopServer();
  }

  Future<void> _stopServer() async {
    await _server?.close(force: true);
    _server = null;
  }

  /// Called by [LanServerNotifier] when the vault locks.
  /// Invalidates the LAN session immediately; the server keeps running.
  void onVaultLocked() {
    invalidateSession();
    _repository = null;
  }

  /// Called by [LanServerNotifier] when the vault is re-unlocked after a lock.
  /// Updates the repository reference so the browser can re-authenticate.
  void onVaultUnlocked(VaultRepository repository) {
    if (_server != null) _repository = repository;
  }

  void invalidateSession() {
    _sessionToken = null;
    _lastActivity = null;
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  bool get isRunning => _server != null;

  // ── request routing ───────────────────────────────────────────────────────

  Future<void> _handleRequest(HttpRequest req) async {
    _addSecurityHeaders(req.response);

    // DNS rebinding mitigation: validate Host header against bound IP:port.
    // Only exact "ip:port" matches are accepted; hostnames are rejected.
    if (!_isValidHost(req)) {
      _send(req.response, 421, {'error': 'Misdirected Request'});
      return;
    }

    _pruneExpiredChallenges();
    _checkSessionIdle();

    final path = req.uri.path;
    final method = req.method;

    try {
      if (method == 'OPTIONS') {
        // Deny cross-origin pre-flight requests.
        req.response.headers.set('Access-Control-Allow-Origin', 'null');
        _send(req.response, 204, null);
      } else if (path == '/') {
        await _serveUi(req.response);
      } else if (path == '/api/challenge' && method == 'GET') {
        await _handleChallenge(req);
      } else if (path == '/api/unlock' && method == 'POST') {
        await _handleUnlock(req);
      } else if (path == '/api/entries' && method == 'GET') {
        await _handleEntries(req);
      } else if (_isPasswordPath(path) && method == 'GET') {
        await _handlePassword(req, _entryIdFromPath(path));
      } else if (path == '/api/logout' && method == 'POST') {
        await _handleLogout(req);
      } else {
        _send(req.response, 404, {'error': 'Not found'});
      }
    } catch (_) {
      _send(req.response, 500, {'error': 'Internal error'});
    }
  }

  static bool _isPasswordPath(String path) =>
      path.startsWith('/api/entry/') && path.endsWith('/password');

  static String _entryIdFromPath(String path) => path
      .substring('/api/entry/'.length, path.length - '/password'.length);

  // ── handlers ──────────────────────────────────────────────────────────────

  /// GET /api/challenge
  /// Issues a one-time nonce. Rate-limited; honours BruteforceGuard lockout.
  Future<void> _handleChallenge(HttpRequest req) async {
    final bf = await _guard.read();
    if (bf.isLocked) {
      _send(req.response, 423, {
        'error': 'Locked',
        'remainingSeconds': bf.remaining.inSeconds,
      });
      return;
    }

    final now = DateTime.now();
    final last = _lastChallengeIssuedAt;
    if (last != null && now.difference(last) < _challengeRateLimit) {
      _send(req.response, 429, {'error': 'Too many requests'});
      return;
    }
    if (_challenges.length >= _maxPendingChallenges) {
      _send(req.response, 429, {'error': 'Too many pending challenges'});
      return;
    }

    final challengeBytes = Uint8List.fromList(
      List.generate(32, (_) => Random.secure().nextInt(256)),
    );
    final challengeB64 = base64Url.encode(challengeBytes);
    _challenges[challengeB64] = now.add(_challengeTtl);
    _lastChallengeIssuedAt = now;

    _send(req.response, 200, {'challenge': challengeB64});
  }

  /// POST /api/unlock
  ///
  /// JSON body with fields: password (master password string) and
  /// challenge (base64url nonce from GET /api/challenge).
  ///
  /// The password is transmitted encrypted by TLS. The server runs Argon2id
  /// locally and checks the result against the vault verifier. The password
  /// is not stored and is not logged.
  Future<void> _handleUnlock(HttpRequest req) async {
    final bf = await _guard.read();
    if (bf.isLocked) {
      _send(req.response, 423, {
        'error': 'Locked',
        'remainingSeconds': bf.remaining.inSeconds,
      });
      return;
    }

    if (_repository == null) {
      // Vault is locked on the phone — the user must unlock it first.
      _send(req.response, 503, {
        'error': 'Vault is locked on the phone. Unlock the GhostKey app first.',
      });
      return;
    }

    final body = await _readJsonBody(req);
    if (body == null) {
      _send(req.response, 400, {'error': 'Invalid JSON body'});
      return;
    }

    final password = body['password'] as String?;
    final challengeB64 = body['challenge'] as String?;
    if (password == null || password.isEmpty || challengeB64 == null) {
      _send(req.response, 400, {'error': 'Missing password or challenge'});
      return;
    }

    // Single-use challenge: remove immediately regardless of outcome.
    final expiry = _challenges.remove(challengeB64);
    if (expiry == null || expiry.isBefore(DateTime.now())) {
      await _guard.recordFailure();
      _send(req.response, 401, {'error': 'Invalid or expired challenge'});
      return;
    }

    // Verify password via Argon2id (runs in async context; event loop is not
    // blocked because the cryptography package's Argon2id is awaitable).
    // NOTE: password value is intentionally not logged.
    final verified = await _onVerifyPassword(password);

    if (!verified) {
      final next = await _guard.recordFailure();
      if (next.isLocked) {
        _send(req.response, 423, {
          'error': 'Locked',
          'remainingSeconds': next.remaining.inSeconds,
        });
      } else {
        _send(req.response, 401, {'error': 'Authentication failed'});
      }
      return;
    }

    await _guard.reset();
    // Invalidate any existing session before issuing a new token.
    invalidateSession();
    _sessionToken = _generateToken();
    _resetIdleTimer();

    _send(req.response, 200, {'token': _sessionToken});
  }

  /// GET /api/entries
  /// Returns all entries WITHOUT passwords.
  Future<void> _handleEntries(HttpRequest req) async {
    if (!_requireAuth(req)) return;
    final repo = _repository;
    if (repo == null) {
      _send(req.response, 503, {'error': 'Vault unavailable'});
      return;
    }
    final entries = await repo.readAll();
    _resetIdleTimer();
    _send(req.response, 200, {
      'entries': entries
          .map(
            (e) => {
              'id': e.id,
              'title': e.title,
              'username': e.username,
              'url': e.url,
              'category': e.category,
              'updatedAt': e.updatedAt.toIso8601String(),
            },
          )
          .toList(),
    });
  }

  /// GET /api/entry/:id/password
  /// Reveals one password. Logged at the entry level (value never logged).
  Future<void> _handlePassword(HttpRequest req, String id) async {
    if (!_requireAuth(req)) return;
    final repo = _repository;
    if (repo == null) {
      _send(req.response, 503, {'error': 'Vault unavailable'});
      return;
    }
    final entries = await repo.readAll();
    final entry = entries.where((e) => e.id == id).firstOrNull;
    if (entry == null) {
      _send(req.response, 404, {'error': 'Entry not found'});
      return;
    }
    _resetIdleTimer();
    // Password value is intentionally not logged.
    _send(req.response, 200, {'password': entry.password});
  }

  /// POST /api/logout
  Future<void> _handleLogout(HttpRequest req) async {
    if (!_requireAuth(req)) return;
    invalidateSession();
    _send(req.response, 204, null);
  }

  // ── auth helpers ──────────────────────────────────────────────────────────

  bool _requireAuth(HttpRequest req) {
    final header = req.headers.value('authorization') ?? '';
    final token = _sessionToken;
    if (token == null || !header.startsWith('Bearer ')) {
      _send(req.response, 401, {'error': 'Unauthorized'});
      return false;
    }
    final received = header.substring(7);
    // Constant-time comparison using the vetted implementation from
    // package:cryptography/helpers.dart — guards against token-oracle timing.
    final ok = constantTimeBytesEquality.equals(
      utf8.encode(received),
      utf8.encode(token),
    );
    if (!ok) {
      _send(req.response, 401, {'error': 'Unauthorized'});
      return false;
    }
    return true;
  }

  String _generateToken() {
    final bytes = Uint8List.fromList(
      List.generate(32, (_) => Random.secure().nextInt(256)),
    );
    return base64Url.encode(bytes);
  }

  void _resetIdleTimer() {
    _lastActivity = DateTime.now();
    _idleTimer?.cancel();
    _idleTimer = Timer(_sessionIdleTimeout, invalidateSession);
  }

  void _checkSessionIdle() {
    final last = _lastActivity;
    if (last == null) return;
    if (DateTime.now().difference(last) >= _sessionIdleTimeout) {
      invalidateSession();
    }
  }

  // ── request validation ────────────────────────────────────────────────────

  bool _isValidHost(HttpRequest req) {
    final host = req.headers.value('host') ?? '';
    return host == '$_boundAddress:$port';
  }

  void _pruneExpiredChallenges() {
    final now = DateTime.now();
    _challenges.removeWhere((_, expiry) => expiry.isBefore(now));
  }

  static void _addSecurityHeaders(HttpResponse res) {
    res.headers
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('X-Frame-Options', 'DENY')
      ..set(
        'Content-Security-Policy',
        "default-src 'self'; "
            "script-src 'self' 'unsafe-inline'; "
            "style-src 'self' 'unsafe-inline'; "
            "font-src https://fonts.googleapis.com https://fonts.gstatic.com",
      )
      ..set('Access-Control-Allow-Origin', 'null');
  }

  // ── utilities ─────────────────────────────────────────────────────────────

  void _send(HttpResponse res, int status, Map<String, dynamic>? body) {
    res.statusCode = status;
    if (body != null) {
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode(body));
    }
    res.close();
  }

  Future<Map<String, dynamic>?> _readJsonBody(HttpRequest req) async {
    try {
      final raw = await utf8.decoder.bind(req).join();
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _detectLanIp() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLinkLocal: false,
    );
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        final ip = addr.address;
        // Exclude loopback (127.x.x.x) and APIPA (169.254.x.x).
        if (!ip.startsWith('127.') && !ip.startsWith('169.254.')) {
          return ip;
        }
      }
    }
    return null;
  }

  // ── Embedded web UI ───────────────────────────────────────────────────────

  Future<void> _serveUi(HttpResponse res) async {
    res.headers.contentType = ContentType.html;
    res.write(_webUiHtml);
    await res.close();
  }
}

// ── Web UI ─────────────────────────────────────────────────────────────────

const _webUiHtml = r'''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>GhostKey — LAN Access</title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=JetBrains+Mono:wght@300;400;500;600&family=Inter:ital,wght@0,400;0,500;1,400&display=swap" rel="stylesheet">
<style>
:root{--ink:#0A0B0E;--surface:#14161B;--surface-hi:#1C1F26;--ph:#00E5FF;--ph-dim:#00ACC1;--ember:#FF6B6B;--text:#ECECEC;--sec:#8A8E96;--muted:#555960;--line:rgba(255,255,255,.08)}
*{box-sizing:border-box;margin:0;padding:0}
body{background:var(--ink);color:var(--text);font-family:'Inter',sans-serif;min-height:100vh;display:flex;flex-direction:column;align-items:center;padding:24px 16px 60px}
.mono{font-family:'JetBrains Mono',monospace;letter-spacing:.05em}
.brand{color:var(--ph);font-family:'JetBrains Mono',monospace;font-weight:600;font-size:13px;letter-spacing:3px;margin:16px 0 40px}
.card{background:var(--surface);border:1px solid var(--line);padding:28px;width:100%;max-width:480px;margin-bottom:14px}
.section-label{font-family:'JetBrains Mono',monospace;font-size:11px;letter-spacing:2.4px;color:var(--ph);text-transform:uppercase;display:flex;align-items:center;gap:10px;margin-bottom:16px}
.section-label::after{content:'';flex:1;height:1px;background:var(--line)}
h1{font-size:26px;font-weight:400;line-height:1.1;margin-bottom:8px;font-style:italic}
.sub{color:var(--sec);font-size:14px;line-height:1.5;margin-bottom:22px}
.warn{background:rgba(255,107,107,.07);border:1px solid rgba(255,107,107,.28);padding:12px 14px;font-family:'JetBrains Mono',monospace;font-size:11px;letter-spacing:.5px;color:var(--ember);line-height:1.7;margin-bottom:22px}
.warn strong{display:block;margin-bottom:3px;font-size:12px}
input{width:100%;background:var(--surface-hi);border:1px solid var(--line);color:var(--text);font-family:'JetBrains Mono',monospace;font-size:14px;padding:13px 15px;outline:none;margin-bottom:14px;letter-spacing:.4px;-webkit-appearance:none}
input:focus{border-color:var(--ph)}
input::placeholder{color:var(--muted)}
input[type=password]{letter-spacing:2px}
.btn{width:100%;background:var(--ph);color:var(--ink);border:none;padding:15px;font-family:'JetBrains Mono',monospace;font-size:12px;font-weight:600;letter-spacing:2px;cursor:pointer;text-transform:uppercase}
.btn:disabled{opacity:.4;cursor:not-allowed}
.btn.ghost{background:transparent;border:1px solid var(--line);color:var(--sec);margin-top:8px}
.btn.sm{width:auto;padding:7px 14px;font-size:11px;letter-spacing:1.5px}
.err-msg{color:var(--ember);font-family:'JetBrains Mono',monospace;font-size:11px;margin-bottom:10px;min-height:16px;letter-spacing:.5px}
/* vault */
#vault{display:none;width:100%;max-width:800px}
.vault-header{display:flex;align-items:center;justify-content:space-between;margin-bottom:20px}
.search-wrap{position:relative;margin-bottom:10px}
#search-input{padding-right:38px;margin-bottom:0}
.clr{position:absolute;right:12px;top:50%;transform:translateY(-50%);cursor:pointer;color:var(--muted);font-size:20px;line-height:1;user-select:none;display:none}
.cats{display:flex;gap:7px;overflow-x:auto;margin:10px 0 14px;padding-bottom:2px}
.cat-btn{background:transparent;border:1px solid var(--line);color:var(--muted);padding:5px 12px;font-size:10px;letter-spacing:1.6px;cursor:pointer;text-transform:uppercase;white-space:nowrap;font-family:'JetBrains Mono',monospace}
.cat-btn.on{background:var(--ph);color:var(--ink);border-color:var(--ph)}
.meta{font-family:'JetBrains Mono',monospace;font-size:10px;letter-spacing:1.8px;color:var(--muted);text-transform:uppercase;margin-bottom:14px}
.list{border:1px solid var(--line)}
.row{padding:14px 18px;border-bottom:1px solid var(--line);display:flex;align-items:center;gap:10px;cursor:pointer;transition:background .1s}
.row:last-child{border-bottom:none}
.row:hover{background:var(--surface-hi)}
.idx{font-family:'JetBrains Mono',monospace;font-size:10px;color:var(--muted);min-width:26px;letter-spacing:1.5px}
.info{flex:1;min-width:0}
.title{font-size:14px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.subtitle{font-family:'JetBrains Mono',monospace;font-size:10px;color:var(--ph-dim);letter-spacing:1.4px;margin-top:2px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.copy-pw{background:none;border:1px solid var(--line);color:var(--muted);width:auto;padding:5px 9px;font-size:10px;letter-spacing:1px;flex-shrink:0;cursor:pointer;font-family:'JetBrains Mono',monospace}
.empty{text-align:center;padding:50px 20px;color:var(--sec);font-family:'JetBrains Mono',monospace;font-size:12px;letter-spacing:1px}
/* modal */
.backdrop{display:none;position:fixed;inset:0;background:rgba(0,0,0,.72);z-index:100;align-items:center;justify-content:center;padding:16px}
.backdrop.open{display:flex}
.modal{background:var(--surface);border:1px solid var(--line);padding:28px;width:100%;max-width:430px}
.modal-cat{font-family:'JetBrains Mono',monospace;font-size:11px;color:var(--ph);letter-spacing:2px;text-transform:uppercase;margin-bottom:4px}
.modal-title{font-size:20px;font-weight:400;font-style:italic;margin-bottom:3px}
.modal-url{font-family:'JetBrains Mono',monospace;font-size:11px;color:var(--muted);letter-spacing:.5px;margin-bottom:18px}
.field-row{display:flex;gap:8px;align-items:stretch;margin-bottom:14px}
.field-val{font-family:'JetBrains Mono',monospace;font-size:13px;background:var(--surface-hi);border:1px solid var(--line);padding:11px 14px;flex:1;color:var(--text);letter-spacing:.8px;word-break:break-all;min-height:44px;display:flex;align-items:center}
.field-val.masked{color:var(--muted);letter-spacing:3px}
.action-btn{background:none;border:1px solid var(--line);color:var(--sec);width:auto;padding:0 12px;font-size:10px;letter-spacing:1px;flex-shrink:0;cursor:pointer;font-family:'JetBrains Mono',monospace;min-width:60px}
.spinner{display:inline-block;width:14px;height:14px;border:2px solid var(--line);border-top-color:var(--ph);border-radius:50%;animation:spin .6s linear infinite;vertical-align:middle}
@keyframes spin{to{transform:rotate(360deg)}}
.snack{position:fixed;bottom:20px;left:50%;transform:translateX(-50%);background:var(--surface-hi);border:1px solid var(--line);padding:10px 22px;font-family:'JetBrains Mono',monospace;font-size:11px;letter-spacing:1px;opacity:0;transition:opacity .2s;pointer-events:none;white-space:nowrap;z-index:200}
.snack.on{opacity:1}
</style>
</head>
<body>
<div class="brand">ghostkey</div>

<!-- Unlock -->
<div id="unlock">
  <div class="card">
    <div class="section-label">lan access</div>
    <h1>vault unlock.</h1>
    <p class="sub">Enter your master password. It is sent over this encrypted TLS connection to your phone, which verifies it locally.</p>
    <div class="warn">
      <strong>⚠ Verify certificate before unlocking</strong>
      Click the padlock in the browser address bar → Certificate → Fingerprints → SHA-256 and confirm it matches what is shown on your phone. Only proceed if the fingerprints match.
    </div>
    <div class="err-msg" id="err"></div>
    <input type="password" id="pw" placeholder="master password" autocomplete="current-password">
    <button class="btn" id="unlock-btn" onclick="doUnlock()">UNLOCK VAULT</button>
  </div>
  <div class="card">
    <div class="section-label">security notes</div>
    <p style="font-family:'JetBrains Mono',monospace;font-size:11px;color:var(--muted);line-height:1.9;letter-spacing:.35px">
      Read-only access · no data stored in browser<br>
      Session expires after 15 minutes of inactivity<br>
      Your password is encrypted by TLS in transit<br>
      Argon2id verification runs on the phone only<br>
      LAN-only · do not expose port 7437 externally
    </p>
  </div>
</div>

<!-- Vault -->
<div id="vault">
  <div class="card" style="max-width:800px">
    <div class="vault-header">
      <div class="section-label" style="margin-bottom:0;flex:1">vault</div>
      <button class="btn sm ghost mono" onclick="doLogout()" style="margin-left:12px">LOCK</button>
    </div>
    <div class="search-wrap">
      <input type="text" id="search-input" placeholder="search · title · url · username" oninput="onSearch()" autocomplete="off">
      <span class="clr" id="clr" onclick="clearSearch()">×</span>
    </div>
    <div class="cats" id="cats"></div>
    <div class="meta" id="meta"></div>
    <div class="list" id="list"></div>
    <div class="empty" id="empty" style="display:none">no entries match.</div>
  </div>
</div>

<!-- Detail modal -->
<div class="backdrop" id="modal">
  <div class="modal">
    <div class="modal-cat" id="m-cat"></div>
    <div class="modal-title" id="m-title"></div>
    <div class="modal-url" id="m-url"></div>
    <div class="section-label" style="margin-bottom:10px">username</div>
    <div class="field-row" style="margin-bottom:18px">
      <div class="field-val mono" id="m-user"></div>
      <button class="action-btn" onclick="copyText(document.getElementById('m-user').textContent)">COPY</button>
    </div>
    <div class="section-label" style="margin-bottom:10px">password</div>
    <div class="field-row">
      <div class="field-val mono masked" id="m-pw">••••••••••••</div>
      <button class="action-btn" id="reveal-btn" onclick="toggleReveal()">REVEAL</button>
    </div>
    <button class="btn ghost" onclick="closeModal()" style="margin-top:12px">CLOSE</button>
  </div>
</div>

<div class="snack" id="snack"></div>

<script>
const CATS = ['Social','Banking','Work','Email','Shopping','Other'];
let entries = [], filtered = [], token = '';
let curEntry = null, pwRevealed = false;
let searchQ = '', selCat = null;

async function doUnlock() {
  const pw = document.getElementById('pw').value.trim();
  const errEl = document.getElementById('err');
  const btn = document.getElementById('unlock-btn');
  if (!pw) return;
  btn.disabled = true;
  btn.innerHTML = '<span class="spinner"></span>';
  errEl.textContent = '';
  try {
    // 1. Get one-time challenge nonce
    const cr = await fetch('/api/challenge');
    if (cr.status === 423) { const d=await cr.json(); errEl.textContent=`locked · ${d.remainingSeconds}s`; return; }
    if (!cr.ok) throw new Error();
    const { challenge } = await cr.json();

    // 2. Submit password + challenge over TLS
    //    Argon2id runs on the phone; the browser only submits the plaintext
    //    password, which is protected by the TLS session encryption.
    const ur = await fetch('/api/unlock', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ password: pw, challenge })
    });
    if (ur.status === 423) { const d=await ur.json(); errEl.textContent=`locked · ${d.remainingSeconds}s`; return; }
    if (ur.status === 503) { const d=await ur.json(); errEl.textContent=d.error||'vault locked on phone'; return; }
    if (!ur.ok) { errEl.textContent='incorrect master password.'; document.getElementById('pw').value=''; return; }
    const { token: t } = await ur.json();
    token = t;
    document.getElementById('pw').value = '';
    await loadEntries();
    document.getElementById('unlock').style.display = 'none';
    document.getElementById('vault').style.display = 'block';
  } catch(e) {
    errEl.textContent = 'connection error.';
  } finally {
    btn.disabled = false;
    btn.textContent = 'UNLOCK VAULT';
  }
}

async function loadEntries() {
  const r = await apiFetch('/api/entries');
  if (!r) return;
  const { entries: e } = await r.json();
  entries = e;
  renderCats(); applyFilter();
}

async function apiFetch(url, opts={}) {
  try {
    const r = await fetch(url, { ...opts, headers: { 'Authorization': `Bearer ${token}`, ...(opts.headers||{}) } });
    if (r.status === 401) { doLogout(); return null; }
    return r;
  } catch { doLogout(); return null; }
}

function renderCats() {
  const el = document.getElementById('cats'); el.innerHTML = '';
  const mk = (label, cat) => {
    const b = document.createElement('button');
    b.className = 'cat-btn' + (selCat === cat ? ' on' : '');
    b.textContent = label;
    b.onclick = () => { selCat = selCat===cat ? null : cat; renderCats(); applyFilter(); };
    el.appendChild(b);
  };
  mk('ALL', null);
  CATS.forEach(c => mk(c.toUpperCase(), c));
}

function applyFilter() {
  let out = entries;
  if (selCat) out = out.filter(e => e.category === selCat);
  if (searchQ) { const q=searchQ.toLowerCase(); out=out.filter(e=>fuzzy(`${e.title} ${e.url} ${e.username}`.toLowerCase(),q)); }
  filtered = out; renderList();
}

function fuzzy(h, n) {
  let i=0; for(const c of n){const f=h.indexOf(c,i);if(f<0)return false;i=f+1;} return true;
}

function renderList() {
  const list=document.getElementById('list'), emp=document.getElementById('empty'), meta=document.getElementById('meta');
  list.innerHTML='';
  meta.textContent=`${filtered.length} of ${entries.length} entries`;
  if(!filtered.length){list.style.display='none';emp.style.display='block';return;}
  list.style.display='block'; emp.style.display='none';
  filtered.forEach((e,i)=>{
    const row=document.createElement('div'); row.className='row';
    row.innerHTML=`<div class="idx">${String(i).padStart(2,'0')}</div>
      <div class="info"><div class="title">${esc(e.title||'(untitled)')}</div>
      <div class="subtitle">${esc(e.category.toLowerCase())}${e.username?' · '+esc(e.username):''}</div></div>
      <button class="copy-pw mono" onclick="quickCopy(event,'${e.id}')">COPY PW</button>`;
    row.onclick=ev=>{if(!ev.target.closest('.copy-pw'))openModal(e);};
    list.appendChild(row);
  });
}

function esc(s){return s.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;');}

function onSearch(){
  searchQ=document.getElementById('search-input').value.trim();
  document.getElementById('clr').style.display=searchQ?'block':'none';
  applyFilter();
}
function clearSearch(){document.getElementById('search-input').value='';searchQ='';document.getElementById('clr').style.display='none';applyFilter();}

function openModal(e){
  curEntry=e; pwRevealed=false;
  document.getElementById('m-cat').textContent=e.category.toUpperCase();
  document.getElementById('m-title').textContent=e.title||'(untitled)';
  document.getElementById('m-url').textContent=e.url||'';
  document.getElementById('m-user').textContent=e.username||'—';
  const pw=document.getElementById('m-pw'); pw.textContent='••••••••••••'; pw.classList.add('masked');
  document.getElementById('reveal-btn').textContent='REVEAL';
  document.getElementById('modal').classList.add('open');
}
function closeModal(){document.getElementById('modal').classList.remove('open');curEntry=null;}

async function toggleReveal(){
  if(!curEntry)return;
  if(pwRevealed){
    const pw=document.getElementById('m-pw'); pw.textContent='••••••••••••'; pw.classList.add('masked');
    document.getElementById('reveal-btn').textContent='REVEAL'; pwRevealed=false; return;
  }
  const r=await apiFetch(`/api/entry/${curEntry.id}/password`);
  if(!r)return;
  const {password}=await r.json();
  const pw=document.getElementById('m-pw'); pw.textContent=password; pw.classList.remove('masked');
  document.getElementById('reveal-btn').textContent='HIDE'; pwRevealed=true;
}

async function quickCopy(ev,id){
  ev.stopPropagation();
  const r=await apiFetch(`/api/entry/${id}/password`);
  if(!r)return;
  const {password}=await r.json();
  await copyText(password); showSnack('copied · clears in 30s'); clearAfter(password,30000);
}

async function copyText(t){try{await navigator.clipboard.writeText(t);showSnack('copied');}catch{}}

function clearAfter(t,ms){setTimeout(async()=>{try{const c=await navigator.clipboard.readText();if(c===t)await navigator.clipboard.writeText('');}catch{}},ms);}

function showSnack(msg){const e=document.getElementById('snack');e.textContent=msg;e.classList.add('on');setTimeout(()=>e.classList.remove('on'),2500);}

async function doLogout(){
  if(token){try{await apiFetch('/api/logout',{method:'POST'});}catch{}; token='';}
  document.getElementById('vault').style.display='none';
  document.getElementById('unlock').style.display='block';
  document.getElementById('err').textContent='';
  entries=[];filtered=[];curEntry=null;
}

document.getElementById('pw').addEventListener('keydown',e=>{if(e.key==='Enter')doUnlock();});
document.getElementById('modal').addEventListener('click',function(e){if(e.target===this)closeModal();});
</script>
</body>
</html>''';
