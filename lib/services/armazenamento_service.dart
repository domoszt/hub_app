import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/item_explorador.dart';
import '../models/progresso_arquivo.dart';
import 'explorador_service.dart';

/// Serviço de persistência interna do HUB App (`hub_cursos.json`,
/// `hub_anotacoes.json`, `hub_progresso.json`, `hub_estado.json`,
/// `hub_vinculos.json`, `hub_anotacoes_meta.json`, `hub_cursos_removidos.json`).
///
/// Usa fila por arquivo + escrita atômica (`.tmp` → `flush` → `.bak` → `rename`)
/// e cria o diretório base automaticamente se ainda não existir.
class ArmazenamentoService {
  final Future<Directory> Function() _obterDiretorioBase;
  final Map<String, Future<void>> _filasEscrita = {};

  ArmazenamentoService({Future<Directory> Function()? obterDiretorioBase})
      : _obterDiretorioBase = obterDiretorioBase ?? getApplicationDocumentsDirectory;

  Future<File> _arquivo(String nome) async {
    final dir = await _obterDiretorioBase();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, nome));
  }

  /// Gravação atômica e serializada por arquivo com backup `.bak`.
  Future<bool> _gravarJsonAtomico(String nome, Object dados) async {
    final anterior = _filasEscrita[nome];
    final completer = Completer<void>();
    _filasEscrita[nome] = completer.future;

    if (anterior != null) {
      await anterior.catchError((_) {});
    }
    try {
      final destino = await _arquivo(nome);
      final tmp = File('${destino.path}.tmp');
      final bak = File('${destino.path}.bak');
      final conteudo = jsonEncode(dados);

      tmp.writeAsStringSync(conteudo, flush: true);
      if (destino.existsSync()) {
        try {
          destino.copySync(bak.path);
        } catch (_) {}
      }
      try {
        tmp.renameSync(destino.path);
      } on FileSystemException {
        destino.writeAsStringSync(conteudo, flush: true);
        if (tmp.existsSync()) {
          try {
            tmp.deleteSync();
          } catch (_) {}
        }
      }
      return true;
    } catch (e) {
      debugPrint('Erro ao salvar $nome: $e');
      return false;
    } finally {
      completer.complete();
    }
  }

  /// Leitura segura de JSON com fallback automático para `.bak` em caso de corrupção.
  Future<dynamic> _lerJsonSeguro(String nome) async {
    final file = await _arquivo(nome);
    if (await file.exists()) {
      try {
        final contents = await file.readAsString();
        if (contents.trim().isNotEmpty) {
          return jsonDecode(contents);
        }
      } catch (e) {
        debugPrint('Erro ao carregar $nome (tentando backup .bak): $e');
      }
    }
    final bak = File('${file.path}.bak');
    if (await bak.exists()) {
      try {
        final contents = await bak.readAsString();
        if (contents.trim().isNotEmpty) {
          return jsonDecode(contents);
        }
      } catch (e) {
        debugPrint('Erro ao carregar backup $nome.bak: $e');
      }
    }
    return null;
  }

  Future<Map<String, String>> carregarCursos() async {
    try {
      final decoded = await _lerJsonSeguro('hub_cursos.json');
      if (decoded is! Map) return {};
      final cursos = <String, String>{};
      decoded.forEach((k, v) {
        if (k is String && v is String && k.trim().isNotEmpty) {
          cursos[ExploradorService.normalizarCaminho(k)] = v;
        }
      });
      return cursos;
    } catch (e) {
      debugPrint('Erro ao carregar cursos: $e');
      return {};
    }
  }

  Future<bool> salvarCursos(Map<String, String> cursos) =>
      _gravarJsonAtomico('hub_cursos.json', cursos);

  Future<Map<String, String>> carregarAnotacoes() async {
    try {
      final decoded = await _lerJsonSeguro('hub_anotacoes.json');
      if (decoded is! Map) return {};
      final anotacoes = <String, String>{};
      decoded.forEach((k, v) {
        if (k is String && v is String && k.trim().isNotEmpty) {
          anotacoes[ExploradorService.normalizarCaminho(k)] = v;
        }
      });
      return anotacoes;
    } catch (e) {
      debugPrint('Erro ao carregar anotações: $e');
      return {};
    }
  }

  Future<bool> salvarAnotacoes(Map<String, String> anotacoes) =>
      _gravarJsonAtomico('hub_anotacoes.json', anotacoes);

  Future<Map<String, ProgressoArquivo>> carregarProgresso() async {
    try {
      final decoded = await _lerJsonSeguro('hub_progresso.json');
      if (decoded is! Map) return {};
      final mapa = <String, ProgressoArquivo>{};
      decoded.forEach((chave, valor) {
        if (chave is String && chave.trim().isNotEmpty) {
          mapa[ExploradorService.normalizarCaminho(chave)] =
              ProgressoArquivo.fromDynamic(valor);
        }
      });
      return mapa;
    } catch (e) {
      debugPrint('Erro ao carregar progresso interno: $e');
      return {};
    }
  }

  Future<bool> salvarProgresso(Map<String, ProgressoArquivo> progresso) {
    final serializavel = progresso.map(
      (chave, valor) => MapEntry(chave, valor.toJson()),
    );
    return _gravarJsonAtomico('hub_progresso.json', serializavel);
  }

  Future<EstadoApp> carregarEstado() async {
    try {
      final decoded = await _lerJsonSeguro('hub_estado.json');
      if (decoded == null) return EstadoApp.vazio;
      final estado = EstadoApp.fromDynamic(decoded);
      return EstadoApp(
        ultimaPastaAberta: estado.ultimaPastaAberta != null
            ? ExploradorService.normalizarCaminho(estado.ultimaPastaAberta!)
            : null,
        ultimoCursoRaiz: estado.ultimoCursoRaiz != null
            ? ExploradorService.normalizarCaminho(estado.ultimoCursoRaiz!)
            : null,
        ultimaAulaAberta: estado.ultimaAulaAberta != null
            ? ExploradorService.normalizarCaminho(estado.ultimaAulaAberta!)
            : null,
        velocidadeReproducao: estado.velocidadeReproducao,
        velocidadeAtualizadaEmMs: estado.velocidadeAtualizadaEmMs,
      );
    } catch (e) {
      debugPrint('Erro ao carregar estado do app: $e');
      return EstadoApp.vazio;
    }
  }

  Future<bool> salvarEstado(EstadoApp estado) =>
      _gravarJsonAtomico('hub_estado.json', estado.toJson());

  /// Vínculos entre cursos locais e pastas equivalentes no Google Drive
  /// (`{ "<caminhoLocal>": "gdrive://folder/<id>" }`).
  Future<Map<String, String>> carregarVinculos() async {
    try {
      final decoded = await _lerJsonSeguro('hub_vinculos.json');
      if (decoded is! Map) return {};
      final mapa = <String, String>{};
      decoded.forEach((k, v) {
        if (k is String && v is String) {
          final vLimpo = v.trim();
          if (ePastaDrive(vLimpo) && extrairIdDrive(vLimpo) != null) {
            mapa[ExploradorService.normalizarCaminho(k)] = vLimpo;
          }
        }
      });
      return mapa;
    } catch (e) {
      debugPrint('Erro ao carregar vínculos Drive: $e');
      return {};
    }
  }

  Future<bool> salvarVinculos(Map<String, String> vinculos) =>
      _gravarJsonAtomico('hub_vinculos.json', vinculos);

  /// Timestamps (`atualizadoEmMs`) das anotações para resolução de conflitos no sync em nuvem.
  Future<Map<String, int>> carregarTimestampsAnotacoes() async {
    try {
      final decoded = await _lerJsonSeguro('hub_anotacoes_meta.json');
      if (decoded is! Map) return {};
      final mapa = <String, int>{};
      decoded.forEach((k, v) {
        if (k is String && v is num && v.isFinite && v >= 0) {
          mapa[ExploradorService.normalizarCaminho(k)] = v.toInt();
        }
      });
      return mapa;
    } catch (e) {
      debugPrint('Erro ao carregar metadados de anotações: $e');
      return {};
    }
  }

  Future<bool> salvarTimestampsAnotacoes(Map<String, int> timestamps) =>
      _gravarJsonAtomico('hub_anotacoes_meta.json', timestamps);

  /// Tombstones persistidos de cursos do Drive removidos (`{ "gdrive://folder/<id>": removidoEmMs }`).
  Future<Map<String, int>> carregarCursosDriveRemovidos() async {
    try {
      final decoded = await _lerJsonSeguro('hub_cursos_removidos.json');
      if (decoded is! Map) return {};
      final mapa = <String, int>{};
      decoded.forEach((k, v) {
        if (k is String && ePastaDrive(k) && v is num && v.isFinite && v >= 0) {
          mapa[k] = v.toInt();
        }
      });
      return mapa;
    } catch (e) {
      debugPrint('Erro ao carregar tombstones de cursos: $e');
      return {};
    }
  }

  Future<bool> salvarCursosDriveRemovidos(Map<String, int> tombstones) =>
      _gravarJsonAtomico('hub_cursos_removidos.json', tombstones);
}
