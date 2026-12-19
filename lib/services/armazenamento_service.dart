import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/progresso_arquivo.dart';
import 'explorador_service.dart';

/// Serviço de persistência interna do HUB App (`hub_cursos.json`,
/// `hub_anotacoes.json` e `hub_progresso.json`). Nunca grava arquivos
/// dentro das pastas de cursos do usuário.
class ArmazenamentoService {
  final Future<Directory> Function() _obterDiretorioBase;

  ArmazenamentoService({Future<Directory> Function()? obterDiretorioBase})
      : _obterDiretorioBase = obterDiretorioBase ?? getApplicationDocumentsDirectory;

  Future<File> _arquivo(String nome) async {
    final dir = await _obterDiretorioBase();
    return File(p.join(dir.path, nome));
  }

  Future<Map<String, String>> carregarCursos() async {
    try {
      final file = await _arquivo('hub_cursos.json');
      if (!await file.exists()) return {};
      final contents = await file.readAsString();
      if (contents.isEmpty) return {};
      final decoded = jsonDecode(contents);
      if (decoded is! Map) return {};
      final cursos = <String, String>{};
      decoded.forEach((k, v) {
        if (k is String && v is String) {
          cursos[ExploradorService.normalizarCaminho(k)] = v;
        }
      });
      return cursos;
    } catch (e) {
      debugPrint('Erro ao carregar cursos: $e');
      return {};
    }
  }

  Future<bool> salvarCursos(Map<String, String> cursos) async {
    try {
      final file = await _arquivo('hub_cursos.json');
      await file.writeAsString(jsonEncode(cursos));
      return true;
    } catch (e) {
      debugPrint('Erro ao salvar cursos: $e');
      return false;
    }
  }

  Future<Map<String, String>> carregarAnotacoes() async {
    try {
      final file = await _arquivo('hub_anotacoes.json');
      if (!await file.exists()) return {};
      final contents = await file.readAsString();
      if (contents.isEmpty) return {};
      final decoded = jsonDecode(contents);
      if (decoded is! Map) return {};
      final anotacoes = <String, String>{};
      decoded.forEach((k, v) {
        if (k is String && v is String) {
          anotacoes[ExploradorService.normalizarCaminho(k)] = v;
        }
      });
      return anotacoes;
    } catch (e) {
      debugPrint('Erro ao carregar anotações: $e');
      return {};
    }
  }

  Future<bool> salvarAnotacoes(Map<String, String> anotacoes) async {
    try {
      final file = await _arquivo('hub_anotacoes.json');
      await file.writeAsString(jsonEncode(anotacoes));
      return true;
    } catch (e) {
      debugPrint('Erro ao salvar anotações: $e');
      return false;
    }
  }

  Future<Map<String, ProgressoArquivo>> carregarProgresso() async {
    try {
      final file = await _arquivo('hub_progresso.json');
      if (!await file.exists()) return {};
      final contents = await file.readAsString();
      if (contents.isEmpty) return {};
      final decoded = jsonDecode(contents);
      if (decoded is! Map) return {};
      final mapa = <String, ProgressoArquivo>{};
      decoded.forEach((chave, valor) {
        if (chave is String) {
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

  Future<bool> salvarProgresso(Map<String, ProgressoArquivo> progresso) async {
    try {
      final file = await _arquivo('hub_progresso.json');
      final serializavel = progresso.map(
        (chave, valor) => MapEntry(chave, valor.toJson()),
      );
      await file.writeAsString(jsonEncode(serializavel));
      return true;
    } catch (e) {
      debugPrint('Erro ao salvar progresso interno: $e');
      return false;
    }
  }

  Future<EstadoApp> carregarEstado() async {
    try {
      final file = await _arquivo('hub_estado.json');
      if (!await file.exists()) return EstadoApp.vazio;
      final contents = await file.readAsString();
      if (contents.isEmpty) return EstadoApp.vazio;
      final estado = EstadoApp.fromDynamic(jsonDecode(contents));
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
      );
    } catch (e) {
      debugPrint('Erro ao carregar estado do app: $e');
      return EstadoApp.vazio;
    }
  }

  Future<bool> salvarEstado(EstadoApp estado) async {
    try {
      final file = await _arquivo('hub_estado.json');
      await file.writeAsString(jsonEncode(estado.toJson()));
      return true;
    } catch (e) {
      debugPrint('Erro ao salvar estado do app: $e');
      return false;
    }
  }

  /// Vínculos entre cursos locais e pastas equivalentes no Google Drive
  /// (`{ "<caminhoLocal>": "gdrive://folder/<id>" }`).
  Future<Map<String, String>> carregarVinculos() async {
    try {
      final file = await _arquivo('hub_vinculos.json');
      if (!await file.exists()) return {};
      final contents = await file.readAsString();
      if (contents.isEmpty) return {};
      final decoded = jsonDecode(contents);
      if (decoded is! Map) return {};
      final mapa = <String, String>{};
      decoded.forEach((k, v) {
        if (k is String && v is String) {
          mapa[ExploradorService.normalizarCaminho(k)] = v.trim();
        }
      });
      return mapa;
    } catch (e) {
      debugPrint('Erro ao carregar vínculos Drive: $e');
      return {};
    }
  }

  Future<bool> salvarVinculos(Map<String, String> vinculos) async {
    try {
      final file = await _arquivo('hub_vinculos.json');
      await file.writeAsString(jsonEncode(vinculos));
      return true;
    } catch (e) {
      debugPrint('Erro ao salvar vínculos Drive: $e');
      return false;
    }
  }

  /// Timestamps (`atualizadoEmMs`) das anotações para resolução de conflitos no sync em nuvem.
  Future<Map<String, int>> carregarTimestampsAnotacoes() async {
    try {
      final file = await _arquivo('hub_anotacoes_meta.json');
      if (!await file.exists()) return {};
      final contents = await file.readAsString();
      if (contents.isEmpty) return {};
      final decoded = jsonDecode(contents);
      if (decoded is! Map) return {};
      final mapa = <String, int>{};
      decoded.forEach((k, v) {
        if (k is String && v is num) {
          mapa[ExploradorService.normalizarCaminho(k)] = v.toInt();
        }
      });
      return mapa;
    } catch (e) {
      debugPrint('Erro ao carregar metadados de anotações: $e');
      return {};
    }
  }

  Future<bool> salvarTimestampsAnotacoes(Map<String, int> timestamps) async {
    try {
      final file = await _arquivo('hub_anotacoes_meta.json');
      await file.writeAsString(jsonEncode(timestamps));
      return true;
    } catch (e) {
      debugPrint('Erro ao salvar metadados de anotações: $e');
      return false;
    }
  }
}
