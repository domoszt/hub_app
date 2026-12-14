import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

/// Barra de janela integrada e discreta (substitui a barra nativa do Windows).
/// Permite arrastar a janela, dar duplo clique para maximizar/restaurar
/// e oferece botões minimalistas de minimizar, maximizar e fechar.
class BarraJanelaHub extends StatefulWidget {
  final Color corFundo;
  final double? larguraFaixaEsquerda;
  final Color? corFaixaEsquerda;

  const BarraJanelaHub({
    super.key,
    this.corFundo = const Color(0xFF18181B),
    this.larguraFaixaEsquerda,
    this.corFaixaEsquerda,
  });

  @override
  State<BarraJanelaHub> createState() => _BarraJanelaHubState();
}

class _BarraJanelaHubState extends State<BarraJanelaHub> with WindowListener {
  bool _maximizado = false;

  @override
  void initState() {
    super.initState();
    try {
      windowManager.addListener(this);
      _sincronizarEstadoMaximizado();
    } catch (_) {
      // Ignora em ambiente de testes sem plugin nativo
    }
  }

  @override
  void dispose() {
    try {
      windowManager.removeListener(this);
    } catch (_) {}
    super.dispose();
  }

  Future<void> _sincronizarEstadoMaximizado() async {
    try {
      final isMax = await windowManager.isMaximized();
      if (mounted && isMax != _maximizado) {
        setState(() => _maximizado = isMax);
      }
    } catch (_) {}
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => _maximizado = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _maximizado = false);
  }

  Future<void> _alternarMaximizar() async {
    try {
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
      } else {
        await windowManager.maximize();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 32,
      child: Row(
        children: [
          if (widget.larguraFaixaEsquerda != null && widget.corFaixaEsquerda != null)
            SizedBox(
              width: widget.larguraFaixaEsquerda,
              height: 32,
              child: DragToMoveArea(
                child: ColoredBox(color: widget.corFaixaEsquerda!),
              ),
            ),
          Expanded(
            child: ColoredBox(
              color: widget.corFundo,
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onDoubleTap: _alternarMaximizar,
                      child: const DragToMoveArea(
                        child: SizedBox.expand(),
                      ),
                    ),
                  ),
                  _BotaoJanela(
                    icone: Icons.remove_rounded,
                    tooltip: 'Minimizar',
                    onTap: () async {
                      try {
                        await windowManager.minimize();
                      } catch (_) {}
                    },
                  ),
                  _BotaoJanela(
                    icone: _maximizado
                        ? Icons.filter_none_rounded
                        : Icons.crop_square_rounded,
                    tamanhoIcone: _maximizado ? 13 : 15,
                    tooltip: _maximizado ? 'Restaurar' : 'Maximizar',
                    onTap: _alternarMaximizar,
                  ),
                  _BotaoJanela(
                    icone: Icons.close_rounded,
                    tooltip: 'Fechar',
                    hoverColor: const Color(0xFFC42B1C),
                    onTap: () async {
                      try {
                        await windowManager.close();
                      } catch (_) {}
                    },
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

class _BotaoJanela extends StatefulWidget {
  final IconData icone;
  final double tamanhoIcone;
  final String tooltip;
  final Color? hoverColor;
  final VoidCallback onTap;

  const _BotaoJanela({
    required this.icone,
    this.tamanhoIcone = 16,
    required this.tooltip,
    this.hoverColor,
    required this.onTap,
  });

  @override
  State<_BotaoJanela> createState() => _BotaoJanelaState();
}

class _BotaoJanelaState extends State<_BotaoJanela> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final bgColor = _hover
        ? (widget.hoverColor ?? Colors.white.withValues(alpha: 0.08))
        : Colors.transparent;

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: 44,
            height: 32,
            color: bgColor,
            alignment: Alignment.center,
            child: Icon(
              widget.icone,
              size: widget.tamanhoIcone,
              color: _hover ? Colors.white : Colors.white60,
            ),
          ),
        ),
      ),
    );
  }
}
