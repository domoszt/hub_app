import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

import '../../models/item_explorador.dart';
import '../../models/progresso_arquivo.dart';
import '../../services/explorador_service.dart';
import '../../services/google_drive_service.dart';

/// Tela do Player Embutido Híbrido do HUB App (`media_kit` / `libmpv`).
/// Layout estilo YouTube: vídeo ocupa 100% da tela de ponta a ponta e os
/// controles flutuam por cima com auto-ocultação quando o mouse fica parado.
class PlayerVideoScreen extends StatefulWidget {
  final List<String> playlistCaminhos;
  final int indiceInicial;
  final Map<String, ProgressoArquivo> progressoInicial;
  final bool Function(String caminho) temAnotacao;
  final double velocidadeInicial;
  final Future<void> Function(String caminho, ProgressoArquivo progresso) onProgressoAtualizado;
  final ValueChanged<double> onVelocidadeAlterada;
  final Future<void> Function(
    String caminho,
    String nomeArquivo, {
    Duration? posicaoAtualVideo,
    ValueChanged<Duration>? onPularParaTempo,
  }) onAbrirAnotacao;
  final ValueChanged<String> onAbrirExterno;
  final ValueChanged<String> onAulaTrocada;
  final GoogleDriveService? googleDriveService;
  final String Function(String chave)? resolverNomeArquivo;
  final String Function(String chave)? resolverChaveProgresso;

  const PlayerVideoScreen({
    super.key,
    required this.playlistCaminhos,
    required this.indiceInicial,
    required this.progressoInicial,
    required this.temAnotacao,
    required this.velocidadeInicial,
    required this.onProgressoAtualizado,
    required this.onVelocidadeAlterada,
    required this.onAbrirAnotacao,
    required this.onAbrirExterno,
    required this.onAulaTrocada,
    this.googleDriveService,
    this.resolverNomeArquivo,
    this.resolverChaveProgresso,
  });

  @override
  State<PlayerVideoScreen> createState() => _PlayerVideoScreenState();
}

class _PlayerVideoScreenState extends State<PlayerVideoScreen> with WindowListener {
  static const List<double> _velocidades = [0.5, 1.0, 1.25, 1.5, 1.75, 2.0];

  late final Player _player;
  late final VideoController _videoController;
  late final FocusNode _focusNode;

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  late int _indiceAtual;
  late double _velocidadeAtual;
  late Map<String, ProgressoArquivo> _progressoLocal;

  Duration _posicao = Duration.zero;
  Duration _duracao = Duration.zero;
  double? _valorArrasteSlider;
  bool _reproduzindo = false;
  bool _carregandoVideo = true;
  String? _erroReproducao;
  double _volume = 100.0;
  double _volumeAntesMudo = 100.0;
  bool _modoCinema = false;

  bool _controlesVisiveis = true;
  bool _mouseSobreControles = false;
  Timer? _timerOcultarControles;

  int? _seekPendenteSegundos;
  int _versaoCarregamento = 0;
  bool _jaTentouRefreshDrive = false;
  DateTime _ultimoSalvamento = DateTime.fromMillisecondsSinceEpoch(0);
  bool _salvandoNoFechamento = false;

  bool get _playlistVazia => widget.playlistCaminhos.isEmpty;
  String get _caminhoAtual => _playlistVazia ? '' : widget.playlistCaminhos[_indiceAtual];
  String get _chaveProgressoAtual =>
      _playlistVazia ? '' : (widget.resolverChaveProgresso?.call(_caminhoAtual) ?? _caminhoAtual);
  bool get _eVideoDrive => !_playlistVazia && eArquivoDrive(_caminhoAtual);
  String get _nomeArquivoAtual {
    if (_playlistVazia) return 'Sem vídeo';
    if (widget.resolverNomeArquivo != null) {
      return widget.resolverNomeArquivo!(_caminhoAtual);
    }
    if (_eVideoDrive) {
      return widget.googleDriveService?.obterNomeEmCache(_caminhoAtual) ??
          'Vídeo do Google Drive';
    }
    return ExploradorService.nomeDoCaminho(_caminhoAtual);
  }
  String get _tituloAtual => ExploradorService.limparExtensao(_nomeArquivoAtual);
  bool get _temAnterior => !_playlistVazia && _indiceAtual > 0;
  bool get _temProxima => !_playlistVazia && _indiceAtual < widget.playlistCaminhos.length - 1;

  @override
  void initState() {
    super.initState();
    _indiceAtual = _playlistVazia
        ? 0
        : widget.indiceInicial.clamp(0, widget.playlistCaminhos.length - 1);
    _velocidadeAtual = widget.velocidadeInicial;
    _progressoLocal = Map<String, ProgressoArquivo>.from(widget.progressoInicial);
    _focusNode = FocusNode();
    windowManager.addListener(this);

    _player = Player(
      configuration: const PlayerConfiguration(
        logLevel: MPVLogLevel.warn,
      ),
    );
    _videoController = VideoController(
      _player,
      configuration: Platform.isWindows
          ? const VideoControllerConfiguration(
              enableHardwareAcceleration: false,
              hwdec: 'no',
            )
          : const VideoControllerConfiguration(),
    );

    if (_playlistVazia) {
      _carregandoVideo = false;
      _erroReproducao = 'Nenhum vídeo disponível na playlist.';
      return;
    }

    _subscriptions.addAll([
      _player.stream.playing.listen((playing) {
        if (!mounted) return;
        final pausou = _reproduzindo && !playing;
        setState(() {
          _reproduzindo = playing;
          if (!playing) _controlesVisiveis = true;
        });
        if (playing) {
          _agendarOcultacaoControles();
        } else {
          _timerOcultarControles?.cancel();
        }
        if (pausou) {
          _registrarProgressoAtual(forcar: true);
        }
      }),
      _player.stream.buffering.listen((buffering) {
        if (!mounted) return;
        setState(() => _carregandoVideo = buffering);
      }),
      _player.stream.duration.listen((duracao) {
        if (!mounted) return;
        setState(() {
          _duracao = duracao;
          if (duracao.inSeconds > 0) {
            _carregandoVideo = false;
            _erroReproducao = null;
          }
        });
        if (_seekPendenteSegundos != null && duracao.inSeconds > 0) {
          final alvo = _seekPendenteSegundos!.clamp(0, duracao.inSeconds);
          _seekPendenteSegundos = null;
          _player.seek(Duration(seconds: alvo));
        }
      }),
      _player.stream.position.listen((posicao) {
        if (!mounted) return;
        setState(() => _posicao = posicao);
        _registrarProgressoAtual(forcar: false);
      }),
      _player.stream.volume.listen((vol) {
        if (!mounted) return;
        setState(() => _volume = vol);
      }),
      _player.stream.completed.listen((completed) {
        if (completed && mounted) {
          _registrarProgressoAtual(forcar: true, forcarConcluido: true);
        }
      }),
      _player.stream.error.listen((erro) {
        debugPrint('Erro media_kit/libmpv: $erro');
        if (!mounted) return;
        if (_eVideoDrive && !_jaTentouRefreshDrive && widget.googleDriveService != null) {
          _jaTentouRefreshDrive = true;
          final posAtual = _posicao.inSeconds;
          unawaited(
            _carregarIndice(
              _indiceAtual,
              forcarNovoTokenDrive: true,
              posicaoInicialForcada: posAtual > 0 ? posAtual : null,
            ),
          );
          return;
        }
        setState(() {
          _carregandoVideo = false;
          _erroReproducao = erro;
          _controlesVisiveis = true;
        });
      }),
      _player.stream.log.listen((log) {
        if (log.level == 'error' || log.level == 'fatal') {
          debugPrint('[mpv:${log.prefix}] ${log.text}');
        }
      }),
    ]);

    _inicializarECarregar();
  }

  void _mostrarControlesTemporariamente() {
    if (!_controlesVisiveis && mounted) {
      setState(() => _controlesVisiveis = true);
    }
    _agendarOcultacaoControles();
  }

  void _agendarOcultacaoControles() {
    _timerOcultarControles?.cancel();
    if (!_reproduzindo || _mouseSobreControles || _erroReproducao != null) return;
    _timerOcultarControles = Timer(const Duration(milliseconds: 2500), () {
      if (mounted && _reproduzindo && !_mouseSobreControles && _erroReproducao == null) {
        setState(() => _controlesVisiveis = false);
      }
    });
  }

  Future<void> _inicializarECarregar() async {
    try {
      await _videoController.platform.future.timeout(const Duration(seconds: 8));
    } catch (e) {
      debugPrint('Falha ao inicializar VideoController: $e');
      if (mounted) {
        setState(() {
          _carregandoVideo = false;
          _erroReproducao = 'Não foi possível inicializar a superfície de vídeo ($e).';
        });
      }
      return;
    }

    if (!mounted) return;
    await _carregarIndice(_indiceAtual);
  }

  @override
  void onWindowEnterFullScreen() {
    if (mounted && !_modoCinema) {
      setState(() => _modoCinema = true);
    }
  }

  @override
  void onWindowLeaveFullScreen() {
    if (mounted && _modoCinema) {
      setState(() => _modoCinema = false);
    }
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    _timerOcultarControles?.cancel();
    if (_modoCinema) {
      windowManager.setFullScreen(false).catchError((_) {});
    }
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _focusNode.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _definirTelaCheia(bool ativar) async {
    if (_modoCinema == ativar) return;
    setState(() => _modoCinema = ativar);
    _mostrarControlesTemporariamente();
    try {
      await windowManager.setFullScreen(ativar);
    } catch (_) {}
  }

  Future<void> _carregarIndice(
    int novoIndice, {
    bool forcarNovoTokenDrive = false,
    int? posicaoInicialForcada,
  }) async {
    if (_playlistVazia || novoIndice < 0 || novoIndice >= widget.playlistCaminhos.length) return;

    final versao = ++_versaoCarregamento;
    if (!forcarNovoTokenDrive) {
      _jaTentouRefreshDrive = false;
    }

    final caminho = widget.playlistCaminhos[novoIndice];
    final chaveProg = widget.resolverChaveProgresso?.call(caminho) ?? caminho;
    final salvo = _progressoLocal[chaveProg] ??
        _progressoLocal[caminho] ??
        ProgressoArquivo.zerado;

    setState(() {
      _indiceAtual = novoIndice;
      _posicao = Duration.zero;
      _duracao = Duration.zero;
      _valorArrasteSlider = null;
      _carregandoVideo = true;
      _erroReproducao = null;
      _controlesVisiveis = true;
      _seekPendenteSegundos = posicaoInicialForcada ??
          ((!salvo.concluido && salvo.posicaoSegundos > 0) ? salvo.posicaoSegundos : null);
    });

    try {
      await _player.stop();
    } catch (_) {}
    if (!mounted || versao != _versaoCarregamento) return;

    Media mediaParaAbrir;
    if (eArquivoDrive(caminho)) {
      final drive = widget.googleDriveService;
      if (drive == null) {
        if (mounted && versao == _versaoCarregamento) {
          setState(() {
            _carregandoVideo = false;
            _erroReproducao = 'Serviço do Google Drive indisponível para streaming.';
          });
        }
        return;
      }
      try {
        final streaming = await drive.obterMidiaStreaming(
          caminho,
          forcarNovoToken: forcarNovoTokenDrive,
        );
        if (!mounted || versao != _versaoCarregamento) return;
        mediaParaAbrir = Media(streaming.url, httpHeaders: streaming.headers);
      } catch (e) {
        debugPrint('Erro ao obter URL de streaming do Drive: $e');
        if (mounted && versao == _versaoCarregamento) {
          setState(() {
            _carregandoVideo = false;
            _erroReproducao =
                'Não foi possível iniciar o streaming do Google Drive.\nVerifique sua conexão ou reconecte sua conta.';
          });
        }
        return;
      }
    } else {
      final existe = await File(caminho).exists();
      if (!mounted || versao != _versaoCarregamento) return;
      if (!existe) {
        setState(() {
          _carregandoVideo = false;
          _erroReproducao = 'Arquivo não encontrado no disco:\n$caminho';
        });
        return;
      }
      mediaParaAbrir = Media(caminho);
    }

    widget.onAulaTrocada(caminho);
    try {
      await _player.open(mediaParaAbrir, play: true);
      if (!mounted || versao != _versaoCarregamento) return;
      await _player.setRate(_velocidadeAtual);
    } catch (e) {
      debugPrint('Erro ao abrir mídia: $e');
      if (mounted && versao == _versaoCarregamento) {
        setState(() {
          _carregandoVideo = false;
          _erroReproducao = 'Erro ao abrir vídeo: $e';
        });
      }
    }
  }

  void _registrarProgressoAtual({
    required bool forcar,
    bool forcarConcluido = false,
  }) {
    if (_playlistVazia) return;
    // Nunca sobrescreve progresso salvo enquanto o seek inicial de retomada ainda não executou
    if (_seekPendenteSegundos != null && !forcarConcluido) return;

    final durSeg = _duracao.inSeconds;
    if (durSeg <= 0 && !forcarConcluido) return;

    final agora = DateTime.now();
    if (!forcar && agora.difference(_ultimoSalvamento).inSeconds < 3) {
      return;
    }
    _ultimoSalvamento = agora;

    final chaveProg = _chaveProgressoAtual;
    final atual = _progressoLocal[chaveProg];

    ProgressoArquivo novo;
    if (forcarConcluido && durSeg <= 0) {
      novo = const ProgressoArquivo(progresso: 1.0, concluido: true);
    } else {
      final posSeg = forcarConcluido ? durSeg : _posicao.inSeconds;
      final calculado = ProgressoArquivo.aPartirDaReproducao(
        posicaoSegundos: posSeg,
        duracaoSegundos: durSeg,
      );
      // Reassistir uma aula já concluída nunca rebaixa seu status de 100% concluído
      if (atual != null && atual.concluido && !calculado.concluido) {
        novo = ProgressoArquivo(
          progresso: 1.0,
          concluido: true,
          posicaoSegundos: calculado.posicaoSegundos,
          duracaoSegundos: calculado.duracaoSegundos,
        );
      } else {
        novo = calculado;
      }
    }

    if (atual == novo) return;

    final comTs = novo.comTimestamp();
    _progressoLocal[chaveProg] = comTs;
    widget.onProgressoAtualizado(chaveProg, comTs);
  }

  Future<void> _trocarParaIndice(int novoIndice) async {
    _registrarProgressoAtual(forcar: true);
    await _carregarIndice(novoIndice);
  }

  Future<void> _pularSegundos(int delta) async {
    _mostrarControlesTemporariamente();
    if (_duracao.inSeconds <= 0) return;
    final alvo = (_posicao.inSeconds + delta).clamp(0, _duracao.inSeconds);
    await _player.seek(Duration(seconds: alvo));
  }

  Future<void> _alternarMudo() async {
    _mostrarControlesTemporariamente();
    if (_volume > 0) {
      _volumeAntesMudo = _volume;
      await _player.setVolume(0);
    } else {
      await _player.setVolume(_volumeAntesMudo > 0 ? _volumeAntesMudo : 100);
    }
  }

  Future<void> _alterarVelocidade(double velocidade) async {
    setState(() => _velocidadeAtual = velocidade);
    await _player.setRate(velocidade);
    widget.onVelocidadeAlterada(velocidade);
    _agendarOcultacaoControles();
  }

  Future<void> _sairDoPlayer() async {
    if (_salvandoNoFechamento) return;
    _salvandoNoFechamento = true;
    _registrarProgressoAtual(forcar: true);
    await _player.pause();
    if (_modoCinema) {
      await _definirTelaCheia(false);
    }
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _abrirNoExterno() async {
    _registrarProgressoAtual(forcar: true);
    await _player.pause();
    widget.onAbrirExterno(_caminhoAtual);
  }

  Widget _buildTopoOverlay(ProgressoArquivo registroAtual, bool temNota) {
    final conteudoTopo = Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
      child: Row(
        children: [
          Tooltip(
            message: 'Voltar para a lista (Esc)',
            child: TextButton.icon(
              onPressed: _sairDoPlayer,
              icon: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 18),
              label: Text(
                'Voltar',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: TextButton.styleFrom(
                backgroundColor: Colors.black.withValues(alpha: 0.48),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _tituloAtual,
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  _playlistVazia
                      ? 'Playlist vazia'
                      : 'Aula ${_indiceAtual + 1} de ${widget.playlistCaminhos.length}',
                  style: GoogleFonts.inter(
                    color: Colors.white70,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (registroAtual.concluido) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.green.withValues(alpha: 0.5)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.check_circle, color: Colors.green, size: 15),
                  const SizedBox(width: 6),
                  Text(
                    'Concluída',
                    style: GoogleFonts.inter(
                      color: Colors.green,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
          ],
          if (!_playlistVazia) ...[
            OutlinedButton.icon(
              onPressed: () async {
                _timerOcultarControles?.cancel();
                await widget.onAbrirAnotacao(
                  _chaveProgressoAtual,
                  _nomeArquivoAtual,
                  posicaoAtualVideo: _posicao,
                  onPularParaTempo: (tempo) {
                    final alvo = _duracao.inSeconds > 0
                        ? Duration(seconds: tempo.inSeconds.clamp(0, _duracao.inSeconds))
                        : tempo;
                    _player.seek(alvo);
                  },
                );
                if (mounted) {
                  setState(() {});
                  _focusNode.requestFocus();
                  _agendarOcultacaoControles();
                }
              },
              icon: Icon(
                temNota ? Icons.note_alt_rounded : Icons.note_add_outlined,
                size: 16,
                color: temNota ? Colors.amber : Colors.white,
              ),
              label: Text(
                temNota ? 'Anotação' : 'Anotar',
                style: TextStyle(color: temNota ? Colors.amber : Colors.white),
              ),
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.black.withValues(alpha: 0.35),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.22)),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: _eVideoDrive
                  ? 'Abrir no navegador (Google Drive)'
                  : 'Abrir no player externo',
              child: OutlinedButton.icon(
                onPressed: _abrirNoExterno,
                icon: const Icon(Icons.open_in_new_rounded, size: 15, color: Colors.white),
                label: Text(
                  _eVideoDrive ? 'Abrir no navegador' : 'Player externo',
                  style: const TextStyle(color: Colors.white, fontSize: 12.5),
                ),
                style: OutlinedButton.styleFrom(
                  backgroundColor: Colors.black.withValues(alpha: 0.35),
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.22)),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    return Focus(
      canRequestFocus: false,
      descendantsAreFocusable: false,
      child: MouseRegion(
        onEnter: (_) {
          _mouseSobreControles = true;
          _timerOcultarControles?.cancel();
        },
        onExit: (_) {
          _mouseSobreControles = false;
          _agendarOcultacaoControles();
        },
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.82),
                Colors.black.withValues(alpha: 0.45),
                Colors.transparent,
              ],
            ),
          ),
          child: _modoCinema ? conteudoTopo : DragToMoveArea(child: conteudoTopo),
        ),
      ),
    );
  }

  Widget _buildControlesInferioresOverlay(double sliderVal, double sliderMax) {
    final podeBuscar = _duracao.inSeconds > 0;
    final valorExibido = (_valorArrasteSlider ?? sliderVal).clamp(0.0, sliderMax);
    final posicaoExibida = _valorArrasteSlider != null
        ? Duration(seconds: _valorArrasteSlider!.round())
        : _posicao;

    return Focus(
      canRequestFocus: false,
      descendantsAreFocusable: false,
      child: MouseRegion(
        onEnter: (_) {
          _mouseSobreControles = true;
          _timerOcultarControles?.cancel();
        },
        onExit: (_) {
          _mouseSobreControles = false;
          _agendarOcultacaoControles();
        },
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [
                Colors.black.withValues(alpha: 0.88),
                Colors.black.withValues(alpha: 0.50),
                Colors.transparent,
              ],
            ),
          ),
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 60,
                    child: Text(
                      formatarDuracao(posicaoExibida),
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                      ),
                      child: Slider(
                        value: valorExibido,
                        min: 0.0,
                        max: sliderMax,
                        activeColor: Colors.blueAccent,
                        inactiveColor: Colors.white24,
                        onChanged: podeBuscar
                            ? (valor) {
                                _mostrarControlesTemporariamente();
                                setState(() => _valorArrasteSlider = valor);
                              }
                            : null,
                        onChangeEnd: podeBuscar
                            ? (valor) {
                                setState(() => _valorArrasteSlider = null);
                                _player.seek(Duration(seconds: valor.round()));
                                _focusNode.requestFocus();
                              }
                            : null,
                      ),
                    ),
                  ),
                SizedBox(
                  width: 60,
                  child: Text(
                    formatarDuracao(_duracao),
                    textAlign: TextAlign.right,
                    style: GoogleFonts.inter(
                      color: Colors.white70,
                      fontSize: 12,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.skip_previous_rounded),
                  color: _temAnterior ? Colors.white : Colors.white30,
                  tooltip: 'Aula anterior',
                  onPressed: _temAnterior ? () => _trocarParaIndice(_indiceAtual - 1) : null,
                ),
                IconButton(
                  icon: const Icon(Icons.replay_10_rounded),
                  color: Colors.white,
                  tooltip: 'Voltar 10s (←)',
                  onPressed: () => _pularSegundos(-10),
                ),
                IconButton(
                  icon: Icon(
                    _reproduzindo
                        ? Icons.pause_circle_filled_rounded
                        : Icons.play_circle_filled_rounded,
                    size: 36,
                  ),
                  color: Colors.blueAccent,
                  tooltip: _reproduzindo ? 'Pausar (Espaço)' : 'Reproduzir (Espaço)',
                  onPressed: () => _player.playOrPause(),
                ),
                IconButton(
                  icon: const Icon(Icons.forward_10_rounded),
                  color: Colors.white,
                  tooltip: 'Avançar 10s (→)',
                  onPressed: () => _pularSegundos(10),
                ),
                IconButton(
                  icon: const Icon(Icons.skip_next_rounded),
                  color: _temProxima ? Colors.white : Colors.white30,
                  tooltip: 'Próxima aula',
                  onPressed: _temProxima ? () => _trocarParaIndice(_indiceAtual + 1) : null,
                ),
                const SizedBox(width: 16),
                IconButton(
                  icon: Icon(
                    _volume <= 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                    size: 20,
                  ),
                  color: Colors.white,
                  tooltip: 'Mudo (M)',
                  onPressed: _alternarMudo,
                ),
                SizedBox(
                  width: 100,
                  child: Slider(
                    value: _volume.clamp(0.0, 100.0),
                    min: 0,
                    max: 100,
                    activeColor: Colors.white,
                    inactiveColor: Colors.white24,
                    onChanged: (v) => _player.setVolume(v),
                  ),
                ),
                const Spacer(),
                PopupMenuButton<double>(
                  tooltip: 'Velocidade de reprodução',
                  color: const Color(0xFF27272A),
                  onSelected: _alterarVelocidade,
                  itemBuilder: (context) => _velocidades.map((v) {
                    final selecionada = (v - _velocidadeAtual).abs() < 0.01;
                    return PopupMenuItem<double>(
                      value: v,
                      child: Text(
                        '${v}x',
                        style: TextStyle(
                          color: selecionada ? Colors.blueAccent : Colors.white,
                          fontWeight: selecionada ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    );
                  }).toList(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '${_velocidadeAtual}x',
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                  IconButton(
                    icon: Icon(
                      _modoCinema ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                    ),
                    color: Colors.white,
                    tooltip: _modoCinema ? 'Sair da tela cheia (F)' : 'Tela cheia (F)',
                    onPressed: () => _definirTelaCheia(!_modoCinema),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final registroAtual = _progressoLocal[_chaveProgressoAtual] ??
        _progressoLocal[_caminhoAtual] ??
        ProgressoArquivo.zerado;
    final sliderMax = _duracao.inSeconds > 0 ? _duracao.inSeconds.toDouble() : 1.0;
    final sliderVal = _posicao.inSeconds.toDouble().clamp(0.0, sliderMax);
    final temNota = widget.temAnotacao(_chaveProgressoAtual);
    final mostrarOverlay = _controlesVisiveis || !_reproduzindo || _erroReproducao != null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _sairDoPlayer();
        }
      },
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.space): () {
            _mostrarControlesTemporariamente();
            _player.playOrPause();
          },
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _pularSegundos(-10),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => _pularSegundos(10),
          const SingleActivator(LogicalKeyboardKey.keyM): _alternarMudo,
          const SingleActivator(LogicalKeyboardKey.keyF): () => _definirTelaCheia(!_modoCinema),
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (_modoCinema) {
              _definirTelaCheia(false);
            } else {
              _sairDoPlayer();
            }
          },
        },
        child: Focus(
          focusNode: _focusNode,
          autofocus: true,
          child: Scaffold(
            backgroundColor: Colors.black,
            body: MouseRegion(
              cursor: (!mostrarOverlay && _modoCinema)
                  ? SystemMouseCursors.none
                  : SystemMouseCursors.basic,
              onHover: (_) => _mostrarControlesTemporariamente(),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Vídeo 100% de ponta a ponta (sem barra fixa roubando altura)
                  Positioned.fill(
                    child: GestureDetector(
                      onTap: () {
                        _mostrarControlesTemporariamente();
                        _player.playOrPause();
                      },
                      onDoubleTap: () => _definirTelaCheia(!_modoCinema),
                      child: SizedBox.expand(
                        child: Video(
                          controller: _videoController,
                          controls: NoVideoControls,
                          fill: Colors.black,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),

                  if (_carregandoVideo && _erroReproducao == null)
                    const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(color: Colors.blueAccent),
                          SizedBox(height: 14),
                          Text(
                            'Carregando vídeo...',
                            style: TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                        ],
                      ),
                    ),

                  if (_erroReproducao != null)
                    Center(
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 480),
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: const Color(0xFF27272A),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4)),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 40),
                            const SizedBox(height: 12),
                            Text(
                              'Não foi possível reproduzir este vídeo',
                              style: GoogleFonts.inter(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _erroReproducao!,
                              style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 20),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              alignment: WrapAlignment.center,
                              children: [
                                ElevatedButton.icon(
                                  onPressed: () => _carregarIndice(_indiceAtual),
                                  icon: const Icon(Icons.refresh_rounded, size: 16),
                                  label: const Text('Tentar novamente'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.blueAccent,
                                    foregroundColor: Colors.white,
                                  ),
                                ),
                                if (!_playlistVazia)
                                  OutlinedButton.icon(
                                    onPressed: _abrirNoExterno,
                                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                                    label: Text(
                                      _eVideoDrive
                                          ? 'Abrir no navegador'
                                          : 'Abrir no player externo',
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.white70,
                                      side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),

                  // Cabeçalho flutuante (auto-oculta com o mouse parado)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      ignoring: !mostrarOverlay,
                      child: AnimatedOpacity(
                        opacity: mostrarOverlay ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 220),
                        child: _buildTopoOverlay(registroAtual, temNota),
                      ),
                    ),
                  ),

                  // Controles inferiores flutuantes (auto-oculta com o mouse parado)
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      ignoring: !mostrarOverlay,
                      child: AnimatedOpacity(
                        opacity: mostrarOverlay ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 220),
                        child: _buildControlesInferioresOverlay(sliderVal, sliderMax),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
