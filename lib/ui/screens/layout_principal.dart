import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/item_explorador.dart';
import '../../models/preferencias_listagem.dart';
import '../../models/progresso_arquivo.dart';
import '../../services/armazenamento_service.dart';
import '../../services/explorador_service.dart';
import '../../services/google_auth_service.dart';
import '../../services/google_drive_service.dart';
import '../../services/plataforma_service.dart';
import '../../services/sync_service.dart';
import '../widgets/barra_janela_hub.dart';
import '../widgets/card_progresso_pasta.dart';
import '../widgets/dialogo_google_drive.dart';
import '../widgets/dialogos_hub.dart';
import '../widgets/item_arquivo.dart';
import '../widgets/sidebar_hub.dart';
import '../widgets/tela_boas_vindas.dart';
import 'player_video_screen.dart';

class LayoutPrincipal extends StatefulWidget {
  final ArmazenamentoService? armazenamentoService;
  final ExploradorService? exploradorService;
  final GoogleAuthService? googleAuthService;
  final GoogleDriveService? googleDriveService;
  final SyncService? syncService;
  final Future<String?> Function({String? confirmButtonText})? selecionarPasta;

  const LayoutPrincipal({
    super.key,
    this.armazenamentoService,
    this.exploradorService,
    this.googleAuthService,
    this.googleDriveService,
    this.syncService,
    this.selecionarPasta,
  });

  @override
  State<LayoutPrincipal> createState() => _LayoutPrincipalState();
}

class _LayoutPrincipalState extends State<LayoutPrincipal>
    with WidgetsBindingObserver {
  late final ArmazenamentoService _armazenamento;
  late final ExploradorService _explorador;
  late final GoogleAuthService _googleAuth;
  late final GoogleDriveService _googleDrive;
  late final SyncService _syncService;
  final TextEditingController _buscaController = TextEditingController();

  String? _caminhoRaiz;
  String? _caminhoPastaAtual;
  String? _nomePastaAtual;
  String? _ultimaPastaSalva;
  String? _ultimoCursoRaizSalvo;
  String? _ultimaAulaAberta;
  String? _ultimaAulaValida;
  double _velocidadeReproducao = 1.0;
  int _velocidadeAtualizadaEmMs = 0;
  bool _playerAberto = false;
  bool _inicializado = false;

  List<ItemExplorador> _conteudoDaPasta = [];
  List<NoArvore> _trilhaDrive = [];
  EstatisticasProgresso _estatisticasPastaAtual = EstatisticasProgresso.vazia;
  EstatisticasProgresso? _estatisticasUltimaPasta;
  Map<String, EstatisticasProgresso> _estatisticasCursos = {};
  bool _carregandoPasta = false;

  Map<String, ProgressoArquivo> _progressoGlobal = {};
  Map<String, String> _anotacoesGlobais = {};
  Map<String, int> _timestampsAnotacoes = {};
  Map<String, String> _meusCursos = {};
  Map<String, String> _vinculosDrive = {};
  Map<String, int> _cursosDriveRemovidos = {};

  StatusSync _statusSync = StatusSync.desconectado;
  DateTime? _ultimoSync;
  Timer? _debounceSync;
  Timer? _timerSyncPeriodico;
  bool _sincronizandoAgora = false;
  bool _syncPendente = false;

  CriterioOrdenacao _criterioAtual = CriterioOrdenacao.nome;
  bool _ordemCrescente = true;
  FiltroTipo _filtroAtual = FiltroTipo.todos;
  FiltroStatus _filtroStatus = FiltroStatus.todos;
  String _termoBusca = '';

  int _versaoCarregamento = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _armazenamento = widget.armazenamentoService ?? ArmazenamentoService();
    _explorador = widget.exploradorService ?? ExploradorService();
    _googleAuth = widget.googleAuthService ?? GoogleAuthService();
    _googleDrive =
        widget.googleDriveService ?? GoogleDriveService(authService: _googleAuth);
    _syncService = widget.syncService ?? SyncService(authService: _googleAuth);
    _inicializarDadosInternos();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounceSync?.cancel();
    _timerSyncPeriodico?.cancel();
    _buscaController.dispose();
    if (widget.syncService == null) _syncService.dispose();
    if (widget.googleDriveService == null) _googleDrive.dispose();
    if (widget.googleAuthService == null) _googleAuth.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        mounted &&
        _googleAuth.estaConectado) {
      _sincronizarComNuvem(silencioso: true);
    }
  }

  void _iniciarSyncPeriodicoSeConectado() {
    _timerSyncPeriodico?.cancel();
    if (!_googleAuth.estaConectado) return;
    _timerSyncPeriodico = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && _googleAuth.estaConectado && !_sincronizandoAgora) {
        _sincronizarComNuvem(silencioso: true);
      }
    });
  }

  Future<bool> _diretorioLocalExisteSeguro(String caminho) async {
    if (eChaveVirtual(caminho)) return false;
    try {
      return await Directory(caminho).exists();
    } catch (_) {
      return false;
    }
  }

  Future<bool> _arquivoLocalExisteSeguro(String caminho) async {
    if (eChaveVirtual(caminho)) return false;
    try {
      return await File(caminho).exists();
    } catch (_) {
      return false;
    }
  }

  Future<void> _inicializarDadosInternos() async {
    final resultados = await Future.wait([
      _armazenamento.carregarAnotacoes(),
      _armazenamento.carregarCursos(),
      _armazenamento.carregarProgresso(),
      _armazenamento.carregarEstado(),
      _armazenamento.carregarVinculos(),
      _armazenamento.carregarTimestampsAnotacoes(),
      _armazenamento.carregarCursosDriveRemovidos(),
      _googleAuth.carregarSessao(),
    ]);

    if (!mounted) return;
    final estado = resultados[3] as EstadoApp;

    String? pastaValida;
    if (estado.ultimaPastaAberta != null) {
      if (ePastaDrive(estado.ultimaPastaAberta!)) {
        if (_googleAuth.estaConectado) {
          pastaValida = estado.ultimaPastaAberta;
        }
      } else if (await _diretorioLocalExisteSeguro(estado.ultimaPastaAberta!)) {
        pastaValida = estado.ultimaPastaAberta;
      }
    }

    String? aulaValida;
    if (estado.ultimaAulaAberta != null) {
      if (eArquivoDrive(estado.ultimaAulaAberta!)) {
        if (_googleAuth.estaConectado) {
          aulaValida = estado.ultimaAulaAberta;
        }
      } else if (await _arquivoLocalExisteSeguro(estado.ultimaAulaAberta!)) {
        aulaValida = estado.ultimaAulaAberta;
      }
    }

    if (!mounted) return;
    setState(() {
      _anotacoesGlobais = resultados[0] as Map<String, String>;
      _meusCursos = resultados[1] as Map<String, String>;
      _progressoGlobal = resultados[2] as Map<String, ProgressoArquivo>;
      _vinculosDrive = resultados[4] as Map<String, String>;
      _timestampsAnotacoes = resultados[5] as Map<String, int>;
      _cursosDriveRemovidos = resultados[6] as Map<String, int>;
      _ultimaPastaSalva = pastaValida;
      _ultimoCursoRaizSalvo = estado.ultimoCursoRaiz;
      _ultimaAulaAberta = estado.ultimaAulaAberta;
      _ultimaAulaValida = aulaValida;
      _velocidadeReproducao = estado.velocidadeReproducao;
      _velocidadeAtualizadaEmMs = estado.velocidadeAtualizadaEmMs;
      _statusSync = _googleAuth.estaConectado
          ? StatusSync.sincronizado
          : StatusSync.desconectado;
      _inicializado = true;
    });

    _atualizarEstatisticasDosCursos();
    if (pastaValida != null) {
      _atualizarEstatisticasUltimaPasta(pastaValida);
    }
    if (aulaValida != null && eArquivoDrive(aulaValida)) {
      _aquecerNomeDrive(aulaValida);
    }
    if (pastaValida != null && ePastaDrive(pastaValida)) {
      _aquecerNomeDrive(pastaValida);
    }
    if (_googleAuth.estaConectado) {
      _iniciarSyncPeriodicoSeConectado();
      _sincronizarComNuvem(silencioso: true);
    }
  }

  Future<void> _aquecerNomeDrive(String chave) async {
    if (!_googleAuth.estaConectado) return;
    try {
      final nome = await _googleDrive.obterNomeItem(chave);
      if (nome != null && mounted) {
        setState(() {});
      }
    } catch (_) {}
  }

  String _resolverNomeChave(String chave) {
    if (eChaveSync(chave)) {
      return nomeDaChaveSync(chave) ?? 'Aula sincronizada';
    }
    if (eChaveDrive(chave)) {
      return _meusCursos[chave] ??
          _googleDrive.obterNomeEmCache(chave) ??
          'Google Drive';
    }
    return ExploradorService.nomeDoCaminho(chave);
  }

  String _resolverChaveProgressoPorCaminho(String caminhoOuChave) {
    for (final item in _conteudoDaPasta) {
      if (item.chave == caminhoOuChave) {
        return item.chaveProgresso;
      }
    }
    if (!eChaveVirtual(caminhoOuChave)) {
      return ExploradorService.resolverChaveSyncLocal(
            caminhoOuChave,
            _vinculosDrive,
          ) ??
          ExploradorService.normalizarCaminho(caminhoOuChave);
    }
    return caminhoOuChave;
  }

  void _agendarSyncNuvem() {
    if (!_googleAuth.estaConectado) return;
    // Reinicia o timer periódico para não colidir logo após uma edição local
    _iniciarSyncPeriodicoSeConectado();
    _debounceSync?.cancel();
    final atraso = _playerAberto
        ? const Duration(seconds: 10)
        : const Duration(milliseconds: 800);
    _debounceSync = Timer(atraso, () {
      if (mounted && _googleAuth.estaConectado) {
        _sincronizarComNuvem(silencioso: true);
      }
    });
  }

  bool _mapasIguais<K, V>(Map<K, V> a, Map<K, V> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) || b[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }

  Future<void> _sincronizarComNuvem({bool silencioso = false}) async {
    if (!_googleAuth.estaConectado) return;
    if (_sincronizandoAgora) {
      // Nunca descarta uma alteração local feita durante um sync em andamento
      _syncPendente = true;
      return;
    }
    _sincronizandoAgora = true;
    _syncPendente = false;
    if (mounted && !silencioso) {
      setState(() => _statusSync = StatusSync.sincronizando);
    }

    try {
      final res = await _syncService.sincronizar(
        cursosLocais: _meusCursos,
        progressoLocal: _progressoGlobal,
        anotacoesLocais: _anotacoesGlobais,
        timestampsAnotacoesLocais: _timestampsAnotacoes,
        velocidadeLocal: _velocidadeReproducao,
        velocidadeLocalAtualizadaEmMs: _velocidadeAtualizadaEmMs,
        cursosDriveRemovidos: _cursosDriveRemovidos,
        pastasDriveVinculadasLocalmente: _vinculosDrive.values.toSet(),
      );

      if (!mounted || !_googleAuth.estaConectado) return;

      // Re-merge contra o estado AO VIVO em memória para nunca sobrescrever
      // cliques/edições que o usuário fez enquanto a requisição de rede estava em andamento!
      final progressoFinal = Map<String, ProgressoArquivo>.from(_progressoGlobal);
      res.progressoMesclado.forEach((k, rem) {
        final vivo = progressoFinal[k];
        if (vivo == null) {
          progressoFinal[k] = rem;
        } else {
          progressoFinal[k] = SyncService.escolherProgressoMaisRecente(vivo, rem);
        }
      });

      final anotacoesFinais = Map<String, String>.from(_anotacoesGlobais);
      final timestampsFinais = Map<String, int>.from(_timestampsAnotacoes);
      res.timestampsAnotacoes.forEach((k, tsRem) {
        final tsVivo = timestampsFinais[k] ?? 0;
        if (tsRem > tsVivo) {
          final textoRem = res.anotacoesMescladas[k];
          if (textoRem == null || textoRem.trim().isEmpty) {
            anotacoesFinais.remove(k);
          } else {
            anotacoesFinais[k] = textoRem;
          }
          timestampsFinais[k] = tsRem;
        }
      });

      final tombstonesFinais = Map<String, int>.from(_cursosDriveRemovidos);
      res.cursosDriveRemovidosMesclados.forEach((k, tsRem) {
        final tsLoc = tombstonesFinais[k] ?? 0;
        if (tsRem > tsLoc) {
          tombstonesFinais[k] = tsRem;
        }
      });

      final cursosFinais = Map<String, String>.from(_meusCursos);
      final vinculadas = _vinculosDrive.values.toSet();
      for (final v in vinculadas) {
        cursosFinais.remove(v);
      }
      for (final removido in tombstonesFinais.keys) {
        if (!vinculadas.contains(removido)) {
          cursosFinais.remove(removido);
        }
      }
      res.cursosMesclados.forEach((k, v) {
        if (ePastaDrive(k) &&
            !vinculadas.contains(k) &&
            !tombstonesFinais.containsKey(k)) {
          cursosFinais[k] = v;
        }
      });

      final houveMudanca = !_mapasIguais(_meusCursos, cursosFinais) ||
          !_mapasIguais(_progressoGlobal, progressoFinal) ||
          !_mapasIguais(_anotacoesGlobais, anotacoesFinais) ||
          !_mapasIguais(_cursosDriveRemovidos, tombstonesFinais) ||
          (_velocidadeReproducao - res.velocidadeReproducao).abs() > 0.001;

      if (houveMudanca) {
        _explorador.invalidarCacheEstatisticas();
        _googleDrive.invalidarCacheEstatisticas();
      }
      setState(() {
        _meusCursos = cursosFinais;
        _progressoGlobal = progressoFinal;
        _anotacoesGlobais = anotacoesFinais;
        _timestampsAnotacoes = timestampsFinais;
        _cursosDriveRemovidos = tombstonesFinais;
        _velocidadeReproducao = res.velocidadeReproducao;
        _velocidadeAtualizadaEmMs = res.velocidadeAtualizadaEmMs;
        _ultimoSync = res.sincronizadoEm;
        _statusSync = StatusSync.sincronizado;
      });

      if (houveMudanca) {
        await Future.wait([
          _armazenamento.salvarCursos(_meusCursos),
          _armazenamento.salvarProgresso(_progressoGlobal),
          _armazenamento.salvarAnotacoes(_anotacoesGlobais),
          _armazenamento.salvarTimestampsAnotacoes(_timestampsAnotacoes),
          _armazenamento.salvarCursosDriveRemovidos(_cursosDriveRemovidos),
          _persistirEstadoAtual(),
        ]);

        await _atualizarEstatisticasDosCursos();
        final pastaAtual = _caminhoPastaAtual;
        if (pastaAtual != null) {
          final versao = ++_versaoCarregamento;
          await _recalcularEstatisticas(pastaAtual, versao);
        } else if (_ultimaPastaSalva != null) {
          await _atualizarEstatisticasUltimaPasta(_ultimaPastaSalva!);
        }
      }

      if (!silencioso && mounted) {
        _mostrarAviso('Sincronização com a conta Google concluída!');
      }
    } catch (e) {
      debugPrint('Erro ao sincronizar com nuvem: $e');
      if (mounted) {
        setState(() => _statusSync = StatusSync.erro);
        if (!silencioso) {
          _mostrarAviso('Não foi possível sincronizar com o Google agora.');
        }
      }
    } finally {
      _sincronizandoAgora = false;
      if (_syncPendente && mounted && _googleAuth.estaConectado) {
        _syncPendente = false;
        Future.microtask(() => _sincronizarComNuvem(silencioso: true));
      }
    }
  }

  Future<void> _atualizarEstatisticasUltimaPasta(String caminhoPasta) async {
    EstatisticasProgresso stats;
    if (ePastaDrive(caminhoPasta)) {
      if (!_googleAuth.estaConectado) return;
      try {
        stats = await _googleDrive.calcularEstatisticasRecursivas(
          caminhoPasta,
          _progressoGlobal,
          chaveCursoRaiz: _ultimoCursoRaizSalvo ?? caminhoPasta,
        );
      } catch (e) {
        debugPrint('Erro ao calcular estatísticas Drive da última pasta: $e');
        return;
      }
    } else {
      stats = await _explorador.calcularEstatisticasRecursivas(
        caminhoPasta,
        _progressoGlobal,
        vinculosDrive: _vinculosDrive,
      );
    }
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
        velocidadeAtualizadaEmMs: _velocidadeAtualizadaEmMs,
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
      _trilhaDrive = [];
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
    if (ePastaDrive(pasta)) {
      if (_meusCursos.containsKey(pasta)) {
        return _meusCursos[pasta];
      }
      final nomeSub = _googleDrive.obterNomeEmCache(pasta);
      if (_ultimoCursoRaizSalvo != null &&
          _meusCursos.containsKey(_ultimoCursoRaizSalvo)) {
        final nomeRaiz = _meusCursos[_ultimoCursoRaizSalvo]!;
        return nomeSub != null ? '$nomeRaiz • $nomeSub' : nomeRaiz;
      }
      return nomeSub ?? 'Google Drive';
    }
    for (final entry in _meusCursos.entries) {
      if (eChaveDrive(entry.key)) continue;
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
      if (ePastaDrive(caminho)) {
        if (!_googleAuth.estaConectado) continue;
        try {
          novasStats[caminho] = await _googleDrive.calcularEstatisticasRecursivas(
            caminho,
            _progressoGlobal,
            chaveCursoRaiz: caminho,
          );
        } catch (e) {
          debugPrint('Erro ao calcular estatísticas do curso Drive $caminho: $e');
          final cache = _googleDrive.obterEstatisticaEmCache(caminho);
          if (cache != null) novasStats[caminho] = cache;
        }
      } else {
        novasStats[caminho] = await _explorador.calcularEstatisticasRecursivas(
          caminho,
          _progressoGlobal,
          vinculosDrive: _vinculosDrive,
        );
      }
    }
    if (!mounted) return;
    setState(() {
      _estatisticasCursos = novasStats;
    });
  }

  Future<void> _gerenciarGoogleDrive() async {
    final estavaConectado = _googleAuth.estaConectado;
    await mostrarDialogoConectarGoogleDrive(
      context,
      authService: _googleAuth,
      statusSync: _statusSync,
      ultimoSync: _ultimoSync,
      onSincronizarAgora: _googleAuth.estaConectado
          ? () => _sincronizarComNuvem(silencioso: false)
          : null,
    );
    if (!mounted) return;
    if (!_googleAuth.estaConectado) {
      _timerSyncPeriodico?.cancel();
      _googleDrive.limparTodosOsCaches();
      _syncService.limparCache();
      setState(() {
        _statusSync = StatusSync.desconectado;
        _ultimoSync = null;
      });
    } else if (!estavaConectado) {
      _iniciarSyncPeriodicoSeConectado();
      await _sincronizarComNuvem(silencioso: false);
    }
    await _atualizarEstatisticasDosCursos();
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
  // CURSOS (FAVORITOS E VÍNCULO LOCAL ↔ DRIVE)
  // =========================================================
  Future<void> _adicionarNovoCurso() async {
    OrigemItem? fonte = OrigemItem.local;
    if (widget.selecionarPasta == null) {
      fonte = await mostrarDialogoEscolherFonteCurso(
        context,
        driveConectado: _googleAuth.estaConectado,
        emailDrive: _googleAuth.sessaoAtual.emailUsuario,
      );
      if (fonte == null || !mounted) return;
    }

    if (fonte == OrigemItem.googleDrive) {
      if (!_googleAuth.estaConectado) {
        final conectou = await mostrarDialogoConectarGoogleDrive(
          context,
          authService: _googleAuth,
          statusSync: _statusSync,
          ultimoSync: _ultimoSync,
        );
        if (!conectou || !mounted) return;
      }

      final pastaDrive = await mostrarSeletorPastaGoogleDrive(
        context,
        driveService: _googleDrive,
      );
      if (pastaDrive == null || !mounted) return;

      final nomeEscolhido = await mostrarDialogoNomearCurso(
        context,
        nomeSugerido: pastaDrive.nome,
      );
      if (nomeEscolhido == null || !mounted) return;

      final removeuTombstone = _cursosDriveRemovidos.remove(pastaDrive.chave) != null;
      setState(() {
        _meusCursos[pastaDrive.chave] = nomeEscolhido;
      });
      final salvou = await _armazenamento.salvarCursos(_meusCursos);
      if (removeuTombstone) {
        await _armazenamento.salvarCursosDriveRemovidos(_cursosDriveRemovidos);
      }
      if (!salvou) {
        _mostrarAviso('Não foi possível salvar a lista de cursos.');
      }
      await _atualizarEstatisticasDosCursos();
      _agendarSyncNuvem();
      return;
    }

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

  /// Vincula um curso local (Windows) à pasta equivalente no Google Drive (Ubuntu),
  /// migrando progresso e anotações locais para chaves canônicas `sync://<driveId>/<relativo>`.
  Future<void> _vincularCursoAoDrive(String caminhoLocal) async {
    final localNorm = ExploradorService.normalizarCaminho(caminhoLocal);
    final nomeCurso = _meusCursos[localNorm] ?? ExploradorService.nomeDoCaminho(localNorm);

    if (!_googleAuth.estaConectado) {
      final conectou = await mostrarDialogoConectarGoogleDrive(
        context,
        authService: _googleAuth,
        statusSync: _statusSync,
        ultimoSync: _ultimoSync,
      );
      if (!conectou || !mounted) return;
    }

    final pastaDrive = await mostrarSeletorPastaGoogleDrive(
      context,
      driveService: _googleDrive,
      titulo: 'Vincular "$nomeCurso" ao Google Drive',
      textoConfirmar: 'Vincular esta pasta',
    );
    if (pastaDrive == null || !mounted) return;

    // Garante pull da nuvem ANTES da migração para não sobrescrever progresso remoto mais recente
    if (_googleAuth.estaConectado) {
      await _sincronizarComNuvem(silencioso: true);
      if (!mounted) return;
    }

    final novosVinculos = Map<String, String>.from(_vinculosDrive)
      ..[localNorm] = pastaDrive.chave;

    // Migra progresso local deste curso para a chave canônica sync:// sem forjar timestamp futuro
    int migradosProg = 0;
    final novoProgresso = Map<String, ProgressoArquivo>.from(_progressoGlobal);
    final chavesLocaisProgMigradas = <String>[];
    _progressoGlobal.forEach((chave, reg) {
      final syncKey = ExploradorService.resolverChaveSyncLocal(
        chave,
        {localNorm: pastaDrive.chave},
      );
      if (syncKey != null) {
        final existente = novoProgresso[syncKey];
        novoProgresso[syncKey] = existente == null
            ? reg
            : SyncService.escolherProgressoMaisRecente(reg, existente);
        chavesLocaisProgMigradas.add(chave);
        migradosProg++;
      }
    });
    for (final k in chavesLocaisProgMigradas) {
      novoProgresso.remove(k);
    }

    // Migra anotações locais deste curso para a chave canônica sync://
    final novasAnotacoes = Map<String, String>.from(_anotacoesGlobais);
    final novosTimestamps = Map<String, int>.from(_timestampsAnotacoes);
    final chavesLocaisNotaMigradas = <String>[];
    _anotacoesGlobais.forEach((chave, texto) {
      final syncKey = ExploradorService.resolverChaveSyncLocal(
        chave,
        {localNorm: pastaDrive.chave},
      );
      if (syncKey != null) {
        final tsLoc = _timestampsAnotacoes[chave] ?? 0;
        final tsSync = novosTimestamps[syncKey] ?? 0;
        if (!novasAnotacoes.containsKey(syncKey) || tsLoc >= tsSync) {
          novasAnotacoes[syncKey] = texto;
          novosTimestamps[syncKey] = tsLoc;
        }
        chavesLocaisNotaMigradas.add(chave);
      }
    });
    for (final k in chavesLocaisNotaMigradas) {
      novasAnotacoes.remove(k);
      novosTimestamps.remove(k);
    }

    _explorador.invalidarCacheEstatisticas();
    _googleDrive.invalidarCacheEstatisticas();
    setState(() {
      _vinculosDrive = novosVinculos;
      // Remove eventual atalho duplicado do Drive neste PC (o vínculo local já o representa aqui)
      _meusCursos.remove(pastaDrive.chave);
      _estatisticasCursos.remove(pastaDrive.chave);
      _progressoGlobal = novoProgresso;
      _anotacoesGlobais = novasAnotacoes;
      _timestampsAnotacoes = novosTimestamps;
    });

    await Future.wait([
      _armazenamento.salvarCursos(_meusCursos),
      _armazenamento.salvarVinculos(_vinculosDrive),
      _armazenamento.salvarProgresso(_progressoGlobal),
      _armazenamento.salvarAnotacoes(_anotacoesGlobais),
      _armazenamento.salvarTimestampsAnotacoes(_timestampsAnotacoes),
    ]);

    if (_caminhoPastaAtual != null) {
      await _carregarPasta(_caminhoPastaAtual!, salvarEstado: false);
    }
    await _atualizarEstatisticasDosCursos();
    await _sincronizarComNuvem(silencioso: true);

    _mostrarAviso(
      '"$nomeCurso" vinculado ao Google Drive ($migradosProg ${migradosProg == 1 ? 'aula sincronizada' : 'aulas sincronizadas'}).',
    );
  }

  /// Remove o vínculo Local ↔ Google Drive de um curso local (mantendo o progresso já salvo).
  Future<void> _desvincularCursoDoDrive(String caminhoLocal) async {
    final localNorm = ExploradorService.normalizarCaminho(caminhoLocal);
    if (!_vinculosDrive.containsKey(localNorm)) return;
    final nomeCurso = _meusCursos[localNorm] ?? ExploradorService.nomeDoCaminho(localNorm);

    _explorador.invalidarCacheEstatisticas();
    _googleDrive.invalidarCacheEstatisticas();
    setState(() {
      _vinculosDrive.remove(localNorm);
    });
    await _armazenamento.salvarVinculos(_vinculosDrive);
    if (_caminhoPastaAtual != null) {
      await _carregarPasta(_caminhoPastaAtual!, salvarEstado: false);
    }
    await _atualizarEstatisticasDosCursos();
    _mostrarAviso('Vínculo com Google Drive removido de "$nomeCurso".');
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

    // Bloqueia colisão com outro curso existente ou relação pai/filho ambígua
    for (final existente in _meusCursos.keys) {
      if (existente == antigaNorm || ePastaDrive(existente)) continue;
      if (ExploradorService.estaDentroDaRaiz(novaNorm, existente) ||
          ExploradorService.estaDentroDaRaiz(existente, novaNorm)) {
        _mostrarAviso(
          'A pasta escolhida conflita com o curso "${_meusCursos[existente]}". Escolha outra pasta.',
        );
        return;
      }
    }

    // 1) Remapeia cursos mantendo a ordem original
    final novosCursos = <String, String>{};
    _meusCursos.forEach((k, v) {
      if (k == antigaNorm) {
        novosCursos[novaNorm] = nomeCurso;
      } else {
        novosCursos[k] = v;
      }
    });

    // 1b) Remapeia vínculos Drive se este curso estiver vinculado
    final novosVinculos = <String, String>{};
    _vinculosDrive.forEach((k, v) {
      novosVinculos[k == antigaNorm ? novaNorm : k] = v;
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

    // 3) Remapeia anotações globais e seus timestamps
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
    final novosTimestamps = <String, int>{};
    _timestampsAnotacoes.forEach((k, v) {
      final remapeado = ExploradorService.remapearCaminho(
        k,
        raizAntiga: antigaNorm,
        raizNova: novaNorm,
      );
      novosTimestamps[remapeado ?? k] = v;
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
      _vinculosDrive = novosVinculos;
      _progressoGlobal = novoProgresso;
      _anotacoesGlobais = novasAnotacoes;
      _timestampsAnotacoes = novosTimestamps;
      _caminhoRaiz = remapOpcional(_caminhoRaiz);
      _caminhoPastaAtual = remapOpcional(_caminhoPastaAtual);
      _ultimaPastaSalva = remapOpcional(_ultimaPastaSalva);
      _ultimoCursoRaizSalvo = remapOpcional(_ultimoCursoRaizSalvo);
      _ultimaAulaAberta = remapOpcional(_ultimaAulaAberta);
      _ultimaAulaValida = remapOpcional(_ultimaAulaValida);
    });

    await Future.wait([
      _armazenamento.salvarCursos(_meusCursos),
      _armazenamento.salvarVinculos(_vinculosDrive),
      _armazenamento.salvarProgresso(_progressoGlobal),
      _armazenamento.salvarAnotacoes(_anotacoesGlobais),
      _armazenamento.salvarTimestampsAnotacoes(_timestampsAnotacoes),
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

    final vinculoAnterior = _vinculosDrive[caminho];
    final agoraMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    if (ePastaDrive(caminho)) {
      _cursosDriveRemovidos[caminho] = agoraMs;
    }

    setState(() {
      _meusCursos.remove(caminho);
      _estatisticasCursos.remove(caminho);
      if (vinculoAnterior != null) {
        _vinculosDrive.remove(caminho);
      }
    });
    final salvou = await _armazenamento.salvarCursos(_meusCursos);
    if (!salvou) {
      _mostrarAviso('Não foi possível salvar a lista de cursos.');
      return;
    }
    if (vinculoAnterior != null) {
      await _armazenamento.salvarVinculos(_vinculosDrive);
    }
    if (ePastaDrive(caminho)) {
      await _armazenamento.salvarCursosDriveRemovidos(_cursosDriveRemovidos);
      _sincronizarComNuvem(silencioso: true);
    }

    _mostrarAviso(
      'Atalho "$nomeRemovido" removido.',
      action: SnackBarAction(
        label: 'Desfazer',
        onPressed: () async {
          if (!mounted) return;
          final removeuTomb = _cursosDriveRemovidos.remove(caminho) != null;
          setState(() {
            _meusCursos[caminho] = nomeRemovido;
            if (vinculoAnterior != null) {
              _vinculosDrive[caminho] = vinculoAnterior;
            }
          });
          await _armazenamento.salvarCursos(_meusCursos);
          if (vinculoAnterior != null) {
            await _armazenamento.salvarVinculos(_vinculosDrive);
          }
          if (removeuTomb) {
            await _armazenamento.salvarCursosDriveRemovidos(_cursosDriveRemovidos);
          }
          await _atualizarEstatisticasDosCursos();
          if (ePastaDrive(caminho)) {
            _agendarSyncNuvem();
          }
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
    final chave = _resolverChaveProgressoPorCaminho(caminhoAbsoluto);
    final novoTexto = await mostrarDialogoAnotacao(
      context,
      nomeExibicao: nomeExibicao,
      textoInicial: _anotacoesGlobais[chave] ??
          _anotacoesGlobais[ExploradorService.normalizarCaminho(caminhoAbsoluto)] ??
          '',
      posicaoAtualVideo: posicaoAtualVideo,
      onPularParaTempo: onPularParaTempo,
    );
    if (novoTexto == null || !mounted) return;

    final agoraMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    setState(() {
      if (novoTexto.trim().isEmpty) {
        _anotacoesGlobais.remove(chave);
      } else {
        _anotacoesGlobais[chave] = novoTexto;
      }
      _timestampsAnotacoes[chave] = agoraMs;
    });

    final salvou = await _armazenamento.salvarAnotacoes(_anotacoesGlobais);
    await _armazenamento.salvarTimestampsAnotacoes(_timestampsAnotacoes);
    if (!salvou) {
      _mostrarAviso('Não foi possível salvar a anotação.');
    }
    if (eChaveVirtual(chave)) {
      _agendarSyncNuvem();
    }
  }

  // =========================================================
  // NAVEGAÇÃO E ESTATÍSTICAS ASSÍNCRONAS
  // =========================================================
  bool get _podeVoltar {
    if (_caminhoPastaAtual == null) return false;
    if (ePastaDrive(_caminhoPastaAtual!)) {
      return _trilhaDrive.length > 1;
    }
    if (_caminhoRaiz == null) return false;
    return ExploradorService.normalizarCaminho(_caminhoPastaAtual!) !=
        ExploradorService.normalizarCaminho(_caminhoRaiz!);
  }

  void _voltarNivel() {
    if (!_podeVoltar || _caminhoPastaAtual == null) return;
    if (ePastaDrive(_caminhoPastaAtual!)) {
      final pai = _trilhaDrive[_trilhaDrive.length - 2].caminho;
      _carregarPasta(pai);
    } else {
      final pastaPai = Directory(_caminhoPastaAtual!).parent.path;
      _carregarPasta(pastaPai);
    }
  }

  String _prefixoRelativoDriveAtual() {
    if (_trilhaDrive.length <= 1) return '';
    return _trilhaDrive.sublist(1).map((n) => n.nome).join('/');
  }

  Future<void> _abrirDiretorio() async {
    final String? caminhoEscolhido = await _escolherDiretorio(
      'Escolher Pasta Workspace',
    );
    if (caminhoEscolhido == null || !mounted) return;

    final caminhoNorm = ExploradorService.normalizarCaminho(caminhoEscolhido);
    setState(() {
      _caminhoRaiz = caminhoNorm;
      _trilhaDrive = [];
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

    if (ePastaDrive(caminhoNorm)) {
      await _carregarPastaDrive(
        caminhoNorm,
        versaoAtual: versaoAtual,
        salvarEstado: salvarEstado,
      );
      return;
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
        if (!eChaveDrive(chaveCurso) &&
            ExploradorService.estaDentroDaRaiz(caminhoNorm, chaveCurso)) {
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

    final itensLocais = carregado.entidades.map((e) {
      final norm = ExploradorService.normalizarCaminho(e.path);
      final isPasta = e is Directory;
      final syncKey = isPasta
          ? null
          : ExploradorService.resolverChaveSyncLocal(norm, _vinculosDrive);
      return ItemExplorador(
        chave: norm,
        nome: ExploradorService.nomeDoCaminho(norm),
        isPasta: isPasta,
        dataModificacao:
            carregado.datasModificacao[norm] ?? DateTime.fromMillisecondsSinceEpoch(0),
        origem: OrigemItem.local,
        chaveSync: syncKey,
      );
    }).toList();

    final ordenados = _explorador.ordenarItens(
      itensLocais,
      criterio: _criterioAtual,
      crescente: _ordemCrescente,
    );

    setState(() {
      if (_caminhoRaiz == null ||
          eChaveDrive(_caminhoRaiz!) ||
          !ExploradorService.estaDentroDaRaiz(carregado.caminhoNormalizado, _caminhoRaiz!)) {
        _caminhoRaiz = carregado.caminhoNormalizado;
      }
      _trilhaDrive = [];
      _caminhoPastaAtual = carregado.caminhoNormalizado;
      _nomePastaAtual = carregado.nomePasta;
      _ultimaPastaSalva = carregado.caminhoNormalizado;
      _ultimoCursoRaizSalvo = _caminhoRaiz;
      _conteudoDaPasta = ordenados;
      _estatisticasPastaAtual =
          _explorador.obterEstatisticaEmCache(carregado.caminhoNormalizado) ??
              EstatisticasProgresso.vazia;
    });

    if (salvarEstado) {
      _persistirEstadoAtual();
    }

    await _recalcularEstatisticas(carregado.caminhoNormalizado, versaoAtual);
  }

  Future<void> _carregarPastaDrive(
    String chavePasta, {
    required int versaoAtual,
    required bool salvarEstado,
  }) async {
    if (!_googleAuth.estaConectado) {
      if (mounted && versaoAtual == _versaoCarregamento) {
        setState(() => _carregandoPasta = false);
      }
      _mostrarAviso(
        'Conecte sua conta Google para abrir este curso.',
        action: SnackBarAction(
          label: 'Conectar',
          onPressed: _gerenciarGoogleDrive,
        ),
      );
      return;
    }

    String? nomePasta = _meusCursos[chavePasta];
    if (nomePasta == null) {
      for (final no in _trilhaDrive) {
        if (no.caminho == chavePasta) {
          nomePasta = no.nome;
          break;
        }
      }
    }
    if (nomePasta == null) {
      for (final item in _conteudoDaPasta) {
        if (item.chave == chavePasta) {
          nomePasta = item.nome;
          break;
        }
      }
    }
    nomePasta ??= _googleDrive.obterNomeEmCache(chavePasta);
    if (nomePasta == null) {
      try {
        nomePasta = await _googleDrive.obterNomeItem(chavePasta);
      } catch (_) {}
    }
    nomePasta ??= 'Google Drive';

    // Calcula trilha/raiz antes de listar para montar chaves canônicas sync://<rootId>/<relativo>
    final novaTrilha = List<NoArvore>.from(_trilhaDrive);
    final idxExistente = novaTrilha.indexWhere((n) => n.caminho == chavePasta);
    String novaRaiz = _caminhoRaiz ?? chavePasta;

    if (idxExistente >= 0) {
      novaTrilha.removeRange(idxExistente + 1, novaTrilha.length);
      novaRaiz = novaTrilha.first.caminho;
    } else if (_meusCursos.containsKey(chavePasta) ||
        novaTrilha.isEmpty ||
        !ePastaDrive(novaRaiz)) {
      novaTrilha
        ..clear()
        ..add(NoArvore(caminho: chavePasta, nome: nomePasta, nivel: 0));
      novaRaiz = chavePasta;
    } else {
      novaTrilha.add(
        NoArvore(caminho: chavePasta, nome: nomePasta, nivel: novaTrilha.length),
      );
    }

    final prefixoRel = novaTrilha.length <= 1
        ? ''
        : novaTrilha.sublist(1).map((n) => n.nome).join('/');

    List<ItemExplorador> itens;
    try {
      itens = await _googleDrive.listarPasta(
        chavePasta,
        chaveCursoRaiz: novaRaiz,
        prefixoRelativo: prefixoRel,
      );
    } catch (e) {
      debugPrint('Erro ao listar pasta do Google Drive: $e');
      if (mounted && versaoAtual == _versaoCarregamento) {
        setState(() => _carregandoPasta = false);
      }
      _mostrarAviso(
        'Não foi possível carregar a pasta do Google Drive.',
        action: SnackBarAction(
          label: 'Reconectar',
          onPressed: _gerenciarGoogleDrive,
        ),
      );
      return;
    }

    if (!mounted || versaoAtual != _versaoCarregamento) return;

    final ordenados = _explorador.ordenarItens(
      itens,
      criterio: _criterioAtual,
      crescente: _ordemCrescente,
    );

    setState(() {
      _caminhoRaiz = novaRaiz;
      _trilhaDrive = novaTrilha;
      _caminhoPastaAtual = chavePasta;
      _nomePastaAtual = nomePasta;
      _ultimaPastaSalva = chavePasta;
      _ultimoCursoRaizSalvo = novaRaiz;
      _conteudoDaPasta = ordenados;
      _estatisticasPastaAtual =
          _googleDrive.obterEstatisticaEmCache(chavePasta) ??
              EstatisticasProgresso.vazia;
    });

    if (salvarEstado) {
      _persistirEstadoAtual();
    }

    await _recalcularEstatisticas(chavePasta, versaoAtual);
  }

  Future<void> _recalcularEstatisticas(String caminhoPasta, int versao) async {
    EstatisticasProgresso stats;
    if (ePastaDrive(caminhoPasta)) {
      try {
        stats = await _googleDrive.calcularEstatisticasRecursivas(
          caminhoPasta,
          _progressoGlobal,
          chaveCursoRaiz: _caminhoRaiz ?? caminhoPasta,
          prefixoRelativo: _prefixoRelativoDriveAtual(),
        );
      } catch (e) {
        debugPrint('Erro ao calcular estatísticas Drive: $e');
        stats = _googleDrive.obterEstatisticaEmCache(caminhoPasta) ??
            EstatisticasProgresso.vazia;
      }
    } else {
      stats = await _explorador.calcularEstatisticasRecursivas(
        caminhoPasta,
        _progressoGlobal,
        vinculosDrive: _vinculosDrive,
      );
    }

    if (!mounted || versao != _versaoCarregamento) return;
    setState(() {
      _estatisticasPastaAtual = stats;
      _carregandoPasta = false;
    });
  }

  void _reordenarLista() {
    _conteudoDaPasta = _explorador.ordenarItens(
      _conteudoDaPasta,
      criterio: _criterioAtual,
      crescente: _ordemCrescente,
    );
  }

  // =========================================================
  // PROGRESSO INTERNO (ARQUIVO E MÓDULO INTEIRO)
  // =========================================================
  Future<void> _atualizarProgresso(
    String caminhoArquivo,
    ProgressoArquivo novoProgresso,
  ) async {
    final chave = _resolverChaveProgressoPorCaminho(caminhoArquivo);
    final comTs = novoProgresso.atualizadoEmMs > 0
        ? novoProgresso
        : novoProgresso.comTimestamp();
    _explorador.invalidarCacheEstatisticas();
    _googleDrive.invalidarCacheEstatisticas();

    setState(() {
      _progressoGlobal[chave] = comTs;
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
    if (eChaveVirtual(chave)) {
      _agendarSyncNuvem();
    }
  }

  Future<void> _alternarConclusaoPasta(
    String caminhoPasta,
    String nomePasta,
    bool marcarComoConcluida,
  ) async {
    List<String> arquivos;
    try {
      if (ePastaDrive(caminhoPasta)) {
        final prefixoPai = _prefixoRelativoDriveAtual();
        final prefixoFilha =
            prefixoPai.isEmpty ? nomePasta : '$prefixoPai/$nomePasta';
        arquivos = await _googleDrive.listarArquivosDeEstudoRecursivo(
          caminhoPasta,
          chaveCursoRaiz: _caminhoRaiz ?? caminhoPasta,
          prefixoRelativo: prefixoFilha,
        );
      } else {
        final locais = await _explorador.listarArquivosDeEstudoRecursivo(caminhoPasta);
        arquivos = locais
            .map(
              (c) =>
                  ExploradorService.resolverChaveSyncLocal(c, _vinculosDrive) ?? c,
            )
            .toList();
      }
    } catch (e) {
      debugPrint('Erro ao listar arquivos para concluir pasta: $e');
      _mostrarAviso('Não foi possível acessar as aulas de "$nomePasta".');
      return;
    }

    if (arquivos.isEmpty) {
      _mostrarAviso('Nenhum arquivo de estudo encontrado em "$nomePasta".');
      return;
    }

    final snapshotAnterior = <String, ProgressoArquivo?>{
      for (final arq in arquivos) arq: _progressoGlobal[arq],
    };

    final agoraMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    _explorador.invalidarCacheEstatisticas();
    _googleDrive.invalidarCacheEstatisticas();
    setState(() {
      for (final arq in arquivos) {
        _progressoGlobal[arq] = marcarComoConcluida
            ? ProgressoArquivo(
                progresso: 1.0,
                concluido: true,
                atualizadoEmMs: agoraMs,
              )
            : ProgressoArquivo(
                progresso: 0.0,
                concluido: false,
                atualizadoEmMs: agoraMs,
              );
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
    if (arquivos.any(eChaveVirtual)) {
      _agendarSyncNuvem();
    }

    _mostrarAviso(
      marcarComoConcluida
          ? '"$nomePasta" marcada como concluída (${arquivos.length} ${arquivos.length == 1 ? 'aula' : 'aulas'}).'
          : '"$nomePasta" desmarcada.',
      action: SnackBarAction(
        label: 'Desfazer',
        onPressed: () async {
          if (!mounted) return;
          _explorador.invalidarCacheEstatisticas();
          _googleDrive.invalidarCacheEstatisticas();
          final undoMs = DateTime.now().toUtc().millisecondsSinceEpoch;
          setState(() {
            snapshotAnterior.forEach((arq, anterior) {
              if (anterior == null) {
                if (eChaveVirtual(arq)) {
                  _progressoGlobal[arq] = ProgressoArquivo.zerado.comTimestamp(undoMs);
                } else {
                  _progressoGlobal.remove(arq);
                }
              } else {
                _progressoGlobal[arq] = anterior.comTimestamp(undoMs);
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
          if (arquivos.any(eChaveVirtual)) {
            _agendarSyncNuvem();
          }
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

    if (eArquivoDrive(caminhoNorm)) {
      final url = GoogleDriveService.urlVisualizacaoNavegador(caminhoNorm);
      PlataformaService.abrirUrl(url).catchError((e) {
        debugPrint('Erro ao abrir arquivo do Drive no navegador: $e');
        _mostrarAviso('Não foi possível abrir o arquivo no navegador.');
        return false;
      });
      return;
    }

    PlataformaService.abrirArquivoLocal(caminhoNorm).catchError((e) {
      debugPrint('Erro ao abrir arquivo: $e');
      _mostrarAviso(
        e is StateError
            ? e.message
            : 'Não foi possível abrir o arquivo selecionado.',
      );
      return false;
    });
  }

  Future<void> _abrirVideoNoPlayerEmbutido(String caminhoVideoNorm) async {
    final videosDaPasta = _conteudoDaPasta
        .where((item) => !item.isPasta && ExploradorService.eVideo(item.nome))
        .map((item) => item.chave)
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

    _playerAberto = true;
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerVideoScreen(
            playlistCaminhos: playlist,
            indiceInicial: indice < 0 ? 0 : indice,
            progressoInicial: _progressoGlobal,
            temAnotacao: (c) =>
                _anotacoesGlobais.containsKey(_resolverChaveProgressoPorCaminho(c)) ||
                _anotacoesGlobais.containsKey(c),
            velocidadeInicial: _velocidadeReproducao,
            onProgressoAtualizado: _atualizarProgresso,
            onVelocidadeAlterada: (vel) {
              setState(() {
                _velocidadeReproducao = vel;
                _velocidadeAtualizadaEmMs = DateTime.now().toUtc().millisecondsSinceEpoch;
              });
              _persistirEstadoAtual();
              _agendarSyncNuvem();
            },
            onAbrirAnotacao: _abrirPainelAnotacao,
            onAbrirExterno: _abrirArquivoNoSistema,
            googleDriveService: _googleDrive,
            resolverNomeArquivo: _resolverNomeChave,
            resolverChaveProgresso: _resolverChaveProgressoPorCaminho,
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
    } finally {
      _playerAberto = false;
      if (mounted && _googleAuth.estaConectado) {
        _agendarSyncNuvem();
      }
    }
  }

  void _abrirAulaPadrao(String caminhoNorm, {String? nomeArquivo}) {
    final nome = nomeArquivo ?? _resolverNomeChave(caminhoNorm);
    if (ExploradorService.eVideo(nome)) {
      _abrirVideoNoPlayerEmbutido(caminhoNorm);
    } else {
      _abrirArquivoNoSistema(caminhoNorm);
    }
  }

  /// Retorna a aula recomendada para retomar na pasta atual (última aberta pendente ou 1ª pendente).
  ({String caminho, String nomeExibicao, bool eRetomada})? _obterProximaAulaPendente() {
    final arquivosEstudo = _conteudoDaPasta.where((item) {
      return !item.isPasta && ExploradorService.eArquivoDeEstudo(item.nome);
    }).toList();
    if (arquivosEstudo.isEmpty) return null;

    if (_ultimaAulaAberta != null) {
      for (final item in arquivosEstudo) {
        if (item.chave == _ultimaAulaAberta) {
          final reg = _progressoGlobal[item.chaveProgresso] ??
              _progressoGlobal[item.chave] ??
              ProgressoArquivo.zerado;
          if (!reg.concluido) {
            return (
              caminho: item.chave,
              nomeExibicao: ExploradorService.limparExtensao(item.nome),
              eRetomada: true,
            );
          }
        }
      }
    }

    for (final item in arquivosEstudo) {
      final reg = _progressoGlobal[item.chaveProgresso] ??
          _progressoGlobal[item.chave] ??
          ProgressoArquivo.zerado;
      if (!reg.concluido) {
        return (
          caminho: item.chave,
          nomeExibicao: ExploradorService.limparExtensao(item.nome),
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
    final bool pastaAtualEDrive =
        _caminhoPastaAtual != null && ePastaDrive(_caminhoPastaAtual!);
    final arvore = pastaAtualEDrive
        ? _trilhaDrive
        : ExploradorService.construirArvore(_caminhoRaiz, _caminhoPastaAtual);
    final listaExibicao = _explorador.filtrarItens(
      _conteudoDaPasta,
      _filtroAtual,
      filtroStatus: _filtroStatus,
      termoBusca: _termoBusca,
      progressoGlobal: _progressoGlobal,
      obterEstatisticaPasta: (chavePasta) => ePastaDrive(chavePasta)
          ? _googleDrive.obterEstatisticaEmCache(chavePasta)
          : _explorador.obterEstatisticaEmCache(chavePasta),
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
                            vinculosDrive: _vinculosDrive,
                            ultimaPastaValida: _ultimaPastaSalva,
                            nomeUltimoCursoOuPasta: _nomeUltimoCursoOuPasta(),
                            estatisticasUltimaPasta: _estatisticasUltimaPasta,
                            ultimaAulaValida: _ultimaAulaValida,
                            nomeUltimaAula: _ultimaAulaValida != null
                                ? ExploradorService.limparExtensao(
                                    _resolverNomeChave(_ultimaAulaValida!),
                                  )
                                : null,
                            progressoUltimaAula: _ultimaAulaValida != null
                                ? (_progressoGlobal[_resolverChaveProgressoPorCaminho(_ultimaAulaValida!)] ??
                                    _progressoGlobal[_ultimaAulaValida!])
                                : null,
                            driveConectado: _googleAuth.estaConectado,
                            emailDrive: _googleAuth.sessaoAtual.emailUsuario,
                            statusSync: _statusSync,
                            abrindoCurso: _carregandoPasta,
                            onGerenciarGoogleDrive: _gerenciarGoogleDrive,
                            resolverNomeAnotacao: _resolverNomeChave,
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
                                vinculosDrive: _vinculosDrive,
                                arvore: arvore,
                                caminhoPastaAtual: _caminhoPastaAtual,
                                anotacoesGlobais: _anotacoesGlobais,
                                onAdicionarCurso: _adicionarNovoCurso,
                                onRemoverCurso: _removerCurso,
                                onReapontarCurso: _reapontarPastaCurso,
                                onVincularCursoDrive: _vincularCursoAoDrive,
                                onDesvincularCursoDrive: _desvincularCursoDoDrive,
                                onSelecionarPasta: _carregarPasta,
                                onAbrirAnotacao: _abrirPainelAnotacao,
                                resolverNomeAnotacao: _resolverNomeChave,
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
                                                        onPressed: _podeVoltar ? _voltarNivel : null,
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
                                                      if (_googleAuth.estaConectado) ...[
                                                        Tooltip(
                                                          message: _statusSync == StatusSync.sincronizando
                                                              ? 'Sincronizando...'
                                                              : 'Sincronizar progresso agora',
                                                          child: IconButton(
                                                            icon: _statusSync == StatusSync.sincronizando
                                                                ? const SizedBox(
                                                                    width: 15,
                                                                    height: 15,
                                                                    child: CircularProgressIndicator(
                                                                      strokeWidth: 2,
                                                                      color: Colors.blueAccent,
                                                                    ),
                                                                  )
                                                                : Icon(
                                                                    Icons.sync_rounded,
                                                                    color: _statusSync == StatusSync.erro
                                                                        ? Colors.amber
                                                                        : Colors.white70,
                                                                    size: 18,
                                                                  ),
                                                            style: IconButton.styleFrom(
                                                              backgroundColor: Colors.white.withValues(alpha: 0.06),
                                                            ),
                                                            onPressed: _statusSync == StatusSync.sincronizando
                                                                ? null
                                                                : () => _sincronizarComNuvem(silencioso: false),
                                                          ),
                                                        ),
                                                        const SizedBox(width: 8),
                                                      ],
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
                                                        final item = listaExibicao[index];
                                                        final caminhoNorm = item.chave;
                                                        final chaveProg = item.chaveProgresso;
                                                        final nomeArquivoCompleto = item.nome;
                                                        final isPasta = item.isPasta;

                                                        double progressoReal = 0.0;
                                                        bool concluidoReal = false;
                                                        ProgressoArquivo registroArquivo = ProgressoArquivo.zerado;

                                                        if (isPasta) {
                                                          final statsFilha = (item.eDoDrive
                                                                  ? _googleDrive.obterEstatisticaEmCache(caminhoNorm)
                                                                  : _explorador.obterEstatisticaEmCache(caminhoNorm)) ??
                                                              EstatisticasProgresso.vazia;
                                                          progressoReal = statsFilha.progressoMedio;
                                                          concluidoReal = statsFilha.concluido;
                                                        } else {
                                                          registroArquivo =
                                                              _progressoGlobal[chaveProg] ??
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
                                                          eDoDrive: item.eDoDrive,
                                                          progresso: progressoReal,
                                                          concluido: concluidoReal,
                                                          temAnotacao:
                                                              _anotacoesGlobais.containsKey(chaveProg) ||
                                                                  _anotacoesGlobais.containsKey(caminhoNorm),
                                                          onTap: isPasta
                                                              ? () => _carregarPasta(caminhoNorm)
                                                              : () => _abrirAulaPadrao(
                                                                    caminhoNorm,
                                                                    nomeArquivo: nomeArquivoCompleto,
                                                                  ),
                                                          onAbrirExterno: (!isPasta &&
                                                                  ExploradorService.eVideo(nomeArquivoCompleto))
                                                              ? () => _abrirArquivoNoSistema(caminhoNorm)
                                                              : null,
                                                          onEditProgresso: isPasta
                                                              ? null
                                                              : () => _abrirPainelProgresso(
                                                                    chaveProg,
                                                                    nomeArquivoCompleto,
                                                                    registroArquivo,
                                                                  ),
                                                          onToggleConcluido: isPasta
                                                              ? null
                                                              : () => _atualizarProgresso(
                                                                    chaveProg,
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
                                                                    chaveProg,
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
