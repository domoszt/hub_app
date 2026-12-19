import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/item_explorador.dart';
import '../models/progresso_arquivo.dart';
import 'explorador_service.dart';
import 'google_auth_service.dart';

/// Serviço de leitura da Google Drive API v3 (estritamente somente leitura).
/// Suporta chaves de sincronização canônicas (`sync://<driveRootId>/<caminhoRelativo>`)
/// para que cursos do Drive no Ubuntu compartilhem progresso 1:1 com pastas locais
/// vinculadas no Windows.
class GoogleDriveService {
  static const String _filesEndpoint = 'https://www.googleapis.com/drive/v3/files';
  static const String _mimePasta = 'application/vnd.google-apps.folder';

  final GoogleAuthService authService;
  final http.Client _httpClient;

  final Map<String, List<ItemExplorador>> _cacheListagem = {};
  final Map<String, String> _cacheNomes = {};
  final Map<String, EstatisticasProgresso> _cacheEstatisticas = {};

  GoogleDriveService({
    required this.authService,
    http.Client? httpClient,
  }) : _httpClient = httpClient ?? http.Client();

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
    if (folderId.isEmpty) return const [];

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
    if (rootId.isEmpty) return base;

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
    if (id.isEmpty) return null;
    if (_cacheNomes.containsKey(id)) return _cacheNomes[id];

    final token = await authService.obterAccessTokenValido();
    final uri = Uri.parse('$_filesEndpoint/$id').replace(
      queryParameters: {
        'fields': 'id,name,mimeType',
        'supportsAllDrives': 'true',
      },
    );

    final resp = await _httpClient.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    );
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
  Future<EstatisticasProgresso> calcularEstatisticasRecursivas(
    String chavePasta,
    Map<String, ProgressoArquivo> progressoGlobal, {
    String? chaveCursoRaiz,
    String prefixoRelativo = '',
  }) async {
    final cached = _cacheEstatisticas[chavePasta];
    if (cached != null) return cached;

    final raizEfetiva = chaveCursoRaiz ?? chavePasta;
    int totalArquivos = 0;
    int arquivosConcluidos = 0;
    double somaProgresso = 0.0;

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
          final statsFilho = await calcularEstatisticasRecursivas(
            item.chave,
            progressoGlobal,
            chaveCursoRaiz: raizEfetiva,
            prefixoRelativo: novoPrefixo,
          );
          totalArquivos += statsFilho.totalArquivos;
          arquivosConcluidos += statsFilho.arquivosConcluidos;
          somaProgresso += statsFilho.somaProgresso;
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
      // Falhas de rede/permissão não devem derrubar a interface
    }

    final stats = EstatisticasProgresso(
      somaProgresso,
      totalArquivos,
      arquivosConcluidos,
    );
    _cacheEstatisticas[chavePasta] = stats;
    return stats;
  }

  /// Gera URL autenticada (`alt=media`) e cabeçalho `Authorization` para streaming
  /// direto no `media_kit` (`libmpv`).
  Future<({String url, Map<String, String> headers})> obterMidiaStreaming(
    String chaveArquivo,
  ) async {
    final fileId = extrairIdDrive(chaveArquivo) ?? chaveArquivo.trim();
    if (fileId.isEmpty) {
      throw ArgumentError('ID de arquivo do Google Drive inválido.');
    }
    final token = await authService.obterAccessTokenValido();
    final url = '$_filesEndpoint/$fileId?alt=media&supportsAllDrives=true';
    return (
      url: url,
      headers: {'Authorization': 'Bearer $token'},
    );
  }

  /// Retorna o link oficial de visualização no navegador para PDFs, textos ou abertura externa.
  static String urlVisualizacaoNavegador(String chaveArquivo) {
    final fileId = extrairIdDrive(chaveArquivo) ?? chaveArquivo.trim();
    return 'https://drive.google.com/file/d/$fileId/view';
  }

  Future<List<ItemExplorador>> _executarQueryArquivos(String query) async {
    final token = await authService.obterAccessTokenValido();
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
      final resp = await _httpClient.get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      );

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
        if (id == null || nome == null || nome.startsWith('.')) continue;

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
}
