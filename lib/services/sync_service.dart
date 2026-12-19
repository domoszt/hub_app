import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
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
  final Map<String, int> cursosDriveRemovidosMesclados;
  final double velocidadeReproducao;
  final int velocidadeAtualizadaEmMs;
  final bool houveUpload;
  final DateTime sincronizadoEm;

  const ResultadoSync({
    required this.cursosMesclados,
    required this.progressoMesclado,
    required this.anotacoesMescladas,
    required this.timestampsAnotacoes,
    this.cursosDriveRemovidosMesclados = const {},
    required this.velocidadeReproducao,
    this.velocidadeAtualizadaEmMs = 0,
    this.houveUpload = true,
    required this.sincronizadoEm,
  });
}

/// Serviço de sincronização em nuvem usando a pasta oculta `appDataFolder` do próprio
/// Google Drive do usuário (100% gratuito, zero backend externo, invisível no Drive).
class SyncService {
  static const String _filesEndpoint = 'https://www.googleapis.com/drive/v3/files';
  static const String _uploadEndpoint = 'https://www.googleapis.com/upload/drive/v3/files';
  static const String _nomeArquivoSync = 'hub_app_sync_v2.json';
  static const Duration _timeoutHttp = Duration(seconds: 20);

  final GoogleAuthService authService;
  final http.Client _httpClient;
  final bool _httpClientProprio;

  String? _syncFileIdCache;

  SyncService({
    required this.authService,
    http.Client? httpClient,
  })  : _httpClient = httpClient ?? http.Client(),
        _httpClientProprio = httpClient == null;

  void limparCache() {
    _syncFileIdCache = null;
  }

  Future<http.Response> _enviarComAuthRetry(
    Future<http.Response> Function(String token) requisicao,
  ) async {
    String token = await authService.obterAccessTokenValido();
    var resp = await requisicao(token).timeout(_timeoutHttp);
    if (resp.statusCode == 401) {
      token = await authService.forcarRefreshToken();
      resp = await requisicao(token).timeout(_timeoutHttp);
    }
    return resp;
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
    int velocidadeLocalAtualizadaEmMs = 0,
    Map<String, int> cursosDriveRemovidos = const {},
    Set<String> pastasDriveVinculadasLocalmente = const {},
  }) async {
    // 1) Localiza arquivo(s) remoto(s) em appDataFolder (tratando split-brain / duplicatas)
    final encontrados = await _encontrarArquivosSync();
    String? fileId = encontrados.principalId;
    Map<String, dynamic>? remoto;
    bool houveConsolidacaoDuplicatas = false;

    if (fileId != null) {
      remoto = await _baixarJsonSync(fileId);
      if (remoto == null && _syncFileIdCache == null) {
        // Arquivo retornou 404: força criação de novo arquivo
        fileId = null;
      }
    }

    if (encontrados.duplicadosIds.isNotEmpty) {
      houveConsolidacaoDuplicatas = true;
      for (final dupId in encontrados.duplicadosIds) {
        try {
          final dupJson = await _baixarJsonSync(dupId);
          if (dupJson != null) {
            remoto = _mesclarRemotosBrutos(remoto, dupJson);
          }
          await _deletarArquivoDuplicado(dupId);
        } catch (e) {
          debugPrint('Aviso ao consolidar sync duplicado ($dupId): $e');
        }
      }
    }

    // 2) Mescla tombstones de cursos do Drive removidos
    final tombstonesMesclados = Map<String, int>.from(cursosDriveRemovidos);
    final tombstonesRemotosRaw = remoto?['cursosDriveRemovidos'];
    if (tombstonesRemotosRaw is Map) {
      tombstonesRemotosRaw.forEach((k, v) {
        if (k is String && ePastaDrive(k) && v is num && v.isFinite && v >= 0) {
          final tsRem = v.toInt();
          final tsLoc = tombstonesMesclados[k] ?? 0;
          if (tsRem > tsLoc) {
            tombstonesMesclados[k] = tsRem;
          }
        }
      });
    }
    // Se o usuário readicionou manualmente o curso do Drive localmente, limpa o tombstone
    for (final k in cursosLocais.keys) {
      if (ePastaDrive(k) && !cursosDriveRemovidos.containsKey(k)) {
        tombstonesMesclados.remove(k);
      }
    }

    // 3) Mescla cursos do Drive:
    // - Não duplica no PC atual cursos do Drive que já estão vinculados a uma pasta local aqui
    // - Respeita tombstones de remoção persistidos
    // - Preserva cursos vinculados no payload da nuvem para outros dispositivos
    final cursosMesclados = Map<String, String>.from(cursosLocais);
    for (final chaveDriveVinculada in pastasDriveVinculadasLocalmente) {
      cursosMesclados.remove(chaveDriveVinculada);
    }
    for (final chaveRemovida in tombstonesMesclados.keys) {
      if (!pastasDriveVinculadasLocalmente.contains(chaveRemovida)) {
        cursosMesclados.remove(chaveRemovida);
      }
    }
    final cursosDriveParaPreservarNaNuvem = <String, String>{};
    final cursosRemotosRaw = remoto?['cursosDrive'];
    if (cursosRemotosRaw is Map) {
      cursosRemotosRaw.forEach((k, v) {
        if (k is String && v is String && ePastaDrive(k)) {
          if (pastasDriveVinculadasLocalmente.contains(k)) {
            cursosDriveParaPreservarNaNuvem[k] = v;
          } else if (!cursosMesclados.containsKey(k) && !tombstonesMesclados.containsKey(k)) {
            cursosMesclados[k] = v;
          }
        }
      });
    }

    // 4) Mescla progresso por chave (last-write-wins via atualizadoEmMs)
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
            progressoMesclado[k] = escolherProgressoMaisRecente(loc, rem);
          }
        }
      });
    }

    // 5) Mescla anotações por chave (last-write-wins via atualizadoEmMs respeitando deleções)
    final anotacoesMescladas = Map<String, String>.from(anotacoesLocais);
    final timestampsMesclados = Map<String, int>.from(timestampsAnotacoesLocais);
    final notasRemotasRaw = remoto?['anotacoes'];
    if (notasRemotasRaw is Map) {
      notasRemotasRaw.forEach((k, v) {
        if (k is String && eChaveVirtual(k) && v is Map) {
          final textoRem = v['texto'] is String ? v['texto'] as String : '';
          final tsRem = v['atualizadoEmMs'] is num && (v['atualizadoEmMs'] as num).isFinite
              ? (v['atualizadoEmMs'] as num).toInt()
              : 0;
          final existeLocalmente =
              anotacoesMescladas.containsKey(k) || timestampsMesclados.containsKey(k);
          final tsLoc = timestampsMesclados[k] ?? 0;

          if (!existeLocalmente || tsRem > tsLoc) {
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

    // 6) Velocidade de reprodução (LWW via velocidadeAtualizadaEmMs, com fallback legado v2.1)
    double velocidadeFinal = velocidadeLocal.isFinite ? velocidadeLocal.clamp(0.5, 2.0) : 1.0;
    int velocidadeTsFinal = velocidadeLocalAtualizadaEmMs;
    final velRem = remoto?['velocidadeReproducao'];
    final velRemTsRaw = remoto?['velocidadeAtualizadaEmMs'];
    final velRemTs = (velRemTsRaw is num && velRemTsRaw.isFinite && velRemTsRaw >= 0)
        ? velRemTsRaw.toInt()
        : 0;
    if (velRem is num && velRem.isFinite) {
      final velRemVal = velRem.toDouble().clamp(0.5, 2.0);
      if (velRemTs > velocidadeTsFinal) {
        velocidadeFinal = velRemVal;
        velocidadeTsFinal = velRemTs;
      } else if (velRemTs == 0 &&
          velocidadeTsFinal == 0 &&
          (velocidadeFinal - 1.0).abs() < 0.01) {
        velocidadeFinal = velRemVal;
      }
    }

    // 7) Monta payload enxuto apenas com dados na nuvem (`gdrive://` e `sync://`)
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

    final estadoComparavelNovo = _normalizarParaComparacao({
      'cursosDrive': cursosDriveParaEnviar,
      'cursosDriveRemovidos': tombstonesMesclados,
      'progresso': progressoParaEnviar,
      'anotacoes': anotacoesParaEnviar,
      'velocidadeReproducao': velocidadeFinal,
      'velocidadeAtualizadaEmMs': velocidadeTsFinal,
    });
    final estadoComparavelRemoto = remoto == null
        ? null
        : _normalizarParaComparacao({
            'cursosDrive': remoto['cursosDrive'] is Map ? remoto['cursosDrive'] : const {},
            'cursosDriveRemovidos':
                remoto['cursosDriveRemovidos'] is Map ? remoto['cursosDriveRemovidos'] : const {},
            'progresso': remoto['progresso'] is Map ? remoto['progresso'] : const {},
            'anotacoes': remoto['anotacoes'] is Map ? remoto['anotacoes'] : const {},
            'velocidadeReproducao': remoto['velocidadeReproducao'] is num
                ? (remoto['velocidadeReproducao'] as num).toDouble().clamp(0.5, 2.0)
                : 1.0,
            'velocidadeAtualizadaEmMs': remoto['velocidadeAtualizadaEmMs'] is num
                ? (remoto['velocidadeAtualizadaEmMs'] as num).toInt()
                : 0,
          });

    final agora = DateTime.now().toUtc();
    final precisaUpload = fileId == null ||
        houveConsolidacaoDuplicatas ||
        estadoComparavelRemoto == null ||
        estadoComparavelNovo != estadoComparavelRemoto;

    if (precisaUpload) {
      final payload = jsonEncode({
        'versao': 2,
        'atualizadoEmMs': agora.millisecondsSinceEpoch,
        'cursosDrive': cursosDriveParaEnviar,
        'cursosDriveRemovidos': tombstonesMesclados,
        'progresso': progressoParaEnviar,
        'anotacoes': anotacoesParaEnviar,
        'velocidadeReproducao': velocidadeFinal,
        'velocidadeAtualizadaEmMs': velocidadeTsFinal,
      });

      if (fileId == null) {
        _syncFileIdCache = await _criarArquivoSync(payload);
      } else {
        final atualizado = await _atualizarArquivoSync(fileId, payload);
        if (!atualizado) {
          _syncFileIdCache = await _criarArquivoSync(payload);
        }
      }
    }

    return ResultadoSync(
      cursosMesclados: cursosMesclados,
      progressoMesclado: progressoMesclado,
      anotacoesMescladas: anotacoesMescladas,
      timestampsAnotacoes: timestampsMesclados,
      cursosDriveRemovidosMesclados: tombstonesMesclados,
      velocidadeReproducao: velocidadeFinal,
      velocidadeAtualizadaEmMs: velocidadeTsFinal,
      houveUpload: precisaUpload,
      sincronizadoEm: agora,
    );
  }

  static String _normalizarParaComparacao(Map<String, dynamic> mapa) {
    dynamic ordenar(dynamic v) {
      if (v is Map) {
        final chaves = v.keys.map((k) => k.toString()).toList()..sort();
        return {for (final k in chaves) k: ordenar(v[k])};
      }
      if (v is List) {
        return v.map(ordenar).toList();
      }
      return v;
    }

    return jsonEncode(ordenar(mapa));
  }

  static Map<String, dynamic> _mesclarRemotosBrutos(
    Map<String, dynamic>? principal,
    Map<String, dynamic> extra,
  ) {
    if (principal == null) return Map<String, dynamic>.from(extra);
    final res = Map<String, dynamic>.from(principal);

    // Cursos Drive
    final cursos = Map<String, dynamic>.from(
      res['cursosDrive'] is Map ? res['cursosDrive'] as Map : const {},
    );
    if (extra['cursosDrive'] is Map) {
      (extra['cursosDrive'] as Map).forEach((k, v) {
        cursos.putIfAbsent(k.toString(), () => v);
      });
    }
    res['cursosDrive'] = cursos;

    // Progresso (LWW)
    final prog = Map<String, dynamic>.from(
      res['progresso'] is Map ? res['progresso'] as Map : const {},
    );
    if (extra['progresso'] is Map) {
      (extra['progresso'] as Map).forEach((k, v) {
        final key = k.toString();
        if (!prog.containsKey(key)) {
          prog[key] = v;
        } else {
          final melhor = escolherProgressoMaisRecente(
            ProgressoArquivo.fromDynamic(prog[key]),
            ProgressoArquivo.fromDynamic(v),
          );
          prog[key] = melhor.toJson();
        }
      });
    }
    res['progresso'] = prog;

    // Anotações (LWW)
    final notas = Map<String, dynamic>.from(
      res['anotacoes'] is Map ? res['anotacoes'] as Map : const {},
    );
    if (extra['anotacoes'] is Map) {
      (extra['anotacoes'] as Map).forEach((k, v) {
        final key = k.toString();
        if (!notas.containsKey(key)) {
          notas[key] = v;
        } else if (v is Map && notas[key] is Map) {
          final tsExtra = (v['atualizadoEmMs'] as num?)?.toInt() ?? 0;
          final tsAtual = ((notas[key] as Map)['atualizadoEmMs'] as num?)?.toInt() ?? 0;
          if (tsExtra > tsAtual) notas[key] = v;
        }
      });
    }
    res['anotacoes'] = notas;

    return res;
  }

  static ProgressoArquivo escolherProgressoMaisRecente(
    ProgressoArquivo local,
    ProgressoArquivo remoto,
  ) {
    if (remoto.atualizadoEmMs > local.atualizadoEmMs) return remoto;
    if (local.atualizadoEmMs > remoto.atualizadoEmMs) return local;
    if (remoto.concluido && !local.concluido) return remoto;
    if (local.concluido && !remoto.concluido) return local;
    return remoto.progresso > local.progresso ? remoto : local;
  }

  Future<({String? principalId, List<String> duplicadosIds})> _encontrarArquivosSync() async {
    if (_syncFileIdCache != null) {
      return (principalId: _syncFileIdCache, duplicadosIds: const <String>[]);
    }

    final uri = Uri.parse(_filesEndpoint).replace(
      queryParameters: {
        'spaces': 'appDataFolder',
        'q': "name = '$_nomeArquivoSync' and trashed = false",
        'fields': 'files(id,name,modifiedTime)',
        'orderBy': 'modifiedTime desc',
        'pageSize': '10',
      },
    );
    final resp = await _enviarComAuthRetry(
      (token) => _httpClient.get(uri, headers: {'Authorization': 'Bearer $token'}),
    );
    if (resp.statusCode != 200) {
      throw StateError('Falha ao consultar sync na nuvem (${resp.statusCode}).');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final files = (data['files'] as List?) ?? const [];
    if (files.isEmpty) {
      return (principalId: null, duplicadosIds: const <String>[]);
    }
    final ids = files
        .whereType<Map>()
        .map((f) => f['id'])
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toList();
    if (ids.isEmpty) {
      return (principalId: null, duplicadosIds: const <String>[]);
    }
    _syncFileIdCache = ids.first;
    return (
      principalId: ids.first,
      duplicadosIds: ids.length > 1 ? ids.sublist(1) : const <String>[],
    );
  }

  Future<Map<String, dynamic>?> _baixarJsonSync(String fileId) async {
    final uri = Uri.parse('$_filesEndpoint/${Uri.encodeComponent(fileId)}?alt=media');
    final resp = await _enviarComAuthRetry(
      (token) => _httpClient.get(uri, headers: {'Authorization': 'Bearer $token'}),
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

  Future<void> _deletarArquivoDuplicado(String fileId) async {
    final uri = Uri.parse('$_filesEndpoint/${Uri.encodeComponent(fileId)}');
    await _enviarComAuthRetry(
      (token) => _httpClient.delete(uri, headers: {'Authorization': 'Bearer $token'}),
    );
  }

  static String _gerarBoundarySeguro() {
    final rng = Random.secure();
    final hex = List<String>.generate(
      12,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return 'hub_app_sync_$hex';
  }

  Future<String> _criarArquivoSync(String jsonBody) async {
    final boundary = _gerarBoundarySeguro();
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
    final resp = await _enviarComAuthRetry(
      (token) => _httpClient.post(
        uri,
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'multipart/related; boundary=$boundary',
        },
        body: utf8.encode(multipartBody),
      ),
    );
    if (resp.statusCode != 200 && resp.statusCode != 201) {
      throw StateError('Falha ao criar arquivo de sync (${resp.statusCode}).');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return data['id'] as String;
  }

  /// Retorna `true` se atualizado com sucesso; `false` se o arquivo não existir mais (404).
  Future<bool> _atualizarArquivoSync(String fileId, String jsonBody) async {
    final uri = Uri.parse('$_uploadEndpoint/${Uri.encodeComponent(fileId)}?uploadType=media');
    final resp = await _enviarComAuthRetry(
      (token) => _httpClient.patch(
        uri,
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json; charset=UTF-8',
        },
        body: utf8.encode(jsonBody),
      ),
    );
    if (resp.statusCode == 404) {
      _syncFileIdCache = null;
      return false;
    }
    if (resp.statusCode != 200) {
      throw StateError('Falha ao atualizar sync na nuvem (${resp.statusCode}).');
    }
    return true;
  }

  void dispose() {
    if (_httpClientProprio) {
      _httpClient.close();
    }
  }
}
