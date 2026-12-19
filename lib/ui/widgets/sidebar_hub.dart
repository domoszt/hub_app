import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/item_explorador.dart';
import '../../models/preferencias_listagem.dart';
import '../../models/progresso_arquivo.dart';
import '../../services/explorador_service.dart';

class SidebarHub extends StatelessWidget {
  final Map<String, String> meusCursos;
  final Map<String, EstatisticasProgresso> estatisticasCursos;
  final Map<String, String> vinculosDrive;
  final List<NoArvore> arvore;
  final String? caminhoPastaAtual;
  final Map<String, String> anotacoesGlobais;
  final VoidCallback onAdicionarCurso;
  final ValueChanged<String> onRemoverCurso;
  final ValueChanged<String>? onReapontarCurso;
  final ValueChanged<String>? onVincularCursoDrive;
  final ValueChanged<String>? onDesvincularCursoDrive;
  final ValueChanged<String> onSelecionarPasta;
  final void Function(String caminho, String nomeArquivo) onAbrirAnotacao;
  final String Function(String chave)? resolverNomeAnotacao;
  final VoidCallback onAbrirDiretorioManual;
  final VoidCallback? onIrParaHome;

  const SidebarHub({
    super.key,
    required this.meusCursos,
    this.estatisticasCursos = const {},
    this.vinculosDrive = const {},
    required this.arvore,
    required this.caminhoPastaAtual,
    required this.anotacoesGlobais,
    required this.onAdicionarCurso,
    required this.onRemoverCurso,
    this.onReapontarCurso,
    this.onVincularCursoDrive,
    this.onDesvincularCursoDrive,
    required this.onSelecionarPasta,
    required this.onAbrirAnotacao,
    this.resolverNomeAnotacao,
    required this.onAbrirDiretorioManual,
    this.onIrParaHome,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 280,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 14.0),
              child: Tooltip(
                message: 'Voltar para a tela inicial',
                child: InkWell(
                  onTap: onIrParaHome,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 8.0),
                    child: Row(
                      children: [
                        const Icon(Icons.dashboard_rounded, color: Colors.blueAccent),
                        const SizedBox(width: 12),
                        Text(
                          'HUB',
                          style: GoogleFonts.inter(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        const Spacer(),
                        if (onIrParaHome != null)
                          const Icon(
                            Icons.home_rounded,
                            size: 17,
                            color: Colors.white54,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // ================== SEÇÃO: MEUS CURSOS ==================
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 8.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'MEUS CURSOS',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.white54,
                      letterSpacing: 1.2,
                    ),
                  ),
                  Tooltip(
                    message: 'Adicionar curso',
                    child: InkWell(
                      onTap: onAdicionarCurso,
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Icon(Icons.add_rounded, color: Colors.white70, size: 16),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (meusCursos.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(24.0, 4.0, 24.0, 16.0),
                child: Text(
                  'Nenhum curso favoritado',
                  style: TextStyle(color: Colors.white54, fontSize: 13),
                ),
              )
            else
              Flexible(
                flex: 3,
                fit: FlexFit.loose,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 190),
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(bottom: 8),
                    itemCount: meusCursos.length,
                    itemBuilder: (context, index) {
                      final caminho = meusCursos.keys.elementAt(index);
                      final nome = meusCursos[caminho]!;
                      final statsCurso = estatisticasCursos[caminho];
                      final bool eDrive = ePastaDrive(caminho);
                      final bool vinculado = !eDrive && vinculosDrive.containsKey(caminho);
                      final bool isAtivo = caminhoPastaAtual != null &&
                          (eDrive
                              ? (caminhoPastaAtual == caminho ||
                                  (arvore.isNotEmpty && arvore.first.caminho == caminho))
                              : ExploradorService.estaDentroDaRaiz(caminhoPastaAtual!, caminho));

                      return InkWell(
                        onTap: () => onSelecionarPasta(caminho),
                        child: Container(
                          decoration: BoxDecoration(
                            color: isAtivo
                                ? Colors.blueAccent.withValues(alpha: 0.12)
                                : Colors.transparent,
                            border: Border(
                              left: BorderSide(
                                color: isAtivo ? Colors.blueAccent : Colors.transparent,
                                width: 3,
                              ),
                            ),
                          ),
                          padding: const EdgeInsets.fromLTRB(21.0, 6.0, 6.0, 6.0),
                          child: Row(
                            children: [
                              Icon(
                                eDrive
                                    ? Icons.cloud_rounded
                                    : (vinculado
                                        ? Icons.cloud_sync_rounded
                                        : Icons.bookmark_rounded),
                                color: (statsCurso?.concluido ?? false)
                                    ? Colors.green
                                    : (isAtivo
                                        ? Colors.blueAccent
                                        : Colors.blueAccent.withValues(alpha: 0.75)),
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  nome,
                                  style: GoogleFonts.inter(
                                    color: isAtivo ? Colors.white : Colors.white70,
                                    fontSize: 13,
                                    fontWeight: isAtivo ? FontWeight.w600 : FontWeight.w500,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (statsCurso != null && statsCurso.temArquivos) ...[
                                const SizedBox(width: 6),
                                Text(
                                  '${statsCurso.porcentagem}%',
                                  style: GoogleFonts.inter(
                                    color: statsCurso.concluido
                                        ? Colors.green
                                        : Colors.white60,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                              PopupMenuButton<String>(
                                tooltip: 'Opções do curso',
                                padding: EdgeInsets.zero,
                                iconSize: 16,
                                icon: const Icon(
                                  Icons.more_vert_rounded,
                                  size: 16,
                                  color: Colors.white54,
                                ),
                                color: const Color(0xFF27272A),
                                onSelected: (acao) {
                                  switch (acao) {
                                    case 'vincular':
                                      onVincularCursoDrive?.call(caminho);
                                      break;
                                    case 'desvincular':
                                      onDesvincularCursoDrive?.call(caminho);
                                      break;
                                    case 'reapontar':
                                      onReapontarCurso?.call(caminho);
                                      break;
                                    case 'remover':
                                      onRemoverCurso(caminho);
                                      break;
                                  }
                                },
                                itemBuilder: (context) => [
                                  if (!eDrive && onVincularCursoDrive != null)
                                    PopupMenuItem<String>(
                                      value: 'vincular',
                                      child: Row(
                                        children: [
                                          Icon(
                                            vinculado
                                                ? Icons.cloud_done_rounded
                                                : Icons.cloud_upload_outlined,
                                            size: 16,
                                            color: vinculado ? Colors.green : Colors.white70,
                                          ),
                                          const SizedBox(width: 8),
                                          Flexible(
                                            child: Text(
                                              vinculado
                                                  ? 'Alterar vínculo Drive'
                                                  : 'Vincular ao Google Drive',
                                              style: const TextStyle(fontSize: 13),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (vinculado && onDesvincularCursoDrive != null)
                                    const PopupMenuItem<String>(
                                      value: 'desvincular',
                                      child: Row(
                                        children: [
                                          Icon(Icons.link_off_rounded, size: 16, color: Colors.amber),
                                          SizedBox(width: 8),
                                          Flexible(
                                            child: Text(
                                              'Desvincular do Drive',
                                              style: TextStyle(fontSize: 13),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (!eDrive && onReapontarCurso != null)
                                    const PopupMenuItem<String>(
                                      value: 'reapontar',
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.drive_file_move_outlined,
                                            size: 16,
                                            color: Colors.white70,
                                          ),
                                          SizedBox(width: 8),
                                          Flexible(
                                            child: Text(
                                              'Alterar pasta do curso',
                                              style: TextStyle(fontSize: 13),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  const PopupMenuItem<String>(
                                    value: 'remover',
                                    child: Row(
                                      children: [
                                        Icon(Icons.close_rounded, size: 16, color: Colors.redAccent),
                                        SizedBox(width: 8),
                                        Flexible(
                                          child: Text(
                                            'Remover atalho',
                                            style: TextStyle(fontSize: 13, color: Colors.redAccent),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),

            const Divider(color: Colors.white12, height: 1),
            const SizedBox(height: 16),

            // ================== SEÇÃO: EXPLORADOR ==================
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: Text(
                'EXPLORADOR',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.white54,
                  letterSpacing: 1.2,
                ),
              ),
            ),

            const SizedBox(height: 8),

            if (arvore.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(24.0, 4.0, 24.0, 16.0),
                child: Text(
                  'Selecione um curso acima ou abra uma pasta local.',
                  style: TextStyle(color: Colors.white54, fontSize: 13),
                ),
              )
            else
              Flexible(
                flex: 3,
                fit: FlexFit.loose,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 190),
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(bottom: 8),
                    itemCount: arvore.length,
                    itemBuilder: (context, index) {
                      final item = arvore[index];
                      final bool isAtivo = item.caminho == caminhoPastaAtual;

                      return InkWell(
                        onTap: () {
                          if (!isAtivo) onSelecionarPasta(item.caminho);
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                color: isAtivo ? Colors.blueAccent : Colors.transparent,
                                width: 3,
                              ),
                            ),
                          ),
                          padding: EdgeInsets.only(
                            left: 20.0 + (item.nivel.clamp(0, 8) * 14.0),
                            top: 9,
                            bottom: 9,
                            right: 16,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                isAtivo ? Icons.folder_open_rounded : Icons.folder_rounded,
                                color: isAtivo ? Colors.blueAccent : Colors.white60,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  item.nome,
                                  style: GoogleFonts.inter(
                                    color: isAtivo ? Colors.blueAccent : Colors.white70,
                                    fontWeight: isAtivo ? FontWeight.w600 : FontWeight.w400,
                                    fontSize: 13,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),

            const Divider(color: Colors.white12, height: 1),

            // ================== SEÇÃO: ÚLTIMAS ANOTAÇÕES ==================
            Padding(
              padding: const EdgeInsets.fromLTRB(24.0, 16.0, 24.0, 12.0),
              child: Text(
                'ÚLTIMAS ANOTAÇÕES',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.white54,
                  letterSpacing: 1.2,
                ),
              ),
            ),

            Expanded(
              child: anotacoesGlobais.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 24.0),
                      child: Text(
                        'Nenhuma anotação criada',
                        style: TextStyle(color: Colors.white54, fontSize: 13),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 0),
                      itemCount: anotacoesGlobais.length,
                      itemBuilder: (context, index) {
                        final chaveAnotacao = anotacoesGlobais.keys.elementAt(
                          anotacoesGlobais.length - 1 - index,
                        );
                        final textoAnotacao = anotacoesGlobais[chaveAnotacao]!;
                        final nomeArquivoAnotacao =
                            resolverNomeAnotacao?.call(chaveAnotacao) ??
                                ExploradorService.nomeDoCaminho(chaveAnotacao);

                        return InkWell(
                          onTap: () => onAbrirAnotacao(chaveAnotacao, nomeArquivoAnotacao),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 8.0),
                            padding: const EdgeInsets.all(12.0),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.04),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.07),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.note_alt_rounded, size: 14, color: Colors.amber),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        ExploradorService.limparExtensao(nomeArquivoAnotacao),
                                        style: GoogleFonts.inter(
                                          color: Colors.amber,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  textoAnotacao,
                                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),

            Padding(
              padding: const EdgeInsets.all(16.0),
              child: ElevatedButton.icon(
                onPressed: onAbrirDiretorioManual,
                icon: const Icon(Icons.folder_open_rounded, size: 16),
                label: const Text('Navegar Manualmente', style: TextStyle(fontSize: 12)),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 40),
                  backgroundColor: Colors.white.withValues(alpha: 0.07),
                  foregroundColor: Colors.white70,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
