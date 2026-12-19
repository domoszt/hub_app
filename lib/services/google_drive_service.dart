import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/item_explorador.dart';
import '../models/progresso_arquivo.dart';
import 'explorador_service.dart';
import 'google_auth_service.dart';

/// Serviço de leitura da Google Drive API v3 (estritamente somente leitura).
/// Suporta chaves de sincronização canônicas (`sync://<driveRootId>/<caminhoRelativo>`),
/// validação de IDs, retry automático em 401/429/5xx e cache resiliente contra falhas de rede.
class GoogleDriveService {
  static const String _filesEndpoint = 'https://www.googleapis.com/drive/v3/files';
  static const String _mimePasta = 'application/vnd.google-apps.folder';
  static const Duration _timeoutHttp = Duration(seconds: 20);
  static final RegExp _regexIdDriveValido = RegExp(r'^[a-zA-Z0-9_-]+$');

  final GoogleAuthService authService;
  final http.Client _httpClient;
  final bool _httpClientProprio;

  final Map<String, List<ItemExplorador>> _cacheListagem = {};
  final Map<String, String> _cacheNomes = {};
  final Map<String, EstatisticasProgresso> _cacheEstatisticas = {};

  GoogleDriveService({
    required this.authService,
    http.Client? httpClient,
  })  : _httpClient = httpClient ?? http.Client(),
        _httpClientProprio = httpClient == null;

  static bool eIdDriveValido(String id) =>
      id == 'root' || (id.isNotEmpty && _regexIdDriveValido.hasMatch(id));

  static String _validarIdDrive(String chaveOuId) {
    final id = extrairIdDrive(chaveOuId) ?? chaveOuId.trim();
    if (!eIdDriveValido(id)) {
      throw ArgumentError('ID do Google Drive inválido.');
    }
    return id;
  }

  void invalidarCacheEstatisticas() {
    _cacheEstatisticas.clear();
  }

  void limparTodosOsCaches() {
    _cacheListagem.clear();
    _cacheNomes.clear();
    _cacheEstatisticas.clear();
  }

  EstatisticasProgresso? obterEstatisticaEmCache(String chavePasta) {
    return _cacheEstatisticas[chavePasta];
  }

  String? obterNomeEmCache(String chaveOuId) {
    final id = extrairIdDrive(chaveOuId) ?? chaveOuId;
    return _cacheNomes[id];
  }

  Future<http.Response> _getAutenticado(Uri uri) async {
    String token = await authService.obterAccessTokenValido();
    bool jaRenovou401 = false;

    for (var tentativa = 0; tentativa < 3; tentativa++) {
      final resp = await _httpClient
          .get(uri, headers: {'Authorization': 'Bearer $token'})
          .timeout(_timeoutHttp);

      if (resp.statusCode == 401 && !jaRenovou401) {
        jaRenovou401 = true;
        token = await authService.forcarRefreshToken();
        continue;
      }

      if ((resp.statusCode == 429 || resp.statusCode == 500 || resp.statusCode == 503) &&
          tentativa < 2) {
        await Future.delayed(Duration(milliseconds: tentativa == 0 ? 300 : 700));
        continue;
      }

      return resp;
    }

    throw StateError('Falha temporária ao consultar Google Drive.');
  }

  /// Lista pastas de nível raiz no "Meu Drive" ou em "Compartilhados comigo".
  Future<List<ItemExplorador>> listarPastasRaiz({
    bool compartilhadosComigo = false,
  }) async {
    final query = compartilhadosComigo
        ? "sharedWithMe = true and mimeType = '$_mimePasta' and trashed = false"
        : "'root' in parents and mimeType = '$_mimePasta' and trashed = false";

    final itens = await _executarQueryArquivos(query);
    itens.sort((a, b) => ExploradorService.comparacaoNatural(
          a.nome.toLowerCase(),
          b.nome.toLowerCase(),
        ));
    return itens;
  }

  /// Lista subpastas e arquivos de uma pasta do Google Drive (com cache em memória).
  /// Se `chaveCursoRaiz` e `prefixoRelativo` forem informados, preenche `chaveSync`
  /// (`sync://<rootId>/<relativo>`) em cada arquivo para sincronização Local ↔ Drive.
  Future<List<ItemExplorador>> listarPasta(
    String chaveOuIdPasta, {
    bool forcarAtualizacao = false,
    String? chaveCursoRaiz,
    String prefixoRelativo = '',
  }) async {
    final folderId = extrairIdDrive(chaveOuIdPasta) ?? chaveOuIdPasta.trim();
    if (!eIdDriveValido(folderId)) return const [];

    List<ItemExplorador> base;
    if (!forcarAtualizacao && _cacheListagem.containsKey(folderId)) {
      base = _cacheListagem[folderId]!;
    } else {
      final query = "'$folderId' in parents and trashed = false";
      base = await _executarQueryArquivos(query);
      _cacheListagem[folderId] = base;
    }

    if (chaveCursoRaiz == null) return base;
    final rootId = extrairIdDrive(chaveCursoRaiz) ?? chaveCursoRaiz.trim();
    if (!eIdDriveValido(rootId)) return base;

    return base.map((item) {
      if (item.isPasta) return item;
      final rel = prefixoRelativo.isEmpty ? item.nome : '$prefixoRelativo/${item.nome}';
      return ItemExplorador(
        chave: item.chave,
        nome: item.nome,
        isPasta: false,
        dataModificacao: item.dataModificacao,
        origem: item.origem,
        chaveSync: criarChaveSyncRelativa(rootId, rel),
      );
    }).toList();
  }

  /// Obtém o nome real de uma pasta ou arquivo do Drive (usando cache quando disponível).
  Future<String?> obterNomeItem(String chaveOuId) async {
    final id = extrairIdDrive(chaveOuId) ?? chaveOuId.trim();
    if (!eIdDriveValido(id)) return null;
    if (_cacheNomes.containsKey(id)) return _cacheNomes[id];

    final uri = Uri.parse('$_filesEndpoint/${Uri.encodeComponent(id)}').replace(
      queryParameters: {
        'fields': 'id,name,mimeType',
        'supportsAllDrives': 'true',
      },
    );

    final resp = await _getAutenticado(uri);
    if (resp.statusCode != 200) return null;

    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final nome = data['name'] as String?;
    if (nome != null && nome.isNotEmpty) {
      _cacheNomes[id] = nome;
    }
    return nome;
  }

  /// Lista recursivamente todas as chaves de progresso (`chaveSync` se `chaveCursoRaiz` for
  /// informada, ou `gdrive://file/<id>`) de arquivos de estudo dentro de uma pasta do Drive.
  Future<List<String>> listarArquivosDeEstudoRecursivo(
    String chavePasta, {
    String? chaveCursoRaiz,
    String prefixoRelativo = '',
  }) async {
    final itens = await listarPasta(
      chavePasta,
      chaveCursoRaiz: chaveCursoRaiz,
      prefixoRelativo: prefixoRelativo,
    );
    final resultado = <String>[];

    for (final item in itens) {
      if (item.isPasta) {
        final novoPrefixo =
            prefixoRelativo.isEmpty ? item.nome : '$prefixoRelativo/${item.nome}';
        resultado.addAll(
          await listarArquivosDeEstudoRecursivo(
            item.chave,
            chaveCursoRaiz: chaveCursoRaiz,
            prefixoRelativo: novoPrefixo,
          ),
        );
      } else if (ExploradorService.eArquivoDeEstudo(item.nome)) {
        resultado.add(item.chaveProgresso);
      }
    }
    return resultado;
  }

  /// Calcula recursivamente estatísticas de progresso de uma pasta do Drive,
  /// buscando tanto pela chave canônica `sync://...` quanto pela chave `gdrive://file/...`.
  /// Nunca grava resultado parcial/zerado no cache quando ocorre falha de rede.
  Future<EstatisticasProgresso> calcularEstatisticasRecursivas(
    String chavePasta,
    Map<String, ProgressoArquivo> progressoGlobal, {
    String? chaveCursoRaiz,
    String prefixoRelativo = '',
  }) async {
    final res = await _calcularEstatisticasInterno(
      chavePasta,
      progressoGlobal,
      chaveCursoRaiz: chaveCursoRaiz,
      prefixoRelativo: prefixoRelativo,
    );
    return res.stats;
  }

  Future<({EstatisticasProgresso stats, bool houveErro})> _calcularEstatisticasInterno(
    String chavePasta,
    Map<String, ProgressoArquivo> progressoGlobal, {
    String? chaveCursoRaiz,
    String prefixoRelativo = '',
  }) async {
    final cached = _cacheEstatisticas[chavePasta];
    if (cached != null) return (stats: cached, houveErro: false);

    final raizEfetiva = chaveCursoRaiz ?? chavePasta;
    int totalArquivos = 0;
    int arquivosConcluidos = 0;
    double somaProgresso = 0.0;
    bool houveErro = false;

    try {
      final itens = await listarPasta(
        chavePasta,
        chaveCursoRaiz: raizEfetiva,
        prefixoRelativo: prefixoRelativo,
      );
      for (final item in itens) {
        if (item.isPasta) {
          final novoPrefixo =
              prefixoRelativo.isEmpty ? item.nome : '$prefixoRelativo/${item.nome}';
          final filho = await _calcularEstatisticasInterno(
            item.chave,
            progressoGlobal,
            chaveCursoRaiz: raizEfetiva,
            prefixoRelativo: novoPrefixo,
          );
          if (filho.houveErro) houveErro = true;
          totalArquivos += filho.stats.totalArquivos;
          arquivosConcluidos += filho.stats.arquivosConcluidos;
          somaProgresso += filho.stats.somaProgresso;
        } else if (ExploradorService.eArquivoDeEstudo(item.nome)) {
          totalArquivos++;
          final registro = progressoGlobal[item.chaveProgresso] ??
              progressoGlobal[item.chave];
          if (registro != null) {
            somaProgresso += registro.progresso;
            if (registro.concluido) {
              arquivosConcluidos++;
            }
          }
        }
      }
    } catch (_) {
      houveErro = true;
    }

    final stats = EstatisticasProgresso(
      somaProgresso,
      totalArquivos,
      arquivosConcluidos,
    );
    if (!houveErro) {
      _cacheEstatisticas[chavePasta] = stats;
    }
    return (stats: stats, houveErro: houveErro);
  }

  /// Gera URL autenticada (`alt=media`) e cabeçalho `Authorization` para streaming
  /// direto no `media_kit` (`libmpv`).
  Future<({String url, Map<String, String> headers})> obterMidiaStreaming(
    String chaveArquivo, {
    bool forcarNovoToken = false,
  }) async {
    final fileId = _validarIdDrive(chaveArquivo);
    final token = forcarNovoToken
        ? await authService.forcarRefreshToken()
        : await authService.obterAccessTokenValido();
    final url = '$_filesEndpoint/${Uri.encodeComponent(fileId)}?alt=media&supportsAllDrives=true';
    return (
      url: url,
      headers: {'Authorization': 'Bearer $token'},
    );
  }

  /// Retorna o link oficial de visualização no navegador para PDFs, textos ou abertura externa.
  static String urlVisualizacaoNavegador(String chaveArquivo) {
    final fileId = _validarIdDrive(chaveArquivo);
    return 'https://drive.google.com/file/d/${Uri.encodeComponent(fileId)}/view';
  }

  Future<List<ItemExplorador>> _executarQueryArquivos(String query) async {
    final itens = <ItemExplorador>[];
    String? nextPageToken;

    do {
      final params = <String, String>{
        'q': query,
        'fields': 'nextPageToken,files(id,name,mimeType,modifiedTime)',
        'pageSize': '1000',
        'supportsAllDrives': 'true',
        'includeItemsFromAllDrives': 'true',
        'pageToken': ?nextPageToken,
      };
      final uri = Uri.parse(_filesEndpoint).replace(queryParameters: params);
      final resp = await _getAutenticado(uri);

      if (resp.statusCode == 401) {
        throw StateError('Sessão do Google Drive expirada. Reconecte sua conta.');
      }
      if (resp.statusCode != 200) {
        throw StateError('Erro ao consultar Google Drive (${resp.statusCode}).');
      }

      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final files = (data['files'] as List?) ?? const [];

      for (final raw in files) {
        if (raw is! Map<String, dynamic>) continue;
        final id = raw['id'] as String?;
        final nome = raw['name'] as String?;
        final mime = raw['mimeType'] as String? ?? '';
        if (id == null || !eIdDriveValido(id) || nome == null || nome.startsWith('.')) {
          continue;
        }

        final isPasta = mime == _mimePasta;
        final modified = raw['modifiedTime'] is String
            ? (DateTime.tryParse(raw['modifiedTime'] as String) ??
                DateTime.fromMillisecondsSinceEpoch(0))
            : DateTime.fromMillisecondsSinceEpoch(0);

        _cacheNomes[id] = nome;
        itens.add(
          ItemExplorador(
            chave: isPasta ? criarChavePastaDrive(id) : criarChaveArquivoDrive(id),
            nome: nome,
            isPasta: isPasta,
            dataModificacao: modified,
            origem: OrigemItem.googleDrive,
          ),
        );
      }

      nextPageToken = data['nextPageToken'] as String?;
    } while (nextPageToken != null && nextPageToken.isNotEmpty);

    return itens;
  }

  void dispose() {
    if (_httpClientProprio) {
      _httpClient.close();
    }
  }
}
