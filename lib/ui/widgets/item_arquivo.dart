import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class ItemArquivo extends StatelessWidget {
  final String nomeCompleto;
  final String nomeExibicao;
  final bool isPasta;
  final bool eVideo;
  final bool eTexto;
  final bool eDoDrive;
  final double progresso;
  final bool concluido;
  final bool temAnotacao;
  final VoidCallback? onTap;
  final VoidCallback? onEditProgresso;
  final VoidCallback? onToggleConcluido;
  final VoidCallback? onTogglePastaConcluida;
  final VoidCallback? onEditAnotacao;
  final VoidCallback? onAbrirExterno;

  const ItemArquivo({
    super.key,
    required this.nomeCompleto,
    required this.nomeExibicao,
    required this.isPasta,
    this.eVideo = false,
    this.eTexto = false,
    this.eDoDrive = false,
    this.progresso = 0.0,
    this.concluido = false,
    this.temAnotacao = false,
    this.onTap,
    this.onEditProgresso,
    this.onToggleConcluido,
    this.onTogglePastaConcluida,
    this.onEditAnotacao,
    this.onAbrirExterno,
  });

  @override
  Widget build(BuildContext context) {
    IconData icone = Icons.insert_drive_file_rounded;
    Color corIcone = Colors.grey;

    if (isPasta) {
      icone = Icons.folder_rounded;
      corIcone = Colors.amber;
    } else if (eVideo) {
      icone = Icons.play_circle_fill_rounded;
      corIcone = Colors.blueAccent;
    } else if (eTexto) {
      icone = Icons.picture_as_pdf_rounded;
      corIcone = Colors.redAccent;
    }

    if (concluido) {
      corIcone = Colors.green;
    }

    // Pastas concluídas permanecem legíveis sem tachado; apenas arquivos concluídos recebem tachado.
    final bool aplicarTachado = concluido && !isPasta;
    final Color corTitulo = aplicarTachado ? Colors.white60 : Colors.white;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Material(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.45),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: concluido
                ? Colors.green.withValues(alpha: 0.35)
                : Colors.white.withValues(alpha: 0.07),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Row(
              children: [
                Icon(icone, color: corIcone, size: 28),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        nomeExibicao,
                        style: GoogleFonts.inter(
                          color: corTitulo,
                          fontWeight: FontWeight.w500,
                          fontSize: 15,
                          decoration: aplicarTachado ? TextDecoration.lineThrough : null,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: progresso,
                                backgroundColor: Colors.white.withValues(alpha: 0.08),
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  concluido ? Colors.green : Colors.blueAccent,
                                ),
                                minHeight: 6,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 40,
                            child: Text(
                              '${(progresso * 100).round()}%',
                              textAlign: TextAlign.right,
                              style: GoogleFonts.inter(
                                color: concluido ? Colors.green : Colors.white70,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                // Largura fixa de trailing (168px) alinha verticalmente barras de pastas, vídeos e textos
                SizedBox(
                  width: 168,
                  child: isPasta
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (onTogglePastaConcluida != null)
                              IconButton(
                                icon: Icon(
                                  concluido
                                      ? Icons.check_circle
                                      : Icons.check_circle_outline_rounded,
                                  size: 20,
                                  color: concluido ? Colors.green : Colors.white54,
                                ),
                                onPressed: onTogglePastaConcluida,
                                tooltip: concluido
                                    ? 'Desmarcar pasta como concluída'
                                    : 'Marcar pasta como concluída',
                                visualDensity: VisualDensity.compact,
                              ),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: concluido
                                  ? Colors.green.withValues(alpha: 0.8)
                                  : Colors.white54,
                              size: 22,
                            ),
                          ],
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (eVideo && onAbrirExterno != null)
                              IconButton(
                                icon: const Icon(
                                  Icons.open_in_new_rounded,
                                  size: 18,
                                  color: Colors.white54,
                                ),
                                onPressed: onAbrirExterno,
                                tooltip: eDoDrive
                                    ? 'Abrir no navegador (Google Drive)'
                                    : 'Abrir no player externo',
                                visualDensity: VisualDensity.compact,
                              ),
                            IconButton(
                              icon: Icon(
                                temAnotacao ? Icons.note_alt_rounded : Icons.note_add_outlined,
                                size: 20,
                                color: temAnotacao ? Colors.amber : Colors.white60,
                              ),
                              onPressed: onEditAnotacao,
                              tooltip: temAnotacao ? 'Ver Anotação' : 'Criar Anotação',
                              visualDensity: VisualDensity.compact,
                            ),
                            IconButton(
                              icon: const Icon(Icons.edit_rounded, size: 20, color: Colors.white60),
                              onPressed: onEditProgresso,
                              tooltip: 'Ajustar Progresso',
                              visualDensity: VisualDensity.compact,
                            ),
                            IconButton(
                              icon: Icon(
                                concluido ? Icons.check_circle : Icons.circle_outlined,
                                size: 22,
                                color: concluido ? Colors.green : Colors.white54,
                              ),
                              onPressed: onToggleConcluido,
                              tooltip: concluido ? 'Desmarcar' : 'Marcar como concluído',
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
