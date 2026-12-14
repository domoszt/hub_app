import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/preferencias_listagem.dart';
import '../../models/progresso_arquivo.dart';
import '../../services/armazenamento_service.dart';
import '../../services/explorador_service.dart';
import '../widgets/barra_janela_hub.dart';
import '../widgets/card_progresso_pasta.dart';
import '../widgets/dialogos_hub.dart';
import '../widgets/item_arquivo.dart';
import '../widgets/sidebar_hub.dart';
import '../widgets/tela_boas_vindas.dart';
import 'player_video_screen.dart';

class LayoutPrincipal extends StatefulWidget {
  final ArmazenamentoService? armazenamentoService;
  final ExploradorService? exploradorService;
  final Future<String?> Function({String? confirmButtonText})? selecionarPasta;

  const LayoutPrincipal({
    super.key,
    this.armazenamentoService,
    this.exploradorService,
    this.selecionarPasta,
  });

  @override
  State<LayoutPrincipal> createState() => _LayoutPrincipalState();
}

class _LayoutPrincipalState extends State<LayoutPrincipal> {
  late final ArmazenamentoService _armazenamento;
  late final ExploradorService _explorador;
  final TextEditingController _buscaController = TextEditingController();

  String? _caminhoRaiz;
  String? _caminhoPastaAtual;
  String? _nomePastaAtual;
  String? _ultimaPastaSalva;
  String? _ultimoCursoRaizSalvo;
  String? _ultimaAulaAberta;
  String? _ultimaAulaValida;
  double _velocidadeReproducao = 1.0;
  bool _inicializado = false;

  List<FileSystemEntity> _conteudoDaPasta = [];
  Map<String, DateTime> _datasModificacao = {};
  EstatisticasProgresso _estatisticasPastaAtual = EstatisticasProgresso.vazia;
  EstatisticasProgresso? _estatisticasUltimaPasta;
  Map<String, EstatisticasProgresso> _estatisticasCursos = {};
  bool _carregandoPasta = false;

  Map<String, ProgressoArquivo> _progressoGlobal = {};
  Map<String, String> _anotacoesGlobais = {};
  Map<String, String> _meusCursos = {};

  CriterioOrdenacao _criterioAtual = CriterioOrdenacao.nome;
  bool _ordemCrescente = true;
  FiltroTipo _filtroAtual = FiltroTipo.todos;
  FiltroStatus _filtroStatus = FiltroStatus.todos;
  String _termoBusca = '';

  int _versaoCarregamento = 0;

  @override
  void initState() {
    super.initState();
    _armazenamento = widget.armazenamentoService ?? ArmazenamentoService();
    _explorador = widget.exploradorService ?? ExploradorService();
    _inicializarDadosInternos();
  }

  @override
  void dispose() {
    _buscaController.dispose();
    super.dispose();
  }

  Future<void> _inicializarDadosInternos() async {
    final resultados = await Future.wait([
      _armazenamento.carregarAnotacoes(),
      _armazenamento.carregarCursos(),
      _armazenamento.carregarProgresso(),
      _armazenamento.carregarEstado(),
    ]);

    if (!mounted) return;
    final estado = resultados[3] as EstadoApp;

    String? pastaValida;
    if (estado.ultimaPastaAberta != null &&
        await Directory(estado.ultimaPastaAberta!).exists()) {
      pastaValida = estado.ultimaPastaAberta;
    }

    String? aulaValida;
    if (estado.ultimaAulaAberta != null &&
        await File(estado.ultimaAulaAberta!).exists()) {
      aulaValida = estado.ultimaAulaAberta;
    }

    if (!mounted) return;
    setState(() {
      _anotacoesGlobais = resultados[0] as Map<String, String>;
      _meusCursos = resultados[1] as Map<String, String>;
      _progressoGlobal = resultados[2] as Map<String, ProgressoArquivo>;
      _ultimaPastaSalva = pastaValida;
      _ultimoCursoRaizSalvo = estado.ultimoCursoRaiz;
      _ultimaAulaAberta = estado.ultimaAulaAberta;
      _ultimaAulaValida = aulaValida;
      _velocidadeReproducao = estado.velocidadeReproducao;
      _inicializado = true;
    });

    // Calcula estatísticas dos cursos e da última pasta em background (sem sair da Landing Page)
    _atualizarEstatisticasDosCursos();
    if (pastaValida != null) {
      _atualizarEstatisticasUltimaPasta(pastaValida);
    }
  }

  Future<void> _atualizarEstatisticasUltimaPasta(String caminhoPasta) async {
    final stats = await _explorador.calcularEstatisticasRecursivas(
      caminhoPasta,
      _progressoGlobal,
    );
    if (!mounted) return;
    setState(() {
      _estatisticasUltimaPasta = stats;
    });
  }

  Future<void> _persistirEstadoAtual() async {
    await _armazenamento.salvarEstado(
      EstadoApp(
        ultimaPastaAberta: _caminhoPastaAtual ?? _ultimaPastaSalva,
        ultimoCursoRaiz: _caminhoRaiz ?? _ultimoCursoRaizSalvo,
        ultimaAulaAberta: _ultimaAulaAberta,
        velocidadeReproducao: _velocidadeReproducao,
      ),
    );
  }

  Future<void> _retomarUltimaPasta() async {
    final pasta = _ultimaPastaSalva;
    if (pasta == null) return;
    if (_ultimoCursoRaizSalvo != null &&
        ExploradorService.estaDentroDaRaiz(pasta, _ultimoCursoRaizSalvo!)) {
      _caminhoRaiz = _ultimoCursoRaizSalvo;
    }
    await _carregarPasta(pasta, salvarEstado: false);
  }

  Future<void> _retomarUltimaAula() async {
    final aula = _ultimaAulaValida;
    await _retomarUltimaPasta();
    if (!mounted || aula == null) return;
    _abrirAulaPadrao(aula);
  }

  void _irParaHome() {
    _buscaController.clear();
    setState(() {
      _caminhoPastaAtual = null;
      _nomePastaAtual = null;
      _caminhoRaiz = null;
      _conteudoDaPasta = [];
      _filtroAtual = FiltroTipo.todos;
      _filtroStatus = FiltroStatus.todos;
      _termoBusca = '';
    });
    _atualizarEstatisticasDosCursos();
    if (_ultimaPastaSalva != null) {
      _atualizarEstatisticasUltimaPasta(_ultimaPastaSalva!);
    }
  }

  String? _nomeUltimoCursoOuPasta() {
    final pasta = _ultimaPastaSalva;
    if (pasta == null) return null;
    for (final entry in _meusCursos.entries) {
      if (ExploradorService.estaDentroDaRaiz(pasta, entry.key)) {
        final nomeSub = ExploradorService.nomeDoCaminho(pasta);
        if (ExploradorService.normalizarCaminho(pasta) ==
            ExploradorService.normalizarCaminho(entry.key)) {
          return entry.value;
        }
        return '${entry.value} • $nomeSub';
      }
    }
    return ExploradorService.nomeDoCaminho(pasta);
  }

  Future<void> _atualizarEstatisticasDosCursos() async {
    final cursosAtuais = Map<String, String>.from(_meusCursos);
    final novasStats = <String, EstatisticasProgresso>{};
    for (final caminho in cursosAtuais.keys) {
      novasStats[caminho] = await _explorador.calcularEstatisticasRecursivas(
        caminho,
        _progressoGlobal,
      );
    }
    if (!mounted) return;
    setState(() {
      _estatisticasCursos = novasStats;
    });
  }

  void _mostrarAviso(String mensagem, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(mensagem),
          behavior: SnackBarBehavior.floating,
          action: action,
        ),
      );
  }

  Future<String?> _escolherDiretorio(String confirmButtonText) {
    final custom = widget.selecionarPasta;
    if (custom != null) {
      return custom(confirmButtonText: confirmButtonText);
    }
    return getDirectoryPath(confirmButtonText: confirmButtonText);
  }

  // =========================================================
  // CURSOS (FAVORITOS)
  // =========================================================
  Future<void> _adicionarNovoCurso() async {
    final String? caminhoEscolhido = await _escolherDiretorio(
      'Selecionar Pasta do Curso',
    );
    if (caminhoEscolhido == null || !mounted) return;

    final caminhoNorm = ExploradorService.normalizarCaminho(caminhoEscolhido);
    final nomeSugerido = ExploradorService.nomeDoCaminho(caminhoNorm);

    final nomeEscolhido = await mostrarDialogoNomearCurso(
      context,
      nomeSugerido: nomeSugerido,
    );
    if (nomeEscolhido == null || !mounted) return;

    setState(() {
      _meusCursos[caminhoNorm] = nomeEscolhido;
    });
    final salvou = await _armazenamento.salvarCursos(_meusCursos);
    if (!salvou) {
      _mostrarAviso('Não foi possível salvar a lista de cursos.');
    }
    await _atualizarEstatisticasDosCursos();
  }

  /// Reaponta um curso movido para uma nova pasta no disco, migrando
  /// automaticamente cursos, progresso, anotações e estado de retomada.
  Future<void> _reapontarPastaCurso(String caminhoAntigo) async {
    final antigaNorm = ExploradorService.normalizarCaminho(caminhoAntigo);
    final nomeCurso = _meusCursos[antigaNorm];
    if (nomeCurso == null) return;

    final String? novoEscolhido = await _escolherDiretorio(
      'Selecionar Nova Pasta do Curso',
    );
    if (novoEscolhido == null || !mounted) return;

    final novaNorm = ExploradorService.normalizarCaminho(novoEscolhido);
    if (novaNorm == antigaNorm) return;

    // 1) Remapeia cursos mantendo a ordem original
    final novosCursos = <String, String>{};
    _meusCursos.forEach((k, v) {
      if (k == antigaNorm) {
        novosCursos[novaNorm] = nomeCurso;
      } else {
        novosCursos[k] = v;
      }
    });

    // 2) Remapeia progresso interno
    int aulasMigradas = 0;
    final novoProgresso = <String, ProgressoArquivo>{};
    _progressoGlobal.forEach((k, v) {
      final remapeado = ExploradorService.remapearCaminho(
        k,
        raizAntiga: antigaNorm,
        raizNova: novaNorm,
      );
      if (remapeado != null) {
        novoProgresso[remapeado] = v;
        aulasMigradas++;
      } else {
        novoProgresso[k] = v;
      }
    });

    // 3) Remapeia anotações globais
    int anotacoesMigradas = 0;
    final novasAnotacoes = <String, String>{};
    _anotacoesGlobais.forEach((k, v) {
      final remapeado = ExploradorService.remapearCaminho(
        k,
        raizAntiga: antigaNorm,
        raizNova: novaNorm,
      );
      if (remapeado != null) {
        novasAnotacoes[remapeado] = v;
        anotacoesMigradas++;
      } else {
        novasAnotacoes[k] = v;
      }
    });

    // 4) Remapeia referências de navegação/estado
    String? remapOpcional(String? alvo) {
      if (alvo == null) return null;
      return ExploradorService.remapearCaminho(
            alvo,
            raizAntiga: antigaNorm,
            raizNova: novaNorm,
          ) ??
          alvo;
    }

    _explorador.invalidarCacheEstatisticas();
    setState(() {
      _meusCursos = novosCursos;
      _progressoGlobal = novoProgresso;
      _anotacoesGlobais = novasAnotacoes;
      _caminhoRaiz = remapOpcional(_caminhoRaiz);
      _ultimaPastaSalva = remapOpcional(_ultimaPastaSalva);
      _ultimoCursoRaizSalvo = remapOpcional(_ultimoCursoRaizSalvo);
      _ultimaAulaAberta = remapOpcional(_ultimaAulaAberta);
      _ultimaAulaValida = remapOpcional(_ultimaAulaValida);
    });

    await Future.wait([
      _armazenamento.salvarCursos(_meusCursos),
      _armazenamento.salvarProgresso(_progressoGlobal),
      _armazenamento.salvarAnotacoes(_anotacoesGlobais),
      _persistirEstadoAtual(),
    ]);

    await _atualizarEstatisticasDosCursos();
    await _carregarPasta(novaNorm);

    _mostrarAviso(
      'Pasta atualizada! $aulasMigradas ${aulasMigradas == 1 ? 'aula' : 'aulas'} e $anotacoesMigradas ${anotacoesMigradas == 1 ? 'anotação' : 'anotações'} preservadas.',
    );
  }

  Future<void> _removerCurso(String caminho) async {
    final nomeRemovido = _meusCursos[caminho];
    if (nomeRemovido == null) return;

    setState(() {
      _meusCursos.remove(caminho);
      _estatisticasCursos.remove(caminho);
    });
    final salvou = await _armazenamento.salvarCursos(_meusCursos);
    if (!salvou) {
      _mostrarAviso('Não foi possível salvar a lista de cursos.');
      return;
    }

    _mostrarAviso(
      'Atalho "$nomeRemovido" removido.',
      action: SnackBarAction(
        label: 'Desfazer',
        onPressed: () async {
          if (!mounted) return;
          setState(() {
            _meusCursos[caminho] = nomeRemovido;
          });
          await _armazenamento.salvarCursos(_meusCursos);
          await _atualizarEstatisticasDosCursos();
        },
      ),
    );
  }

  // =========================================================
  // ANOTAÇÕES
  // =========================================================
  Future<void> _abrirPainelAnotacao(
    String caminhoAbsoluto,
    String nomeExibicao, {
    Duration? posicaoAtualVideo,
    ValueChanged<Duration>? onPularParaTempo,
  }) async {
    final chave = ExploradorService.normalizarCaminho(caminhoAbsoluto);
    final novoTexto = await mostrarDialogoAnotacao(
      context,
      nomeExibicao: nomeExibicao,
      textoInicial: _anotacoesGlobais[chave] ?? '',
      posicaoAtualVideo: posicaoAtualVideo,
      onPularParaTempo: onPularParaTempo,
    );
    if (novoTexto == null || !mounted) return;

    setState(() {
      if (novoTexto.trim().isEmpty) {
        _anotacoesGlobais.remove(chave);
      } else {
        _anotacoesGlobais[chave] = novoTexto;
      }
    });

    final salvou = await _armazenamento.salvarAnotacoes(_anotacoesGlobais);
    if (!salvou) {
      _mostrarAviso('Não foi possível salvar a anotação.');
    }
  }

  // =========================================================
  // NAVEGAÇÃO E ESTATÍSTICAS ASSÍNCRONAS
  // =========================================================
  bool get _podeVoltar {
    if (_caminhoPastaAtual == null || _caminhoRaiz == null) return false;
    return ExploradorService.normalizarCaminho(_caminhoPastaAtual!) !=
        ExploradorService.normalizarCaminho(_caminhoRaiz!);
  }

  Future<void> _abrirDiretorio() async {
    final String? caminhoEscolhido = await _escolherDiretorio(
      'Escolher Pasta Workspace',
    );
    if (caminhoEscolhido == null || !mounted) return;

    final caminhoNorm = ExploradorService.normalizarCaminho(caminhoEscolhido);
    setState(() {
      _caminhoRaiz = caminhoNorm;
    });
    await _carregarPasta(caminhoNorm);
  }

  Future<void> _carregarPasta(String caminho, {bool salvarEstado = true}) async {
    final versaoAtual = ++_versaoCarregamento;
    final caminhoNorm = ExploradorService.normalizarCaminho(caminho);

    if (mounted) {
      setState(() {
        _carregandoPasta = true;
      });
    }

    ConteudoPastaCarregado carregado;
    try {
      carregado = await _explorador.carregarPasta(caminhoNorm);
    } on PathNotFoundException {
      if (mounted && versaoAtual == _versaoCarregamento) {
        setState(() => _carregandoPasta = false);
      }
      String? cursoAssociado;
      for (final chaveCurso in _meusCursos.keys) {
        if (ExploradorService.estaDentroDaRaiz(caminhoNorm, chaveCurso)) {
          cursoAssociado = chaveCurso;
          break;
        }
      }
      _mostrarAviso(
        'Pasta não encontrada: $caminhoNorm',
        action: cursoAssociado != null
            ? SnackBarAction(
                label: 'Reapontar pasta',
                onPressed: () => _reapontarPastaCurso(cursoAssociado!),
              )
            : null,
      );
      return;
    } catch (e) {
      debugPrint('Erro ao listar pasta: $e');
      if (mounted && versaoAtual == _versaoCarregamento) {
        setState(() => _carregandoPasta = false);
      }
      _mostrarAviso('Não foi possível abrir a pasta selecionada.');
      return;
    }

    if (!mounted || versaoAtual != _versaoCarregamento) return;

    final ordenadas = _explorador.ordenarEntidades(
      carregado.entidades,
      criterio: _criterioAtual,
      crescente: _ordemCrescente,
      datasModificacao: carregado.datasModificacao,
    );

    setState(() {
      if (_caminhoRaiz == null ||
          !ExploradorService.estaDentroDaRaiz(carregado.caminhoNormalizado, _caminhoRaiz!)) {
        _caminhoRaiz = carregado.caminhoNormalizado;
      }
      _caminhoPastaAtual = carregado.caminhoNormalizado;
      _nomePastaAtual = carregado.nomePasta;
      _ultimaPastaSalva = carregado.caminhoNormalizado;
      _ultimoCursoRaizSalvo = _caminhoRaiz;
      _datasModificacao = carregado.datasModificacao;
      _conteudoDaPasta = ordenadas;
      _estatisticasPastaAtual =
          _explorador.obterEstatisticaEmCache(carregado.caminhoNormalizado) ??
              EstatisticasProgresso.vazia;
    });

    if (salvarEstado) {
      _persistirEstadoAtual();
    }

    await _recalcularEstatisticas(carregado.caminhoNormalizado, versaoAtual);
  }

  Future<void> _recalcularEstatisticas(String caminhoPasta, int versao) async {
    final stats = await _explorador.calcularEstatisticasRecursivas(
      caminhoPasta,
      _progressoGlobal,
    );

    if (!mounted || versao != _versaoCarregamento) return;
    setState(() {
      _estatisticasPastaAtual = stats;
      _carregandoPasta = false;
    });
  }

  void _reordenarLista() {
    _conteudoDaPasta = _explorador.ordenarEntidades(
      _conteudoDaPasta,
      criterio: _criterioAtual,
      crescente: _ordemCrescente,
      datasModificacao: _datasModificacao,
    );
  }

  // =========================================================
  // PROGRESSO INTERNO (ARQUIVO E MÓDULO INTEIRO)
  // =========================================================
  Future<void> _atualizarProgresso(
    String caminhoArquivo,
    ProgressoArquivo novoProgresso,
  ) async {
    final chave = ExploradorService.normalizarCaminho(caminhoArquivo);
    _explorador.invalidarCacheEstatisticas();

    setState(() {
      _progressoGlobal[chave] = novoProgresso;
    });

    final salvou = await _armazenamento.salvarProgresso(_progressoGlobal);
    if (!salvou) {
      _mostrarAviso('Não foi possível salvar o progresso no disco.');
    }

    final pastaAtual = _caminhoPastaAtual;
    if (pastaAtual != null) {
      final versao = ++_versaoCarregamento;
      await _recalcularEstatisticas(pastaAtual, versao);
    }
    await _atualizarEstatisticasDosCursos();
  }

  Future<void> _alternarConclusaoPasta(
    String caminhoPasta,
    String nomePasta,
    bool marcarComoConcluida,
  ) async {
    final arquivos = await _explorador.listarArquivosDeEstudoRecursivo(caminhoPasta);
    if (arquivos.isEmpty) {
      _mostrarAviso('Nenhum arquivo de estudo encontrado em "$nomePasta".');
      return;
    }

    // Guarda snapshot para suportar "Desfazer"
    final snapshotAnterior = <String, ProgressoArquivo?>{
      for (final arq in arquivos) arq: _progressoGlobal[arq],
    };

    _explorador.invalidarCacheEstatisticas();
    setState(() {
      for (final arq in arquivos) {
        _progressoGlobal[arq] = marcarComoConcluida
            ? const ProgressoArquivo(progresso: 1.0, concluido: true)
            : ProgressoArquivo.zerado;
      }
    });

    final salvou = await _armazenamento.salvarProgresso(_progressoGlobal);
    if (!salvou) {
      _mostrarAviso('Não foi possível salvar o progresso da pasta.');
      return;
    }

    final pastaAtual = _caminhoPastaAtual;
    if (pastaAtual != null) {
      final versao = ++_versaoCarregamento;
      await _recalcularEstatisticas(pastaAtual, versao);
    }
    await _atualizarEstatisticasDosCursos();

    _mostrarAviso(
      marcarComoConcluida
          ? '"$nomePasta" marcada como concluída (${arquivos.length} ${arquivos.length == 1 ? 'aula' : 'aulas'}).'
          : '"$nomePasta" desmarcada.',
      action: SnackBarAction(
        label: 'Desfazer',
        onPressed: () async {
          if (!mounted) return;
          _explorador.invalidarCacheEstatisticas();
          setState(() {
            snapshotAnterior.forEach((arq, anterior) {
              if (anterior == null) {
                _progressoGlobal.remove(arq);
              } else {
                _progressoGlobal[arq] = anterior;
              }
            });
          });
          await _armazenamento.salvarProgresso(_progressoGlobal);
          final pAtual = _caminhoPastaAtual;
          if (pAtual != null) {
            final v = ++_versaoCarregamento;
            await _recalcularEstatisticas(pAtual, v);
          }
          await _atualizarEstatisticasDosCursos();
        },
      ),
    );
  }

  Future<void> _abrirPainelProgresso(
    String caminhoArquivo,
    String nomeArquivo,
    ProgressoArquivo progressoAtual,
  ) async {
    final resultado = await mostrarDialogoProgresso(
      context,
      nomeArquivo: nomeArquivo,
      progressoAtual: progressoAtual,
    );
    if (resultado == null || !mounted) return;
    await _atualizarProgresso(caminhoArquivo, resultado);
  }

  void _abrirArquivoNoSistema(String caminhoNorm) {
    setState(() {
      _ultimaAulaAberta = caminhoNorm;
      _ultimaAulaValida = caminhoNorm;
    });
    _persistirEstadoAtual();

    if (!Platform.isWindows) return;
    Process.run('explorer', [caminhoNorm]).catchError((e) {
      debugPrint('Erro ao abrir arquivo: $e');
      _mostrarAviso('Não foi possível abrir o arquivo.');
      return ProcessResult(0, 1, '', '$e');
    });
  }

  Future<void> _abrirVideoNoPlayerEmbutido(String caminhoVideoNorm) async {
    final videosDaPasta = _conteudoDaPasta
        .whereType<File>()
        .map((f) => ExploradorService.normalizarCaminho(f.path))
        .where((c) => ExploradorService.eVideo(ExploradorService.nomeDoCaminho(c)))
        .toList();

    final playlist = videosDaPasta.contains(caminhoVideoNorm)
        ? videosDaPasta
        : [caminhoVideoNorm];
    final indice = playlist.indexOf(caminhoVideoNorm);

    setState(() {
      _ultimaAulaAberta = caminhoVideoNorm;
      _ultimaAulaValida = caminhoVideoNorm;
    });
    _persistirEstadoAtual();

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerVideoScreen(
          playlistCaminhos: playlist,
          indiceInicial: indice < 0 ? 0 : indice,
          progressoInicial: _progressoGlobal,
          temAnotacao: (c) => _anotacoesGlobais.containsKey(c),
          velocidadeInicial: _velocidadeReproducao,
          onProgressoAtualizado: _atualizarProgresso,
          onVelocidadeAlterada: (vel) {
            setState(() => _velocidadeReproducao = vel);
            _persistirEstadoAtual();
          },
          onAbrirAnotacao: _abrirPainelAnotacao,
          onAbrirExterno: _abrirArquivoNoSistema,
          onAulaTrocada: (novoCaminho) {
            setState(() {
              _ultimaAulaAberta = novoCaminho;
              _ultimaAulaValida = novoCaminho;
            });
            _persistirEstadoAtual();
          },
        ),
      ),
    );
  }

  void _abrirAulaPadrao(String caminhoNorm) {
    final nome = ExploradorService.nomeDoCaminho(caminhoNorm);
    if (ExploradorService.eVideo(nome)) {
      _abrirVideoNoPlayerEmbutido(caminhoNorm);
    } else {
      _abrirArquivoNoSistema(caminhoNorm);
    }
  }

  /// Retorna a aula recomendada para retomar na pasta atual (última aberta pendente ou 1ª pendente).
  ({String caminho, String nomeExibicao, bool eRetomada})? _obterProximaAulaPendente() {
    final arquivosEstudo = _conteudoDaPasta.whereType<File>().where((f) {
      return ExploradorService.eArquivoDeEstudo(ExploradorService.nomeDoCaminho(f.path));
    }).toList();
    if (arquivosEstudo.isEmpty) return null;

    if (_ultimaAulaAberta != null) {
      for (final f in arquivosEstudo) {
        final norm = ExploradorService.normalizarCaminho(f.path);
        if (norm == _ultimaAulaAberta) {
          final reg = _progressoGlobal[norm] ?? ProgressoArquivo.zerado;
          if (!reg.concluido) {
            return (
              caminho: norm,
              nomeExibicao: ExploradorService.limparExtensao(ExploradorService.nomeDoCaminho(norm)),
              eRetomada: true,
            );
          }
        }
      }
    }

    for (final f in arquivosEstudo) {
      final norm = ExploradorService.normalizarCaminho(f.path);
      final reg = _progressoGlobal[norm] ?? ProgressoArquivo.zerado;
      if (!reg.concluido) {
        return (
          caminho: norm,
          nomeExibicao: ExploradorService.limparExtensao(ExploradorService.nomeDoCaminho(norm)),
          eRetomada: false,
        );
      }
    }

    return null;
  }

  Widget _buildFiltroPill({
    required String texto,
    required bool isSelected,
    required VoidCallback onTap,
    IconData? icone,
  }) {
    return Material(
      color: isSelected ? Colors.white.withValues(alpha: 0.12) : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: isSelected
              ? Colors.white.withValues(alpha: 0.2)
              : Colors.white.withValues(alpha: 0.08),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 7.0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icone != null) ...[
                Icon(
                  icone,
                  size: 15,
                  color: isSelected ? Colors.white : Colors.white70,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                texto,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected ? Colors.white : Colors.white70,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBannerContinuar(
    ({String caminho, String nomeExibicao, bool eRetomada}) proxima,
  ) {
    return Material(
      color: Colors.blueAccent.withValues(alpha: 0.10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.blueAccent.withValues(alpha: 0.28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _abrirAulaPadrao(proxima.caminho),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
          child: Row(
            children: [
              const Icon(Icons.play_circle_filled_rounded, color: Colors.blueAccent, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      proxima.eRetomada ? 'CONTINUAR DE ONDE PAREI' : 'PRÓXIMA AULA PENDENTE',
                      style: GoogleFonts.inter(
                        color: Colors.blueAccent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      proxima.nomeExibicao,
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Abrir',
                style: GoogleFonts.inter(
                  color: Colors.blueAccent,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.arrow_forward_rounded, color: Colors.blueAccent, size: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildListaVazia() {
    final bool filtroAtivo = (_filtroAtual != FiltroTipo.todos ||
            _filtroStatus != FiltroStatus.todos ||
            _termoBusca.trim().isNotEmpty) &&
        _conteudoDaPasta.isNotEmpty;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            filtroAtivo ? Icons.filter_alt_off_rounded : Icons.folder_off_outlined,
            size: 48,
            color: Colors.white38,
          ),
          const SizedBox(height: 16),
          Text(
            filtroAtivo
                ? 'Nenhum item corresponde ao filtro atual'
                : 'Esta pasta está vazia',
            style: GoogleFonts.inter(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Colors.white70,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            filtroAtivo
                ? 'Tente ajustar a busca ou limpar os filtros para ver todos os arquivos.'
                : 'Adicione aulas ou abra outra subpasta para começar.',
            style: const TextStyle(color: Colors.white54, fontSize: 13),
          ),
          if (filtroAtivo) ...[
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: () {
                _buscaController.clear();
                setState(() {
                  _filtroAtual = FiltroTipo.todos;
                  _filtroStatus = FiltroStatus.todos;
                  _termoBusca = '';
                });
              },
              icon: const Icon(Icons.clear_rounded, size: 16),
              label: const Text('Limpar filtro'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool exibindoHome = _caminhoPastaAtual == null;
    final arvore = ExploradorService.construirArvore(_caminhoRaiz, _caminhoPastaAtual);
    final listaExibicao = _explorador.filtrarEntidades(
      _conteudoDaPasta,
      _filtroAtual,
      filtroStatus: _filtroStatus,
      termoBusca: _termoBusca,
      progressoGlobal: _progressoGlobal,
    );
    final String rotuloOrdenacao =
        _criterioAtual == CriterioOrdenacao.nome ? 'Nome' : 'Data';
    final proximaAula = _caminhoPastaAtual != null ? _obterProximaAulaPendente() : null;

    return Scaffold(
      body: Column(
        children: [
          BarraJanelaHub(
            corFundo: Theme.of(context).scaffoldBackgroundColor,
            larguraFaixaEsquerda: exibindoHome ? null : 280,
            corFaixaEsquerda: exibindoHome ? null : Theme.of(context).colorScheme.surface,
          ),
          Expanded(
            child: !_inicializado
                ? ColoredBox(color: Theme.of(context).scaffoldBackgroundColor)
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: exibindoHome
                        ? TelaBoasVindas(
                            key: const ValueKey('home_landing'),
                            meusCursos: _meusCursos,
                            estatisticasCursos: _estatisticasCursos,
                            anotacoesGlobais: _anotacoesGlobais,
                            ultimaPastaValida: _ultimaPastaSalva,
                            nomeUltimoCursoOuPasta: _nomeUltimoCursoOuPasta(),
                            estatisticasUltimaPasta: _estatisticasUltimaPasta,
                            ultimaAulaValida: _ultimaAulaValida,
                            progressoUltimaAula: _ultimaAulaValida != null
                                ? _progressoGlobal[_ultimaAulaValida!]
                                : null,
                            onRetomarAula: _retomarUltimaAula,
                            onAbrirUltimaPasta: _retomarUltimaPasta,
                            onSelecionarCurso: _carregarPasta,
                            onAdicionarCurso: _adicionarNovoCurso,
                            onAbrirDiretorio: _abrirDiretorio,
                            onAbrirAnotacao: _abrirPainelAnotacao,
                          )
                        : Row(
                            key: const ValueKey('explorador_cursos'),
                            children: [
                              SidebarHub(
                                meusCursos: _meusCursos,
                                estatisticasCursos: _estatisticasCursos,
                                arvore: arvore,
                                caminhoPastaAtual: _caminhoPastaAtual,
                                anotacoesGlobais: _anotacoesGlobais,
                                onAdicionarCurso: _adicionarNovoCurso,
                                onRemoverCurso: _removerCurso,
                                onReapontarCurso: _reapontarPastaCurso,
                                onSelecionarPasta: _carregarPasta,
                                onAbrirAnotacao: _abrirPainelAnotacao,
                                onAbrirDiretorioManual: _abrirDiretorio,
                                onIrParaHome: _irParaHome,
                              ),
                              Expanded(
                                child: Container(
                                  color: Theme.of(context).scaffoldBackgroundColor,
                                  child: Column(
                                    children: [
                                      if (_carregandoPasta)
                                        const LinearProgressIndicator(
                                          minHeight: 2,
                                          backgroundColor: Colors.transparent,
                                          valueColor: AlwaysStoppedAnimation<Color>(Colors.blueAccent),
                                        ),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Padding(
                                              padding: const EdgeInsets.fromLTRB(32.0, 28.0, 32.0, 14.0),
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      IconButton(
                                                        icon: Icon(
                                                          Icons.arrow_back_rounded,
                                                          color: _podeVoltar ? Colors.white70 : Colors.white24,
                                                        ),
                                                        tooltip: _podeVoltar ? 'Voltar nível' : 'Você está na raiz',
                                                        onPressed: _podeVoltar
                                                            ? () {
                                                                final pastaPai =
                                                                    Directory(_caminhoPastaAtual!).parent.path;
                                                                _carregarPasta(pastaPai);
                                                              }
                                                            : null,
                                                        style: IconButton.styleFrom(
                                                          backgroundColor: Colors.white.withValues(alpha: 0.06),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 16),
                                                      Expanded(
                                                        child: Text(
                                                          _nomePastaAtual!,
                                                          style: GoogleFonts.inter(
                                                            fontSize: 26,
                                                            fontWeight: FontWeight.bold,
                                                            color: Colors.white,
                                                          ),
                                                          overflow: TextOverflow.ellipsis,
                                                        ),
                                                      ),
                                                      SizedBox(
                                                        width: 220,
                                                        height: 36,
                                                        child: TextField(
                                                          controller: _buscaController,
                                                          onChanged: (valor) {
                                                            setState(() {
                                                              _termoBusca = valor;
                                                            });
                                                          },
                                                          style: const TextStyle(fontSize: 13, color: Colors.white),
                                                          decoration: InputDecoration(
                                                            hintText: 'Buscar nesta pasta...',
                                                            hintStyle: const TextStyle(color: Colors.white54, fontSize: 12.5),
                                                            prefixIcon: const Icon(Icons.search_rounded, size: 17, color: Colors.white54),
                                                            suffixIcon: _termoBusca.isNotEmpty
                                                                ? IconButton(
                                                                    icon: const Icon(Icons.close_rounded, size: 15, color: Colors.white54),
                                                                    onPressed: () {
                                                                      _buscaController.clear();
                                                                      setState(() => _termoBusca = '');
                                                                    },
                                                                    tooltip: 'Limpar busca',
                                                                  )
                                                                : null,
                                                            filled: true,
                                                            fillColor: Colors.white.withValues(alpha: 0.06),
                                                            contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 10),
                                                            border: OutlineInputBorder(
                                                              borderRadius: BorderRadius.circular(8),
                                                              borderSide: BorderSide.none,
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 10),
                                                      PopupMenuButton<CriterioOrdenacao>(
                                                        tooltip: 'Ordenar por',
                                                        color: Theme.of(context).colorScheme.surface,
                                                        onSelected: (CriterioOrdenacao criterio) {
                                                          setState(() {
                                                            _criterioAtual = criterio;
                                                            _reordenarLista();
                                                          });
                                                        },
                                                        itemBuilder: (BuildContext context) =>
                                                            <PopupMenuEntry<CriterioOrdenacao>>[
                                                          PopupMenuItem<CriterioOrdenacao>(
                                                            value: CriterioOrdenacao.nome,
                                                            child: Text(
                                                              'Nome',
                                                              style: TextStyle(
                                                                color: _criterioAtual == CriterioOrdenacao.nome
                                                                    ? Colors.blueAccent
                                                                    : Colors.white,
                                                                fontWeight: _criterioAtual == CriterioOrdenacao.nome
                                                                    ? FontWeight.bold
                                                                    : FontWeight.normal,
                                                              ),
                                                            ),
                                                          ),
                                                          PopupMenuItem<CriterioOrdenacao>(
                                                            value: CriterioOrdenacao.data,
                                                            child: Text(
                                                              'Data de Modificação',
                                                              style: TextStyle(
                                                                color: _criterioAtual == CriterioOrdenacao.data
                                                                    ? Colors.blueAccent
                                                                    : Colors.white,
                                                                fontWeight: _criterioAtual == CriterioOrdenacao.data
                                                                    ? FontWeight.bold
                                                                    : FontWeight.normal,
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                        child: Container(
                                                          padding: const EdgeInsets.symmetric(
                                                            horizontal: 12,
                                                            vertical: 8,
                                                          ),
                                                          decoration: BoxDecoration(
                                                            color: Colors.white.withValues(alpha: 0.06),
                                                            borderRadius: BorderRadius.circular(8),
                                                          ),
                                                          child: Row(
                                                            mainAxisSize: MainAxisSize.min,
                                                            children: [
                                                              const Icon(
                                                                Icons.sort_rounded,
                                                                color: Colors.white70,
                                                                size: 18,
                                                              ),
                                                              const SizedBox(width: 6),
                                                              Text(
                                                                rotuloOrdenacao,
                                                                style: GoogleFonts.inter(
                                                                  color: Colors.white70,
                                                                  fontSize: 13,
                                                                  fontWeight: FontWeight.w500,
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 8),
                                                      Tooltip(
                                                        message: _ordemCrescente
                                                            ? 'Ordem crescente (clique para inverter)'
                                                            : 'Ordem decrescente (clique para inverter)',
                                                        child: IconButton(
                                                          icon: Icon(
                                                            _ordemCrescente
                                                                ? Icons.arrow_downward_rounded
                                                                : Icons.arrow_upward_rounded,
                                                            color: Colors.white70,
                                                            size: 18,
                                                          ),
                                                          style: IconButton.styleFrom(
                                                            backgroundColor: Colors.white.withValues(alpha: 0.06),
                                                          ),
                                                          onPressed: () {
                                                            setState(() {
                                                              _ordemCrescente = !_ordemCrescente;
                                                              _reordenarLista();
                                                            });
                                                          },
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 16),
                                                  Wrap(
                                                    spacing: 8,
                                                    runSpacing: 8,
                                                    crossAxisAlignment: WrapCrossAlignment.center,
                                                    children: [
                                                      _buildFiltroPill(
                                                        texto: 'Todos',
                                                        icone: Icons.apps_rounded,
                                                        isSelected: _filtroAtual == FiltroTipo.todos,
                                                        onTap: () => setState(() => _filtroAtual = FiltroTipo.todos),
                                                      ),
                                                      _buildFiltroPill(
                                                        texto: 'Vídeos',
                                                        icone: Icons.play_circle_outline_rounded,
                                                        isSelected: _filtroAtual == FiltroTipo.videos,
                                                        onTap: () => setState(() => _filtroAtual = FiltroTipo.videos),
                                                      ),
                                                      _buildFiltroPill(
                                                        texto: 'Textos',
                                                        icone: Icons.picture_as_pdf_outlined,
                                                        isSelected: _filtroAtual == FiltroTipo.textos,
                                                        onTap: () => setState(() => _filtroAtual = FiltroTipo.textos),
                                                      ),
                                                      Container(
                                                        width: 1,
                                                        height: 20,
                                                        margin: const EdgeInsets.symmetric(horizontal: 4),
                                                        color: Colors.white12,
                                                      ),
                                                      _buildFiltroPill(
                                                        texto: 'Qualquer status',
                                                        isSelected: _filtroStatus == FiltroStatus.todos,
                                                        onTap: () => setState(() => _filtroStatus = FiltroStatus.todos),
                                                      ),
                                                      _buildFiltroPill(
                                                        texto: 'Não assistidas',
                                                        isSelected: _filtroStatus == FiltroStatus.naoAssistidas,
                                                        onTap: () => setState(() => _filtroStatus = FiltroStatus.naoAssistidas),
                                                      ),
                                                      _buildFiltroPill(
                                                        texto: 'Em andamento',
                                                        isSelected: _filtroStatus == FiltroStatus.emAndamento,
                                                        onTap: () => setState(() => _filtroStatus = FiltroStatus.emAndamento),
                                                      ),
                                                      _buildFiltroPill(
                                                        texto: 'Concluídas',
                                                        isSelected: _filtroStatus == FiltroStatus.concluidas,
                                                        onTap: () => setState(() => _filtroStatus = FiltroStatus.concluidas),
                                                      ),
                                                    ],
                                                  ),
                                                  if (_estatisticasPastaAtual.temArquivos) ...[
                                                    const SizedBox(height: 18),
                                                    CardProgressoPasta(estatisticas: _estatisticasPastaAtual),
                                                  ],
                                                  if (proximaAula != null) ...[
                                                    const SizedBox(height: 12),
                                                    _buildBannerContinuar(proximaAula),
                                                  ],
                                                ],
                                              ),
                                            ),
                                            Expanded(
                                              child: listaExibicao.isEmpty
                                                  ? _buildListaVazia()
                                                  : ListView.builder(
                                                      padding: const EdgeInsets.symmetric(horizontal: 32.0),
                                                      itemCount: listaExibicao.length,
                                                      itemBuilder: (context, index) {
                                                        final arquivo = listaExibicao[index];
                                                        final caminhoNorm =
                                                            ExploradorService.normalizarCaminho(arquivo.path);
                                                        final nomeArquivoCompleto =
                                                            ExploradorService.nomeDoCaminho(caminhoNorm);
                                                        final isPasta = arquivo is Directory;

                                                        double progressoReal = 0.0;
                                                        bool concluidoReal = false;
                                                        ProgressoArquivo registroArquivo = ProgressoArquivo.zerado;

                                                        if (isPasta) {
                                                          final statsFilha =
                                                              _explorador.obterEstatisticaEmCache(caminhoNorm) ??
                                                                  EstatisticasProgresso.vazia;
                                                          progressoReal = statsFilha.progressoMedio;
                                                          concluidoReal = statsFilha.concluido;
                                                        } else {
                                                          registroArquivo =
                                                              _progressoGlobal[caminhoNorm] ??
                                                                  ProgressoArquivo.zerado;
                                                          progressoReal = registroArquivo.progresso;
                                                          concluidoReal = registroArquivo.concluido;
                                                        }

                                                        return ItemArquivo(
                                                          nomeCompleto: nomeArquivoCompleto,
                                                          nomeExibicao: isPasta
                                                              ? nomeArquivoCompleto
                                                              : ExploradorService.limparExtensao(
                                                                  nomeArquivoCompleto,
                                                                ),
                                                          isPasta: isPasta,
                                                          eVideo: ExploradorService.eVideo(nomeArquivoCompleto),
                                                          eTexto: ExploradorService.eTexto(nomeArquivoCompleto),
                                                          progresso: progressoReal,
                                                          concluido: concluidoReal,
                                                          temAnotacao:
                                                              _anotacoesGlobais.containsKey(caminhoNorm),
                                                          onTap: isPasta
                                                              ? () => _carregarPasta(caminhoNorm)
                                                              : () => _abrirAulaPadrao(caminhoNorm),
                                                          onAbrirExterno: (!isPasta &&
                                                                  ExploradorService.eVideo(nomeArquivoCompleto))
                                                              ? () => _abrirArquivoNoSistema(caminhoNorm)
                                                              : null,
                                                          onEditProgresso: isPasta
                                                              ? null
                                                              : () => _abrirPainelProgresso(
                                                                    caminhoNorm,
                                                                    nomeArquivoCompleto,
                                                                    registroArquivo,
                                                                  ),
                                                          onToggleConcluido: isPasta
                                                              ? null
                                                              : () => _atualizarProgresso(
                                                                    caminhoNorm,
                                                                    ProgressoArquivo(
                                                                      progresso: concluidoReal ? 0.0 : 1.0,
                                                                      concluido: !concluidoReal,
                                                                    ),
                                                                  ),
                                                          onTogglePastaConcluida: isPasta
                                                              ? () => _alternarConclusaoPasta(
                                                                    caminhoNorm,
                                                                    nomeArquivoCompleto,
                                                                    !concluidoReal,
                                                                  )
                                                              : null,
                                                          onEditAnotacao: isPasta
                                                              ? null
                                                              : () => _abrirPainelAnotacao(
                                                                    caminhoNorm,
                                                                    nomeArquivoCompleto,
                                                                  ),
                                                        );
                                                      },
                                                    ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}
