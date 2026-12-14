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
/// Retorna o texto salvo ou `null` se cancelado.
Future<String?> mostrarDialogoAnotacao(
  BuildContext context, {
  required String nomeExibicao,
  required String textoInicial,
}) async {
  final controller = TextEditingController(text: textoInicial);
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
            ],
          ),
          content: SizedBox(
            width: 600,
            child: TextField(
              controller: controller,
              maxLines: 15,
              minLines: 5,
              style: const TextStyle(fontSize: 14, color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Digite seus resumos, gatilhos de revisão ou minutagem importante...',
                hintStyle: const TextStyle(color: Colors.white38),
                filled: true,
                fillColor: Colors.black.withValues(alpha: 0.2),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
              ),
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
                  Navigator.pop(
                    context,
                    ProgressoArquivo(
                      progresso: progressoTemporario,
                      concluido: concluidoTemporario,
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
