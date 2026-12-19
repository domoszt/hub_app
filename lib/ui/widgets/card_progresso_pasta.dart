import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/progresso_arquivo.dart';

class CardProgressoPasta extends StatelessWidget {
  final EstatisticasProgresso estatisticas;

  const CardProgressoPasta({
    super.key,
    required this.estatisticas,
  });

  @override
  Widget build(BuildContext context) {
    final porcentagem = estatisticas.porcentagem;
    final progresso = estatisticas.progressoMedio;
    final concluido = porcentagem == 100;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: concluido
              ? Colors.green.withValues(alpha: 0.3)
              : Colors.white.withValues(alpha: 0.06),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Progresso da Pasta Atual',
                  style: GoogleFonts.inter(
                    color: Colors.white70,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    estatisticas.textoContagem,
                    style: GoogleFonts.inter(
                      color: Colors.white60,
                      fontWeight: FontWeight.w500,
                      fontSize: 13,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '•',
                    style: GoogleFonts.inter(color: Colors.white38, fontSize: 13),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$porcentagem%',
                    style: GoogleFonts.inter(
                      color: concluido ? Colors.green : Colors.blueAccent,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progresso,
              backgroundColor: Colors.white.withValues(alpha: 0.06),
              valueColor: AlwaysStoppedAnimation<Color>(
                concluido ? Colors.green : Colors.blueAccent,
              ),
              minHeight: 8,
            ),
          ),
        ],
      ),
    );
  }
}
