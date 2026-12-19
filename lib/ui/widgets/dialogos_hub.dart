import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/progresso_arquivo.dart';
import '../../services/explorador_service.dart';

/// Exibe o diálogo para nomear um novo atalho de curso.
/// Retorna o nome escolhido ou `null` se cancelado.
Future<String?> mostrarDialogoNomearCurso(
  BuildContext context, {
  required String nomeSugerido,
}) async {
  final controller = TextEditingController(text: nomeSugerido);
  try {
    return await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: Theme.of(context).colorScheme.surface,
          title: const Text('Nomear Curso'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(
              labelText: 'Ex: TJCE - GranCursos',
              border: OutlineInputBorder(),
            ),
            autofocus: true,
            onSubmitted: (_) {
              final nome = controller.text.trim().isEmpty
                  ? nomeSugerido
                  : controller.text.trim();
              Navigator.pop(context, nome);
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.blueAccent),
              onPressed: () {
                final nome = controller.text.trim().isEmpty
                    ? nomeSugerido
                    : controller.text.trim();
                Navigator.pop(context, nome);
              },
              child: const Text('Salvar Atalho', style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  } finally {
    controller.dispose();
  }
}

/// Exibe o diálogo para criar ou editar a anotação de um arquivo.
/// Quando aberto a partir do player, permite inserir a minutagem atual (`[mm:ss]`)
/// e clicar em qualquer minutagem salva para pular o vídeo para aquele segundo.
/// Retorna o texto salvo ou `null` se cancelado.
Future<String?> mostrarDialogoAnotacao(
  BuildContext context, {
  required String nomeExibicao,
  required String textoInicial,
  Duration? posicaoAtualVideo,
  ValueChanged<Duration>? onPularParaTempo,
}) async {
  final controller = TextEditingController(text: textoInicial);

  void inserirMinutagemAtual() {
    if (posicaoAtualVideo == null) return;
    final tag = '[${formatarDuracao(posicaoAtualVideo)}] ';
    final texto = controller.text;
    final selecao = controller.selection;
    final pos = selecao.isValid && selecao.start >= 0
        ? selecao.start
        : texto.length;
    final prefixoQuebra =
        pos > 0 && texto[pos - 1] != '\n' && texto[pos - 1] != ' ' ? '\n' : '';
    final insercao = '$prefixoQuebra$tag';
    final novoTexto = texto.replaceRange(
      pos,
      selecao.isValid && selecao.end >= pos ? selecao.end : pos,
      insercao,
    );
    controller.value = TextEditingValue(
      text: novoTexto,
      selection: TextSelection.collapsed(offset: pos + insercao.length),
    );
  }

  try {
    return await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: Theme.of(context).colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: Row(
            children: [
              const Icon(Icons.note_alt_rounded, color: Colors.amber, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  ExploradorService.limparExtensao(nomeExibicao),
                  style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 16),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (posicaoAtualVideo != null) ...[
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: inserirMinutagemAtual,
                  icon: const Icon(Icons.schedule_rounded, size: 15, color: Colors.amber),
                  label: Text(
                    '+ Marcar [${formatarDuracao(posicaoAtualVideo)}]',
                    style: GoogleFonts.inter(
                      color: Colors.amber,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: Colors.amber.withValues(alpha: 0.45)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                ),
              ],
            ],
          ),
          content: SizedBox(
            width: 600,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: controller,
                  maxLines: 14,
                  minLines: 5,
                  style: const TextStyle(fontSize: 14, color: Colors.white),
                  decoration: InputDecoration(
                    hintText:
                        'Digite seus resumos, gatilhos de revisão ou minutagens como [14:22]...',
                    hintStyle: const TextStyle(color: Colors.white38),
                    filled: true,
                    fillColor: Colors.black.withValues(alpha: 0.2),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                if (onPularParaTempo != null)
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: controller,
                    builder: (context, value, _) {
                      final minutagens = extrairMinutagens(value.text);
                      if (minutagens.isEmpty) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'MINUTAGENS CLICÁVEIS (PULAR NO VÍDEO)',
                              style: GoogleFonts.inter(
                                color: Colors.white54,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.9,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 110),
                              child: SingleChildScrollView(
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: minutagens.map((item) {
                                return ActionChip(
                                  avatar: const Icon(
                                    Icons.play_arrow_rounded,
                                    size: 16,
                                    color: Colors.amber,
                                  ),
                                  label: Text(
                                    item.rotulo,
                                    style: GoogleFonts.inter(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                  backgroundColor: Colors.amber.withValues(alpha: 0.12),
                                  side: BorderSide(color: Colors.amber.withValues(alpha: 0.35)),
                                  onPressed: () {
                                    Navigator.pop(context, controller.text);
                                    onPularParaTempo(item.tempo);
                                  },
                                );
                                  }).toList(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.amber,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
              ),
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('Salvar Anotação', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  } finally {
    controller.dispose();
  }
}

/// Exibe o diálogo para ajustar o progresso manual de um arquivo.
/// Retorna o novo [ProgressoArquivo] ou `null` se cancelado.
Future<ProgressoArquivo?> mostrarDialogoProgresso(
  BuildContext context, {
  required String nomeArquivo,
  required ProgressoArquivo progressoAtual,
}) {
  double progressoTemporario = progressoAtual.progresso.clamp(0.0, 1.0);
  bool concluidoTemporario = progressoAtual.concluido;

  return showDialog<ProgressoArquivo>(
    context: context,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setStateDialog) {
          return AlertDialog(
            backgroundColor: Theme.of(context).colorScheme.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            title: Text(
              'Atualizar Progresso',
              style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ExploradorService.limparExtensao(nomeArquivo),
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Text(
                      '${(progressoTemporario * 100).round()}%',
                      style: GoogleFonts.inter(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: concluidoTemporario ? Colors.green : Colors.blueAccent,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Slider(
                        value: progressoTemporario,
                        activeColor: concluidoTemporario ? Colors.green : Colors.blueAccent,
                        inactiveColor: Colors.white12,
                        onChanged: (valor) {
                          setStateDialog(() {
                            progressoTemporario = valor.clamp(0.0, 1.0);
                            concluidoTemporario = (progressoTemporario == 1.0);
                          });
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  title: const Text('Marcar como concluído'),
                  activeThumbColor: Colors.green,
                  value: concluidoTemporario,
                  onChanged: (valor) {
                    setStateDialog(() {
                      concluidoTemporario = valor;
                      if (valor) {
                        progressoTemporario = 1.0;
                      } else if (progressoTemporario >= 1.0) {
                        progressoTemporario = 0.0;
                      }
                    });
                  },
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar', style: TextStyle(color: Colors.white54)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blueAccent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                ),
                onPressed: () {
                  final durSeg = progressoAtual.duracaoSegundos;
                  final posSeg = concluidoTemporario
                      ? durSeg
                      : (durSeg > 0 ? (progressoTemporario * durSeg).round() : 0);
                  Navigator.pop(
                    context,
                    ProgressoArquivo(
                      progresso: progressoTemporario,
                      concluido: concluidoTemporario,
                      posicaoSegundos: posSeg,
                      duracaoSegundos: durSeg,
                    ),
                  );
                },
                child: const Text('Salvar'),
              ),
            ],
          );
        },
      );
    },
  );
}
