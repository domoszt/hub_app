import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/item_explorador.dart';
import '../models/progresso_arquivo.dart';
import 'google_auth_service.dart';

/// Estado visual da sincronização em nuvem.
enum StatusSync { desconectado, sincronizando, sincronizado, erro }

/// Resultado de uma rodada de sincronização (pull + merge + push) com o `appDataFolder`.
class ResultadoSync {
  final Map<String, String> cursosMesclados;
  final Map<String, ProgressoArquivo> progressoMesclado;
  final Map<String, String> anotacoesMescladas;
  final Map<String, int> timestampsAnotacoes;
  final double velocidadeReproducao;
  final DateTime sincronizadoEm;

  const ResultadoSync({
    required this.cursosMesclados,
    required this.progressoMesclado,
    required this.anotacoesMescladas,
    required this.timestampsAnotacoes,
    required this.velocidadeReproducao,
    required this.sincronizadoEm,
  });
}

/// Serviço de sincronização em nuvem usando a pasta oculta `appDataFolder` do próprio
/// Google Drive do usuário (100% gratuito, zero backend externo, invisível no Drive).
class SyncService {
  static const String _filesEndpoint = 'https://www.googleapis.com/drive/v3/files';
  static const String _uploadEndpoint = 'https://www.googleapis.com/upload/drive/v3/files';
  static const String _nomeArquivoSync = 'hub_app_sync_v2.json';

  final GoogleAuthService authService;
  final http.Client _httpClient;

  String? _syncFileIdCache;

  SyncService({
    required this.authService,
    http.Client? httpClient,
  }) : _httpClient = httpClient ?? http.Client();

  void limparCache() {
    _syncFileIdCache = null;
  }

  /// Executa sincronização bidirecional (pull → merge last-write-wins → push)
  /// apenas para dados sincronizáveis (cursos do Drive e chaves `gdrive://` / `sync://`),
  /// preservando integralmente todos os cursos/dados estritamente locais.
  Future<ResultadoSync> sincronizar({
    required Map<String, String> cursosLocais,
    required Map<String, ProgressoArquivo> progressoLocal,
    required Map<String, String> anotacoesLocais,
    required Map<String, int> timestampsAnotacoesLocais,
    required double velocidadeLocal,
    Set<String> cursosDriveRemovidos = const {},
    Set<String> pastasDriveVinculadasLocalmente = const {},
  }) async {
    final token = await authService.obterAccessTokenValido();

    // 1) Localiza arquivo remoto em appDataFolder (se existir)
    final fileId = await _encontrarArquivoSync(token);
    Map<String, dynamic>? remoto;
    if (fileId != null) {
      remoto = await _baixarJsonSync(token, fileId);
    }

    // 2) Mescla cursos do Drive:
    // - Não duplica no PC atual cursos do Drive que já estão vinculados a uma pasta local aqui
    // - Preserva esses cursos no payload da nuvem para que o outro dispositivo (ex.: Ubuntu) continue vendo-os
    final cursosMesclados = Map<String, String>.from(cursosLocais);
    for (final chaveDriveVinculada in pastasDriveVinculadasLocalmente) {
      cursosMesclados.remove(chaveDriveVinculada);
    }
    final cursosDriveParaPreservarNaNuvem = <String, String>{};
    final cursosRemotosRaw = remoto?['cursosDrive'];
    if (cursosRemotosRaw is Map) {
      cursosRemotosRaw.forEach((k, v) {
        if (k is String && v is String && ePastaDrive(k)) {
          if (pastasDriveVinculadasLocalmente.contains(k)) {
            cursosDriveParaPreservarNaNuvem[k] = v;
          } else if (!cursosMesclados.containsKey(k) && !cursosDriveRemovidos.contains(k)) {
            cursosMesclados[k] = v;
          }
        }
      });
    }

    // 3) Mescla progresso por chave (last-write-wins via atualizadoEmMs)
    final progressoMesclado = Map<String, ProgressoArquivo>.from(progressoLocal);
    final progRemotoRaw = remoto?['progresso'];
    if (progRemotoRaw is Map) {
      progRemotoRaw.forEach((k, v) {
        if (k is String && eChaveVirtual(k)) {
          final rem = ProgressoArquivo.fromDynamic(v);
          final loc = progressoMesclado[k];
          if (loc == null) {
            progressoMesclado[k] = rem;
          } else {
            progressoMesclado[k] = _escolherProgressoMaisRecente(loc, rem);
          }
        }
      });
    }

    // 4) Mescla anotações por chave (last-write-wins via atualizadoEmMs)
    final anotacoesMescladas = Map<String, String>.from(anotacoesLocais);
    final timestampsMesclados = Map<String, int>.from(timestampsAnotacoesLocais);
    final notasRemotasRaw = remoto?['anotacoes'];
    if (notasRemotasRaw is Map) {
      notasRemotasRaw.forEach((k, v) {
        if (k is String && eChaveVirtual(k) && v is Map) {
          final textoRem = v['texto'] is String ? v['texto'] as String : '';
          final tsRem = v['atualizadoEmMs'] is num ? (v['atualizadoEmMs'] as num).toInt() : 0;
          final tsLoc = timestampsMesclados[k] ?? 0;
          if (!anotacoesMescladas.containsKey(k) || tsRem > tsLoc) {
            if (textoRem.trim().isEmpty) {
              anotacoesMescladas.remove(k);
            } else {
              anotacoesMescladas[k] = textoRem;
            }
            timestampsMesclados[k] = tsRem;
          }
        }
      });
    }

    // 5) Velocidade de reprodução (usa remota se existir e local estiver no padrão 1.0)
    double velocidadeFinal = velocidadeLocal;
    final velRem = remoto?['velocidadeReproducao'];
    if (velRem is num && (velocidadeLocal - 1.0).abs() < 0.01) {
      velocidadeFinal = velRem.toDouble().clamp(0.5, 2.0);
    }

    // 6) Monta payload enxuto apenas com dados na nuvem (`gdrive://` e `sync://`)
    final cursosDriveParaEnviar = <String, String>{
      ...cursosDriveParaPreservarNaNuvem,
    };
    cursosMesclados.forEach((k, v) {
      if (ePastaDrive(k)) cursosDriveParaEnviar[k] = v;
    });

    final progressoParaEnviar = <String, dynamic>{};
    progressoMesclado.forEach((k, v) {
      if (eChaveVirtual(k)) progressoParaEnviar[k] = v.toJson();
    });

    final anotacoesParaEnviar = <String, dynamic>{};
    final chavesNotas = <String>{
      ...anotacoesMescladas.keys.where(eChaveVirtual),
      ...timestampsMesclados.keys.where(eChaveVirtual),
    };
    for (final k in chavesNotas) {
      anotacoesParaEnviar[k] = {
        'texto': anotacoesMescladas[k] ?? '',
        'atualizadoEmMs': timestampsMesclados[k] ?? 0,
      };
    }

    final agora = DateTime.now().toUtc();
    final payload = jsonEncode({
      'versao': 2,
      'atualizadoEmMs': agora.millisecondsSinceEpoch,
      'cursosDrive': cursosDriveParaEnviar,
      'progresso': progressoParaEnviar,
      'anotacoes': anotacoesParaEnviar,
      'velocidadeReproducao': velocidadeFinal,
    });

    // 7) Envia (cria ou atualiza) em appDataFolder
    if (fileId == null) {
      _syncFileIdCache = await _criarArquivoSync(token, payload);
    } else {
      await _atualizarArquivoSync(token, fileId, payload);
    }

    return ResultadoSync(
      cursosMesclados: cursosMesclados,
      progressoMesclado: progressoMesclado,
      anotacoesMescladas: anotacoesMescladas,
      timestampsAnotacoes: timestampsMesclados,
      velocidadeReproducao: velocidadeFinal,
      sincronizadoEm: agora,
    );
  }

  static ProgressoArquivo _escolherProgressoMaisRecente(
    ProgressoArquivo local,
    ProgressoArquivo remoto,
  ) {
    if (remoto.atualizadoEmMs > local.atualizadoEmMs) return remoto;
    if (local.atualizadoEmMs > remoto.atualizadoEmMs) return local;
    // Empate de timestamp (ex.: dados legados com 0): mantém maior progresso / concluído
    if (remoto.concluido && !local.concluido) return remoto;
    if (local.concluido && !remoto.concluido) return local;
    return remoto.progresso > local.progresso ? remoto : local;
  }

  Future<String?> _encontrarArquivoSync(String token) async {
    if (_syncFileIdCache != null) return _syncFileIdCache;

    final uri = Uri.parse(_filesEndpoint).replace(
      queryParameters: {
        'spaces': 'appDataFolder',
        'q': "name = '$_nomeArquivoSync' and trashed = false",
        'fields': 'files(id,name)',
        'pageSize': '1',
      },
    );
    final resp = await _httpClient.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    );
    if (resp.statusCode != 200) {
      throw StateError('Falha ao consultar sync na nuvem (${resp.statusCode}).');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final files = (data['files'] as List?) ?? const [];
    if (files.isEmpty) return null;
    final id = (files.first as Map)['id'] as String?;
    _syncFileIdCache = id;
    return id;
  }

  Future<Map<String, dynamic>?> _baixarJsonSync(String token, String fileId) async {
    final uri = Uri.parse('$_filesEndpoint/$fileId?alt=media');
    final resp = await _httpClient.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    );
    if (resp.statusCode == 404) {
      _syncFileIdCache = null;
      return null;
    }
    if (resp.statusCode != 200) {
      throw StateError('Falha ao baixar dados sincronizados (${resp.statusCode}).');
    }
    if (resp.body.trim().isEmpty) return null;
    final decoded = jsonDecode(resp.body);
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  Future<String> _criarArquivoSync(String token, String jsonBody) async {
    const boundary = 'hub_app_sync_boundary_v2';
    final metadata = jsonEncode({
      'name': _nomeArquivoSync,
      'parents': ['appDataFolder'],
    });
    final multipartBody = '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$metadata\r\n'
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$jsonBody\r\n'
        '--$boundary--';

    final uri = Uri.parse('$_uploadEndpoint?uploadType=multipart&fields=id');
    final resp = await _httpClient.post(
      uri,
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'multipart/related; boundary=$boundary',
      },
      body: utf8.encode(multipartBody),
    );
    if (resp.statusCode != 200 && resp.statusCode != 201) {
      throw StateError('Falha ao criar arquivo de sync (${resp.statusCode}).');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return data['id'] as String;
  }

  Future<void> _atualizarArquivoSync(String token, String fileId, String jsonBody) async {
    final uri = Uri.parse('$_uploadEndpoint/$fileId?uploadType=media');
    final resp = await _httpClient.patch(
      uri,
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json; charset=UTF-8',
      },
      body: utf8.encode(jsonBody),
    );
    if (resp.statusCode != 200) {
      throw StateError('Falha ao atualizar sync na nuvem (${resp.statusCode}).');
    }
  }
}
