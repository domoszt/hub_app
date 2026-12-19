import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/item_explorador.dart';
import '../models/preferencias_listagem.dart';
import '../models/progresso_arquivo.dart';
import 'plataforma_service.dart';

/// Resultado do carregamento assíncrono de uma pasta.
class ConteudoPastaCarregado {
  final String caminhoNormalizado;
  final String nomePasta;
  final List<FileSystemEntity> entidades;
  final Map<String, DateTime> datasModificacao;

  const ConteudoPastaCarregado({
    required this.caminhoNormalizado,
    required this.nomePasta,
    required this.entidades,
    required this.datasModificacao,
  });
}

/// Serviço responsável por manipulação de caminhos, listagem assíncrona,
/// ordenação natural e cálculo recursivo assíncrono de progresso com cache.
class ExploradorService {
  static final RegExp _regexComparacaoNatural = RegExp(r'(\d+)|([^\d]+)');
  static final RegExp _regexExtensaoValida = RegExp(r'^[a-zA-Z0-9]{1,6}$');

  final Map<String, EstatisticasProgresso> _cacheEstatisticas = {};

  /// Normaliza caminho usando `package:path`, preservando raízes como `D:\`,
  /// chaves virtuais (`gdrive://...` e `sync://...`) e espaços finais legítimos no Linux.
  /// No Windows, padroniza a letra do drive para maiúscula (`d:\` → `D:\`).
  static String normalizarCaminho(String caminho) {
    if (caminho.isEmpty) return caminho;
    final trimmed = caminho.trim();
    if (trimmed.isEmpty) return '';
    if (eChaveVirtual(trimmed)) return trimmed;
    var norm = p.normalize(Platform.isWindows ? trimmed : caminho);
    if (Platform.isWindows && norm.length >= 2 && norm[1] == ':') {
      norm = '${norm[0].toUpperCase()}${norm.substring(1)}';
    }
    return norm;
  }

  /// Se [caminhoLocal] pertencer a algum curso local vinculado a uma pasta do Google Drive,
  /// retorna a chave canônica `sync://<driveFolderId>/<caminhoRelativo>` escolhendo
  /// o vínculo de prefixo mais específico. Caso contrário, retorna `null`.
  static String? resolverChaveSyncLocal(
    String caminhoLocal,
    Map<String, String> vinculosDrive,
  ) {
    if (vinculosDrive.isEmpty || eChaveVirtual(caminhoLocal)) return null;
    final norm = normalizarCaminho(caminhoLocal);
    String? melhorRaiz;
    String? melhorDrive;
    for (final entry in vinculosDrive.entries) {
      final raizLocal = normalizarCaminho(entry.key);
      if (estaDentroDaRaiz(norm, raizLocal) && !p.equals(norm, raizLocal)) {
        if (melhorRaiz == null || raizLocal.length > melhorRaiz.length) {
          melhorRaiz = raizLocal;
          melhorDrive = entry.value;
        }
      }
    }
    if (melhorRaiz == null || melhorDrive == null) return null;
    final relativo = p.relative(norm, from: melhorRaiz);
    final partes = p.split(relativo);
    return criarChaveSyncRelativa(melhorDrive, partes.join('/'));
  }

  /// Retorna o nome exibível do diretório/arquivo, preservando raízes como `D:\`.
  static String nomeDoCaminho(String caminho) {
    final norm = normalizarCaminho(caminho);
    if (norm.isEmpty) return '';
    final base = p.basename(norm);
    return base.isEmpty ? norm : base;
  }

  /// Verifica se [caminho] é igual ou descendente real de [raiz]
  /// (evita falso positivo entre prefixos como `D:\Cursos\TJ` e `D:\Cursos\TJCE`).
  static bool estaDentroDaRaiz(String caminho, String raiz) {
    final c = normalizarCaminho(caminho);
    final r = normalizarCaminho(raiz);
    if (c.isEmpty || r.isEmpty) return false;
    return p.equals(c, r) || p.isWithin(r, c);
  }

  /// Se [caminho] estiver dentro de [raizAntiga] (ou for igual), substitui o prefixo
  /// por [raizNova] preservando a estrutura relativa. Caso contrário, retorna `null`.
  static String? remapearCaminho(
    String caminho, {
    required String raizAntiga,
    required String raizNova,
  }) {
    final c = normalizarCaminho(caminho);
    final antiga = normalizarCaminho(raizAntiga);
    final nova = normalizarCaminho(raizNova);
    if (!estaDentroDaRaiz(c, antiga)) return null;
    if (p.equals(c, antiga)) return nova;
    final relativo = p.relative(c, from: antiga);
    return normalizarCaminho(p.join(nova, relativo));
  }

  /// Remove extensão real de arquivo sem truncar pontos internos (ex.: `Aula 01 - Art. 5`)
  /// e **nunca** oculta extensões executáveis/perigosas (ex.: `Aula 01.pdf.exe`).
  static String limparExtensao(String nome) {
    if (PlataformaService.eExtensaoPerigosa(nome)) return nome;
    final ultimoPonto = nome.lastIndexOf('.');
    if (ultimoPonto <= 0 || ultimoPonto == nome.length - 1) {
      return nome;
    }
    final extensao = nome.substring(ultimoPonto + 1);
    if (_regexExtensaoValida.hasMatch(extensao)) {
      return nome.substring(0, ultimoPonto);
    }
    return nome;
  }

  /// Comparação natural de strings (`Aula 2` antes de `Aula 10`).
  static int comparacaoNatural(String a, String b) {
    final matchesA = _regexComparacaoNatural.allMatches(a).map((m) => m.group(0)!).toList();
    final matchesB = _regexComparacaoNatural.allMatches(b).map((m) => m.group(0)!).toList();

    for (var i = 0; i < matchesA.length && i < matchesB.length; i++) {
      final partA = matchesA[i];
      final partB = matchesB[i];

      final numA = int.tryParse(partA);
      final numB = int.tryParse(partB);

      if (numA != null && numB != null) {
        final cmp = numA.compareTo(numB);
        if (cmp != 0) return cmp;
      } else {
        final cmp = partA.compareTo(partB);
        if (cmp != 0) return cmp;
      }
    }
    return matchesA.length.compareTo(matchesB.length);
  }

  static bool eVideo(String nome) {
    final ext = p.extension(nome).toLowerCase();
    return ext == '.mp4' || ext == '.mkv' || ext == '.avi' || ext == '.mov';
  }

  static bool eTexto(String nome) {
    final ext = p.extension(nome).toLowerCase();
    return ext == '.pdf' || ext == '.txt' || ext == '.epub';
  }

  /// Indica se o arquivo é material de estudo (vídeo ou texto) contabilizado no progresso.
  static bool eArquivoDeEstudo(String nome) => eVideo(nome) || eTexto(nome);

  /// Constrói a trilha de nós entre [caminhoRaiz] e [caminhoPastaAtual].
  static List<NoArvore> construirArvore(String? caminhoRaiz, String? caminhoPastaAtual) {
    if (caminhoRaiz == null || caminhoPastaAtual == null) return const [];

    final raizNorm = normalizarCaminho(caminhoRaiz);
    final atualNorm = normalizarCaminho(caminhoPastaAtual);

    final arvore = <NoArvore>[
      NoArvore(nome: nomeDoCaminho(raizNorm), caminho: raizNorm, nivel: 0),
    ];

    if (p.isWithin(raizNorm, atualNorm)) {
      final relative = p.relative(atualNorm, from: raizNorm);
      final parts = p.split(relative).where((part) => part.isNotEmpty && part != '.').toList();
      var currentPath = raizNorm;
      for (var i = 0; i < parts.length; i++) {
        currentPath = p.join(currentPath, parts[i]);
        arvore.add(NoArvore(nome: parts[i], caminho: currentPath, nivel: i + 1));
      }
    }

    return arvore;
  }

  /// Resolve `Link` para `Directory` ou `File` quando o alvo existir; ignora links quebrados.
  Future<FileSystemEntity?> _resolverEntidade(FileSystemEntity entidade) async {
    if (entidade is! Link) return entidade;
    try {
      final tipo = await FileSystemEntity.type(entidade.path, followLinks: true);
      if (tipo == FileSystemEntityType.directory) return Directory(entidade.path);
      if (tipo == FileSystemEntityType.file) return File(entidade.path);
    } catch (_) {}
    return null;
  }

  /// Caminho canônico do diretório (resolvendo symlinks) para detecção de ciclos.
  String _caminhoCanonicoDir(String caminho) {
    try {
      return normalizarCaminho(Directory(caminho).resolveSymbolicLinksSync());
    } catch (_) {
      return normalizarCaminho(caminho);
    }
  }

  /// Carrega conteúdo e datas de modificação de uma pasta de forma 100% assíncrona.
  Future<ConteudoPastaCarregado> carregarPasta(String caminho) async {
    final caminhoNorm = normalizarCaminho(caminho);
    final diretorio = Directory(caminhoNorm);

    if (!await diretorio.exists()) {
      throw PathNotFoundException(caminhoNorm, const OSError('Pasta não encontrada'));
    }

    final entidades = <FileSystemEntity>[];
    final datas = <String, DateTime>{};

    await for (final bruta in diretorio.list(followLinks: false)) {
      final nome = nomeDoCaminho(bruta.path);
      if (nome.startsWith('.')) continue;

      final entidade = await _resolverEntidade(bruta);
      if (entidade == null) continue;

      entidades.add(entidade);
      try {
        final stat = await entidade.stat();
        datas[normalizarCaminho(entidade.path)] = stat.modified;
      } catch (_) {
        datas[normalizarCaminho(entidade.path)] = DateTime.fromMillisecondsSinceEpoch(0);
      }
    }

    return ConteudoPastaCarregado(
      caminhoNormalizado: caminhoNorm,
      nomePasta: nomeDoCaminho(caminhoNorm),
      entidades: entidades,
      datasModificacao: datas,
    );
  }

  /// Ordena entidades em memória sem executar I/O dentro do comparador.
  List<FileSystemEntity> ordenarEntidades(
    List<FileSystemEntity> entidades, {
    required CriterioOrdenacao criterio,
    required bool crescente,
    required Map<String, DateTime> datasModificacao,
  }) {
    final copia = List<FileSystemEntity>.from(entidades);
    copia.sort((a, b) {
      if (a is Directory && b is File) return -1;
      if (a is File && b is Directory) return 1;

      int comparacao = 0;
      if (criterio == CriterioOrdenacao.nome) {
        final nomeA = nomeDoCaminho(a.path).toLowerCase();
        final nomeB = nomeDoCaminho(b.path).toLowerCase();
        comparacao = comparacaoNatural(nomeA, nomeB);
      } else {
        final dataA = datasModificacao[normalizarCaminho(a.path)] ?? DateTime.fromMillisecondsSinceEpoch(0);
        final dataB = datasModificacao[normalizarCaminho(b.path)] ?? DateTime.fromMillisecondsSinceEpoch(0);
        comparacao = dataA.compareTo(dataB);
      }
      return crescente ? comparacao : -comparacao;
    });
    return copia;
  }

  /// Filtra entidades por tipo, status de estudo e termo de busca.
  List<FileSystemEntity> filtrarEntidades(
    List<FileSystemEntity> entidades,
    FiltroTipo filtroTipo, {
    FiltroStatus filtroStatus = FiltroStatus.todos,
    String termoBusca = '',
    Map<String, ProgressoArquivo> progressoGlobal = const {},
  }) {
    final termo = termoBusca.trim().toLowerCase();

    return entidades.where((entidade) {
      final caminhoNorm = normalizarCaminho(entidade.path);
      final nome = nomeDoCaminho(caminhoNorm);
      final isPasta = entidade is Directory;

      // 1) Busca por nome
      if (termo.isNotEmpty) {
        final nomeComparavel = (isPasta ? nome : limparExtensao(nome)).toLowerCase();
        if (!nomeComparavel.contains(termo)) return false;
      }

      // 2) Filtro por tipo (pastas permanecem visíveis para navegação)
      if (!isPasta && filtroTipo != FiltroTipo.todos) {
        if (filtroTipo == FiltroTipo.videos && !eVideo(nome)) return false;
        if (filtroTipo == FiltroTipo.textos && !eTexto(nome)) return false;
      }

      // 3) Filtro por status de estudo
      if (filtroStatus != FiltroStatus.todos) {
        if (isPasta) {
          final stats = obterEstatisticaEmCache(caminhoNorm);
          if (stats != null && stats.temArquivos) {
            switch (filtroStatus) {
              case FiltroStatus.naoAssistidas:
                if (stats.concluido) return false;
                break;
              case FiltroStatus.emAndamento:
                if (stats.progressoMedio <= 0.0 || stats.concluido) return false;
                break;
              case FiltroStatus.concluidas:
                if (!stats.concluido) return false;
                break;
              case FiltroStatus.todos:
                break;
            }
          }
        } else {
          final reg = progressoGlobal[caminhoNorm] ?? ProgressoArquivo.zerado;
          switch (filtroStatus) {
            case FiltroStatus.naoAssistidas:
              if (reg.concluido) return false;
              break;
            case FiltroStatus.emAndamento:
              if (reg.progresso <= 0.0 || reg.concluido) return false;
              break;
            case FiltroStatus.concluidas:
              if (!reg.concluido) return false;
              break;
            case FiltroStatus.todos:
              break;
          }
        }
      }

      return true;
    }).toList();
  }

  /// Ordena itens unificados (locais ou do Google Drive) em memória.
  List<ItemExplorador> ordenarItens(
    List<ItemExplorador> itens, {
    required CriterioOrdenacao criterio,
    required bool crescente,
  }) {
    final copia = List<ItemExplorador>.from(itens);
    copia.sort((a, b) {
      if (a.isPasta && !b.isPasta) return -1;
      if (!a.isPasta && b.isPasta) return 1;

      int comparacao = 0;
      if (criterio == CriterioOrdenacao.nome) {
        comparacao = comparacaoNatural(a.nome.toLowerCase(), b.nome.toLowerCase());
        if (comparacao == 0) comparacao = a.nome.compareTo(b.nome);
      } else {
        comparacao = a.dataModificacao.compareTo(b.dataModificacao);
      }
      return crescente ? comparacao : -comparacao;
    });
    return copia;
  }

  /// Filtra itens unificados (locais ou do Google Drive) por tipo, status e termo de busca.
  List<ItemExplorador> filtrarItens(
    List<ItemExplorador> itens,
    FiltroTipo filtroTipo, {
    FiltroStatus filtroStatus = FiltroStatus.todos,
    String termoBusca = '',
    Map<String, ProgressoArquivo> progressoGlobal = const {},
    EstatisticasProgresso? Function(String chavePasta)? obterEstatisticaPasta,
  }) {
    final termo = termoBusca.trim().toLowerCase();

    return itens.where((item) {
      if (termo.isNotEmpty) {
        final nomeComparavel =
            (item.isPasta ? item.nome : limparExtensao(item.nome)).toLowerCase();
        if (!nomeComparavel.contains(termo)) return false;
      }

      if (!item.isPasta && filtroTipo != FiltroTipo.todos) {
        if (filtroTipo == FiltroTipo.videos && !eVideo(item.nome)) return false;
        if (filtroTipo == FiltroTipo.textos && !eTexto(item.nome)) return false;
      }

      if (filtroStatus != FiltroStatus.todos) {
        if (item.isPasta) {
          final stats = obterEstatisticaPasta?.call(item.chave) ??
              obterEstatisticaEmCache(item.chave);
          if (stats != null && stats.temArquivos) {
            switch (filtroStatus) {
              case FiltroStatus.naoAssistidas:
                if (stats.concluido) return false;
                break;
              case FiltroStatus.emAndamento:
                if (stats.progressoMedio <= 0.0 || stats.concluido) return false;
                break;
              case FiltroStatus.concluidas:
                if (!stats.concluido) return false;
                break;
              case FiltroStatus.todos:
                break;
            }
          }
        } else {
          final reg = progressoGlobal[item.chaveProgresso] ??
              progressoGlobal[item.chave] ??
              ProgressoArquivo.zerado;
          switch (filtroStatus) {
            case FiltroStatus.naoAssistidas:
              if (reg.concluido) return false;
              break;
            case FiltroStatus.emAndamento:
              if (reg.progresso <= 0.0 || reg.concluido) return false;
              break;
            case FiltroStatus.concluidas:
              if (!reg.concluido) return false;
              break;
            case FiltroStatus.todos:
              break;
          }
        }
      }

      return true;
    }).toList();
  }

  /// Lista recursivamente todos os caminhos normalizados de arquivos de estudo dentro de uma pasta,
  /// resolvendo symlinks válidos com proteção contra ciclos.
  Future<List<String>> listarArquivosDeEstudoRecursivo(
    String caminhoPasta, {
    Set<String>? visitados,
  }) async {
    final norm = normalizarCaminho(caminhoPasta);
    final resultado = <String>[];
    final vistos = visitados ?? <String>{};
    final canonico = _caminhoCanonicoDir(norm);
    if (!vistos.add(canonico)) return resultado;

    try {
      final diretorio = Directory(norm);
      if (!await diretorio.exists()) return resultado;

      await for (final bruta in diretorio.list(followLinks: false)) {
        final nome = nomeDoCaminho(bruta.path);
        if (nome.startsWith('.')) continue;

        final entidade = await _resolverEntidade(bruta);
        if (entidade == null) continue;

        if (entidade is File) {
          if (eArquivoDeEstudo(nome)) {
            resultado.add(normalizarCaminho(entidade.path));
          }
        } else if (entidade is Directory) {
          resultado.addAll(
            await listarArquivosDeEstudoRecursivo(entidade.path, visitados: vistos),
          );
        }
      }
    } catch (_) {
      // Ignora pastas inacessíveis
    }

    return resultado;
  }

  /// Limpa o cache de estatísticas recursivas (ex.: após salvar progresso).
  void invalidarCacheEstatisticas() {
    _cacheEstatisticas.clear();
  }

  /// Retorna estatística em cache (se já calculada) sem tocar no disco.
  EstatisticasProgresso? obterEstatisticaEmCache(String caminhoPasta) {
    return _cacheEstatisticas[normalizarCaminho(caminhoPasta)];
  }

  /// Calcula recursivamente estatísticas de uma pasta e de suas subpastas
  /// considerando apenas arquivos de estudo (vídeos e textos), com cache e
  /// proteção contra ciclos em symlinks.
  Future<EstatisticasProgresso> calcularEstatisticasRecursivas(
    String caminhoPasta,
    Map<String, ProgressoArquivo> progressoGlobal, {
    Map<String, String> vinculosDrive = const {},
    Set<String>? visitados,
  }) async {
    final norm = normalizarCaminho(caminhoPasta);
    final cached = _cacheEstatisticas[norm];
    if (cached != null) return cached;

    final vistos = visitados ?? <String>{};
    final canonico = _caminhoCanonicoDir(norm);
    if (!vistos.add(canonico)) return EstatisticasProgresso.vazia;

    int totalArquivos = 0;
    int arquivosConcluidos = 0;
    double somaProgresso = 0.0;

    try {
      final diretorio = Directory(norm);
      if (await diretorio.exists()) {
        await for (final bruta in diretorio.list(followLinks: false)) {
          final nome = nomeDoCaminho(bruta.path);
          if (nome.startsWith('.')) continue;

          final entidade = await _resolverEntidade(bruta);
          if (entidade == null) continue;

          if (entidade is File) {
            if (!eArquivoDeEstudo(nome)) continue;
            totalArquivos++;
            final chave = normalizarCaminho(entidade.path);
            final chaveSync = resolverChaveSyncLocal(chave, vinculosDrive);
            final registro = (chaveSync != null ? progressoGlobal[chaveSync] : null) ??
                progressoGlobal[chave];
            if (registro != null) {
              somaProgresso += registro.progresso;
              if (registro.concluido) {
                arquivosConcluidos++;
              }
            }
          } else if (entidade is Directory) {
            final statsFilho = await calcularEstatisticasRecursivas(
              entidade.path,
              progressoGlobal,
              vinculosDrive: vinculosDrive,
              visitados: vistos,
            );
            totalArquivos += statsFilho.totalArquivos;
            arquivosConcluidos += statsFilho.arquivosConcluidos;
            somaProgresso += statsFilho.somaProgresso;
          }
        }
      }
    } catch (_) {
      // Ignora pastas protegidas ou inacessíveis
    }

    final resultado = EstatisticasProgresso(
      somaProgresso,
      totalArquivos,
      arquivosConcluidos,
    );
    _cacheEstatisticas[norm] = resultado;
    return resultado;
  }
}
