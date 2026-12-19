import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'plataforma_service.dart';

/// Sessão persistida da Conta Google (salva exclusivamente em `<Documentos>/hub_gdrive_auth.json`).
class SessaoGoogleDrive {
  final String clientId;
  final String clientSecret;
  final String? accessToken;
  final String? refreshToken;
  final DateTime? expiresAt;
  final String? emailUsuario;

  const SessaoGoogleDrive({
    this.clientId = '',
    this.clientSecret = '',
    this.accessToken,
    this.refreshToken,
    this.expiresAt,
    this.emailUsuario,
  });

  static const SessaoGoogleDrive vazia = SessaoGoogleDrive();

  bool get temCredenciais => clientId.trim().isNotEmpty && clientSecret.trim().isNotEmpty;

  bool get conectado =>
      temCredenciais &&
      ((refreshToken != null && refreshToken!.isNotEmpty) ||
          (accessToken != null && accessToken!.isNotEmpty && !tokenExpirado));

  bool get tokenExpirado {
    if (accessToken == null || accessToken!.isEmpty || expiresAt == null) {
      return true;
    }
    return DateTime.now().toUtc().isAfter(
      expiresAt!.toUtc().subtract(const Duration(seconds: 60)),
    );
  }

  SessaoGoogleDrive copyWith({
    String? clientId,
    String? clientSecret,
    String? accessToken,
    String? refreshToken,
    DateTime? expiresAt,
    String? emailUsuario,
    bool limparTokens = false,
  }) {
    return SessaoGoogleDrive(
      clientId: clientId ?? this.clientId,
      clientSecret: clientSecret ?? this.clientSecret,
      accessToken: limparTokens ? null : (accessToken ?? this.accessToken),
      refreshToken: limparTokens ? null : (refreshToken ?? this.refreshToken),
      expiresAt: limparTokens ? null : (expiresAt ?? this.expiresAt),
      emailUsuario: limparTokens ? null : (emailUsuario ?? this.emailUsuario),
    );
  }

  factory SessaoGoogleDrive.fromJson(dynamic raw) {
    if (raw is! Map) return vazia;
    DateTime? exp;
    if (raw['expiresAt'] is String) {
      exp = DateTime.tryParse(raw['expiresAt'] as String);
    }
    return SessaoGoogleDrive(
      clientId: raw['clientId'] is String ? raw['clientId'] as String : '',
      clientSecret: raw['clientSecret'] is String ? raw['clientSecret'] as String : '',
      accessToken: raw['accessToken'] is String ? raw['accessToken'] as String : null,
      refreshToken: raw['refreshToken'] is String ? raw['refreshToken'] as String : null,
      expiresAt: exp,
      emailUsuario: raw['emailUsuario'] is String ? raw['emailUsuario'] as String : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'clientId': clientId,
        'clientSecret': clientSecret,
        if (accessToken != null) 'accessToken': accessToken,
        if (refreshToken != null) 'refreshToken': refreshToken,
        if (expiresAt != null) 'expiresAt': expiresAt!.toUtc().toIso8601String(),
        if (emailUsuario != null) 'emailUsuario': emailUsuario,
      };
}

/// Serviço OAuth 2.0 Desktop (loopback `127.0.0.1`) com PKCE (`S256`) e anti-CSRF (`state`),
/// para leitura do Google Drive (`drive.readonly`), sincronização (`drive.appdata`) e identificação (`userinfo.email`).
class GoogleAuthService {
  static const String _authEndpoint = 'https://accounts.google.com/o/oauth2/v2/auth';
  static const String _tokenEndpoint = 'https://oauth2.googleapis.com/token';
  static const String _revokeEndpoint = 'https://oauth2.googleapis.com/revoke';
  static const String _userInfoEndpoint = 'https://www.googleapis.com/oauth2/v2/userinfo';
  static const Duration _timeoutHttp = Duration(seconds: 20);
  static const String _scopes =
      'https://www.googleapis.com/auth/drive.readonly '
      'https://www.googleapis.com/auth/drive.appdata '
      'https://www.googleapis.com/auth/userinfo.email';

  static const String _embeddedClientId = String.fromEnvironment('GDRIVE_CLIENT_ID');
  static const String _embeddedClientSecret = String.fromEnvironment('GDRIVE_CLIENT_SECRET');

  final http.Client _httpClient;
  final bool _httpClientProprio;
  final Future<Directory> Function() _obterDiretorioBase;
  final String _defaultClientId;
  final String _defaultClientSecret;
  late SessaoGoogleDrive _sessao;

  Future<String>? _refreshEmAndamento;
  HttpServer? _servidorOAuthAtivo;
  Completer<String>? _completerOAuthAtivo;

  GoogleAuthService({
    http.Client? httpClient,
    Future<Directory> Function()? obterDiretorioBase,
    String? defaultClientId,
    String? defaultClientSecret,
  })  : _httpClient = httpClient ?? http.Client(),
        _httpClientProprio = httpClient == null,
        _obterDiretorioBase = obterDiretorioBase ?? getApplicationDocumentsDirectory,
        _defaultClientId = (defaultClientId ?? _embeddedClientId).trim(),
        _defaultClientSecret = (defaultClientSecret ?? _embeddedClientSecret).trim() {
    _sessao = _aplicarCredenciaisPadrao(SessaoGoogleDrive.vazia);
  }

  bool get temCredenciaisEmbutidas =>
      _defaultClientId.isNotEmpty && _defaultClientSecret.isNotEmpty;

  SessaoGoogleDrive _aplicarCredenciaisPadrao(SessaoGoogleDrive sessao) {
    if (!sessao.temCredenciais && temCredenciaisEmbutidas) {
      return sessao.copyWith(
        clientId: _defaultClientId,
        clientSecret: _defaultClientSecret,
      );
    }
    return sessao;
  }

  SessaoGoogleDrive get sessaoAtual => _sessao;

  bool get estaConectado => _sessao.conectado;

  static String _gerarTokenSeguroBase64Url(int numBytes) {
    final rng = Random.secure();
    final bytes = List<int>.generate(numBytes, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static String _gerarCodeChallengeS256(String codeVerifier) {
    final digest = sha256.convert(utf8.encode(codeVerifier));
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }

  Future<File> _arquivoAuth() async {
    final dir = await _obterDiretorioBase();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, 'hub_gdrive_auth.json'));
  }

  Future<SessaoGoogleDrive> carregarSessao() async {
    try {
      final file = await _arquivoAuth();
      if (!await file.exists()) {
        _sessao = _aplicarCredenciaisPadrao(SessaoGoogleDrive.vazia);
        return _sessao;
      }
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        _sessao = _aplicarCredenciaisPadrao(SessaoGoogleDrive.vazia);
        return _sessao;
      }
      _sessao = _aplicarCredenciaisPadrao(SessaoGoogleDrive.fromJson(jsonDecode(raw)));
      return _sessao;
    } catch (e) {
      debugPrint('Erro ao carregar sessão Google Drive: $e');
      _sessao = _aplicarCredenciaisPadrao(SessaoGoogleDrive.vazia);
      return _sessao;
    }
  }

  Future<void> _salvarSessao(SessaoGoogleDrive novaSessao) async {
    _sessao = novaSessao;
    final file = await _arquivoAuth();
    final tmp = File('${file.path}.tmp');
    final conteudo = jsonEncode(novaSessao.toJson());
    tmp.writeAsStringSync(conteudo, flush: true);
    try {
      tmp.renameSync(file.path);
    } on FileSystemException {
      file.writeAsStringSync(conteudo, flush: true);
      if (tmp.existsSync()) {
        try {
          tmp.deleteSync();
        } catch (_) {}
      }
    }
    if (Platform.isLinux) {
      try {
        await Process.run('chmod', ['600', file.path]);
      } catch (_) {}
    }
  }

  /// Salva `Client ID` e `Client Secret` informados manualmente (fallback sem build embutido).
  Future<void> salvarCredenciais({
    required String clientId,
    required String clientSecret,
  }) async {
    final limpoId = clientId.trim();
    final limpoSecret = clientSecret.trim();
    final mudou = limpoId != _sessao.clientId || limpoSecret != _sessao.clientSecret;
    await _salvarSessao(
      _sessao.copyWith(
        clientId: limpoId,
        clientSecret: limpoSecret,
        limparTokens: mudou,
      ),
    );
  }

  /// Cancela imediatamente qualquer login OAuth em andamento e libera a porta loopback.
  Future<void> cancelarConexaoAtual() async {
    final completer = _completerOAuthAtivo;
    _completerOAuthAtivo = null;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(StateError('Conexão cancelada pelo usuário.'));
    }
    final server = _servidorOAuthAtivo;
    _servidorOAuthAtivo = null;
    if (server != null) {
      try {
        await server.close(force: true);
      } catch (_) {}
    }
  }

  /// Abre o navegador padrão na tela oficial de login do Google com PKCE (`S256`) + `state`
  /// anti-CSRF e recebe o código via servidor HTTP temporário em `http://127.0.0.1:<porta>/callback`.
  Future<SessaoGoogleDrive> conectarViaNavegador({
    Future<void> Function(String url)? abrirNavegador,
    Duration timeout = const Duration(minutes: 3),
  }) async {
    if (!_sessao.temCredenciais) {
      throw StateError('Configure o Client ID e Client Secret antes de conectar.');
    }

    await cancelarConexaoAtual();

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = 'http://127.0.0.1:${server.port}/callback';
    final completer = Completer<String>();
    _servidorOAuthAtivo = server;
    _completerOAuthAtivo = completer;

    final stateEsperado = _gerarTokenSeguroBase64Url(16);
    final codeVerifier = _gerarTokenSeguroBase64Url(32);
    final codeChallenge = _gerarCodeChallengeS256(codeVerifier);

    StreamSubscription<HttpRequest>? sub;
    try {
      final authUri = Uri.parse(_authEndpoint).replace(
        queryParameters: {
          'client_id': _sessao.clientId,
          'redirect_uri': redirectUri,
          'response_type': 'code',
          'scope': _scopes,
          'access_type': 'offline',
          'prompt': 'consent',
          'state': stateEsperado,
          'code_challenge': codeChallenge,
          'code_challenge_method': 'S256',
        },
      );

      sub = server.listen((HttpRequest req) async {
        if (req.uri.path != '/callback') {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }
        final erro = req.uri.queryParameters['error'];
        final codigo = req.uri.queryParameters['code'];
        final stateRecebido = req.uri.queryParameters['state'];

        req.response.headers.contentType = ContentType.html;
        if (stateRecebido == null || stateRecebido != stateEsperado) {
          req.response.statusCode = HttpStatus.badRequest;
          req.response.write(
            '<html><body style="background:#18181B;color:#fff;font-family:sans-serif;text-align:center;padding-top:80px">'
            '<h2>Requisição inválida</h2><p>Validação de segurança (state) falhou. Tente conectar novamente pelo HUB App.</p>'
            '</body></html>',
          );
          await req.response.close();
          return;
        }

        if (erro != null || codigo == null || codigo.isEmpty) {
          req.response.write(
            '<html><body style="background:#18181B;color:#fff;font-family:sans-serif;text-align:center;padding-top:80px">'
            '<h2>Conexão cancelada</h2><p>Você já pode fechar esta aba e voltar para o HUB App.</p>'
            '</body></html>',
          );
          await req.response.close();
          if (!completer.isCompleted) {
            completer.completeError(
              StateError(erro != null ? 'Autorização negada pelo Google.' : 'Código OAuth ausente.'),
            );
          }
          return;
        }

        req.response.write(
          '<html><body style="background:#18181B;color:#fff;font-family:sans-serif;text-align:center;padding-top:80px">'
          '<h2 style="color:#448AFF">Conta Google conectada ao HUB App!</h2>'
          '<p>Seus cursos e progresso agora sincronizam automaticamente. Você já pode fechar esta aba.</p>'
          '</body></html>',
        );
        await req.response.close();
        if (!completer.isCompleted) {
          completer.complete(codigo);
        }
      });

      if (abrirNavegador != null) {
        await abrirNavegador(authUri.toString());
      } else {
        await PlataformaService.abrirUrl(authUri.toString());
      }

      final code = await completer.future.timeout(
        timeout,
        onTimeout: () => throw TimeoutException('Tempo esgotado aguardando login no Google.'),
      );
      await sub.cancel();
      sub = null;

      return await _trocarCodigoPorTokens(
        code: code,
        redirectUri: redirectUri,
        codeVerifier: codeVerifier,
      );
    } finally {
      await sub?.cancel();
      if (identical(_servidorOAuthAtivo, server)) {
        _servidorOAuthAtivo = null;
      }
      if (identical(_completerOAuthAtivo, completer)) {
        _completerOAuthAtivo = null;
      }
      await server.close(force: true);
    }
  }

  Future<SessaoGoogleDrive> _trocarCodigoPorTokens({
    required String code,
    required String redirectUri,
    required String codeVerifier,
  }) async {
    final resp = await _httpClient
        .post(
          Uri.parse(_tokenEndpoint),
          headers: {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {
            'code': code,
            'client_id': _sessao.clientId,
            'client_secret': _sessao.clientSecret,
            'redirect_uri': redirectUri,
            'code_verifier': codeVerifier,
            'grant_type': 'authorization_code',
          },
        )
        .timeout(_timeoutHttp);

    if (resp.statusCode != 200) {
      debugPrint('Falha OAuth token (${resp.statusCode}): ${resp.body}');
      throw StateError(
        'Não foi possível autenticar com o Google (HTTP ${resp.statusCode}). Verifique as credenciais e tente novamente.',
      );
    }

    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final accessToken = data['access_token'] as String?;
    final refreshToken = (data['refresh_token'] as String?) ?? _sessao.refreshToken;
    final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;

    if (accessToken == null || accessToken.isEmpty) {
      throw StateError('Token de acesso inválido retornado pelo Google.');
    }

    final email = await _buscarEmailUsuario(accessToken);
    final nova = _sessao.copyWith(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: DateTime.now().toUtc().add(Duration(seconds: expiresIn)),
      emailUsuario: email ?? _sessao.emailUsuario,
    );
    await _salvarSessao(nova);
    return nova;
  }

  Future<String?> _buscarEmailUsuario(String accessToken) async {
    try {
      final resp = await _httpClient
          .get(
            Uri.parse(_userInfoEndpoint),
            headers: {'Authorization': 'Bearer $accessToken'},
          )
          .timeout(_timeoutHttp);
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        return data['email'] as String?;
      }
    } catch (_) {}
    return null;
  }

  /// Retorna um `access_token` válido, renovando via `refresh_token` de forma single-flight
  /// (múltiplos chamadores simultâneos aguardam o mesmo refresh sem competir).
  Future<String> obterAccessTokenValido() async {
    if (!_sessao.tokenExpirado && _sessao.accessToken != null) {
      return _sessao.accessToken!;
    }
    return forcarRefreshToken();
  }

  /// Força renovação do `access_token` via `refresh_token` (ex.: após resposta HTTP 401),
  /// com deduplicação single-flight.
  Future<String> forcarRefreshToken() {
    final emCurso = _refreshEmAndamento;
    if (emCurso != null) return emCurso;

    final futuro = _executarRefreshToken();
    _refreshEmAndamento = futuro;
    futuro.whenComplete(() {
      if (identical(_refreshEmAndamento, futuro)) {
        _refreshEmAndamento = null;
      }
    });
    return futuro;
  }

  Future<String> _executarRefreshToken() async {
    final refresh = _sessao.refreshToken;
    if (!_sessao.temCredenciais || refresh == null || refresh.isEmpty) {
      throw StateError('Sessão do Google Drive expirada. Reconecte sua conta.');
    }

    final resp = await _httpClient
        .post(
          Uri.parse(_tokenEndpoint),
          headers: {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {
            'client_id': _sessao.clientId,
            'client_secret': _sessao.clientSecret,
            'refresh_token': refresh,
            'grant_type': 'refresh_token',
          },
        )
        .timeout(_timeoutHttp);

    if (resp.statusCode != 200) {
      debugPrint('Falha refresh token (${resp.statusCode}): ${resp.body}');
      throw StateError(
        'Não foi possível renovar a sessão do Google (HTTP ${resp.statusCode}). Reconecte sua conta.',
      );
    }

    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final novoToken = data['access_token'] as String?;
    final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
    if (novoToken == null || novoToken.isEmpty) {
      throw StateError('Token renovado inválido.');
    }

    await _salvarSessao(
      _sessao.copyWith(
        accessToken: novoToken,
        expiresAt: DateTime.now().toUtc().add(Duration(seconds: expiresIn)),
      ),
    );
    return novoToken;
  }

  /// Desconecta a conta tentando revogar o token no Google (best-effort) e limpando tokens locais.
  Future<void> desconectar() async {
    final tokenParaRevogar = _sessao.refreshToken ?? _sessao.accessToken;
    if (tokenParaRevogar != null && tokenParaRevogar.isNotEmpty) {
      try {
        await _httpClient
            .post(
              Uri.parse(_revokeEndpoint),
              headers: {'Content-Type': 'application/x-www-form-urlencoded'},
              body: {'token': tokenParaRevogar},
            )
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        // Best-effort: falha de rede nunca impede desconexão local
      }
    }
    await _salvarSessao(_sessao.copyWith(limparTokens: true));
  }

  void dispose() {
    unawaited(cancelarConexaoAtual());
    if (_httpClientProprio) {
      _httpClient.close();
    }
  }
}
