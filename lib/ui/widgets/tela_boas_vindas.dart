import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/item_explorador.dart';
import '../../models/progresso_arquivo.dart';
import '../../services/explorador_service.dart';
import '../../services/sync_service.dart';

/// Landing Page / Tela de Boas-Vindas do HUB App ("Ritual de Estudo").
/// Exibe experiência acolhedora tanto para o 1º uso quanto para usuários recorrentes,
/// sem sidebar lateral para foco total na escolha de entrada.
class TelaBoasVindas extends StatelessWidget {
  final Map<String, String> meusCursos;
  final Map<String, EstatisticasProgresso> estatisticasCursos;
  final Map<String, String> anotacoesGlobais;
  final String? ultimaPastaValida;
  final String? nomeUltimoCursoOuPasta;
  final EstatisticasProgresso? estatisticasUltimaPasta;
  final String? ultimaAulaValida;
  final String? nomeUltimaAula;
  final ProgressoArquivo? progressoUltimaAula;
  final Map<String, String> vinculosDrive;
  final bool driveConectado;
  final String? emailDrive;
  final StatusSync statusSync;
  final bool abrindoCurso;
  final VoidCallback? onGerenciarGoogleDrive;
  final String Function(String chave)? resolverNomeAnotacao;
  final VoidCallback onRetomarAula;
  final VoidCallback onAbrirUltimaPasta;
  final ValueChanged<String> onSelecionarCurso;
  final VoidCallback onAdicionarCurso;
  final VoidCallback onAbrirDiretorio;
  final void Function(String caminho, String nomeArquivo) onAbrirAnotacao;

  const TelaBoasVindas({
    super.key,
    required this.meusCursos,
    required this.estatisticasCursos,
    required this.anotacoesGlobais,
    required this.ultimaPastaValida,
    required this.nomeUltimoCursoOuPasta,
    required this.estatisticasUltimaPasta,
    required this.ultimaAulaValida,
    this.nomeUltimaAula,
    required this.progressoUltimaAula,
    this.vinculosDrive = const {},
    this.driveConectado = false,
    this.emailDrive,
    this.statusSync = StatusSync.desconectado,
    this.abrindoCurso = false,
    this.onGerenciarGoogleDrive,
    this.resolverNomeAnotacao,
    required this.onRetomarAula,
    required this.onAbrirUltimaPasta,
    required this.onSelecionarCurso,
    required this.onAdicionarCurso,
    required this.onAbrirDiretorio,
    required this.onAbrirAnotacao,
  });

  bool get _ePrimeiroUso => meusCursos.isEmpty && ultimaPastaValida == null;

  String _saudacaoPorHorario() {
    final hora = DateTime.now().hour;
    if (hora >= 5 && hora < 12) return 'Bom dia!';
    if (hora >= 12 && hora < 18) return 'Boa tarde!';
    return 'Boa noite!';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF18181B),
        gradient: RadialGradient(
          center: const Alignment(0.0, -0.95),
          radius: 0.95,
          colors: [
            Colors.blueAccent.withValues(alpha: 0.055),
            const Color(0xFF18181B),
          ],
        ),
      ),
      child: Stack(
        children: [
          _ePrimeiroUso
              ? _buildPrimeiroUso(context)
              : _buildUsuarioRecorrente(context),
          if (abrindoCurso)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(
                minHeight: 3,
                color: Colors.blueAccent,
                backgroundColor: Colors.transparent,
              ),
            ),
        ],
      ),
    );
  }

  // =========================================================
  // CENÁRIO B — PRIMEIRO USO
  // =========================================================
  Widget _buildPrimeiroUso(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 36),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.blueAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: Colors.blueAccent.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.dashboard_rounded, color: Colors.blueAccent, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      'HUB',
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              Text(
                'Bem-vindo ao seu HUB de Estudos',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Transforme suas pastas locais ou do Google Drive em um espaço organizado\ncom progresso automático, player integrado e anotações.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 14.5,
                  color: Colors.white60,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 32),
              Wrap(
                spacing: 14,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: onAdicionarCurso,
                    icon: const Icon(Icons.add_rounded, size: 19),
                    label: const Text('Adicionar Curso'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blueAccent,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: onAbrirDiretorio,
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                    label: const Text('Abrir Pasta Local'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  if (onGerenciarGoogleDrive != null)
                    OutlinedButton.icon(
                      onPressed: onGerenciarGoogleDrive,
                      icon: Icon(
                        driveConectado ? Icons.cloud_done_rounded : Icons.cloud_outlined,
                        size: 18,
                        color: driveConectado ? Colors.green : Colors.blueAccent,
                      ),
                      label: Text(driveConectado ? 'Conta Google' : 'Conectar Google'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: driveConectado ? Colors.green : Colors.white70,
                        side: BorderSide(
                          color: driveConectado
                              ? Colors.green.withValues(alpha: 0.35)
                              : Colors.white.withValues(alpha: 0.16),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 44),
              Divider(color: Colors.white.withValues(alpha: 0.08), height: 1),
              const SizedBox(height: 28),
              Wrap(
                spacing: 32,
                runSpacing: 18,
                alignment: WrapAlignment.center,
                children: const [
                  _PilarDiscreto(
                    icone: Icons.play_circle_outline_rounded,
                    cor: Colors.blueAccent,
                    titulo: 'Player integrado',
                    subtitulo: 'Retome do segundo exato',
                  ),
                  _PilarDiscreto(
                    icone: Icons.check_circle_outline_rounded,
                    cor: Colors.green,
                    titulo: 'Progresso automático',
                    subtitulo: '100% salvo internamente',
                  ),
                  _PilarDiscreto(
                    icone: Icons.note_alt_outlined,
                    cor: Colors.amber,
                    titulo: 'Anotações por aula',
                    subtitulo: 'Resumos sempre à mão',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // =========================================================
  // CENÁRIO A — USUÁRIO RECORRENTE
  // =========================================================
  Widget _buildUsuarioRecorrente(BuildContext context) {
    final ultimaNotaEntry = anotacoesGlobais.isNotEmpty
        ? anotacoesGlobais.entries.last
        : null;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Cabeçalho leve
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.dashboard_rounded, color: Colors.blueAccent, size: 22),
                      const SizedBox(width: 10),
                      Text(
                        'HUB',
                        style: GoogleFonts.inter(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (onGerenciarGoogleDrive != null) ...[
                        _buildBotaoContaSync(),
                        const SizedBox(width: 8),
                      ],
                      OutlinedButton.icon(
                        onPressed: onAdicionarCurso,
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: const Text('Novo curso'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white70,
                          side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Saudação
              Text(
                _saudacaoPorHorario(),
                style: GoogleFonts.inter(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Seu ambiente de estudo está pronto.',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  color: Colors.white60,
                ),
              ),

              // Card Hero: Continuar de onde parou
              if (ultimaPastaValida != null) ...[
                const SizedBox(height: 20),
                _buildCardHeroContinuar(),
              ],

              // Seção Seus Cursos + Explorar pasta local
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'SEUS CURSOS',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white54,
                      letterSpacing: 1.2,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: onAbrirDiretorio,
                    icon: const Icon(Icons.folder_open_rounded, size: 15, color: Colors.white70),
                    label: Text(
                      'Abrir pasta local',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: Colors.white70,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _buildGradeCursos(),

              // Faixa discreta: Última anotação (se existir)
              if (ultimaNotaEntry != null) ...[
                const SizedBox(height: 24),
                _buildFaixaUltimaAnotacao(ultimaNotaEntry),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCardHeroContinuar() {
    final tituloCurso = nomeUltimoCursoOuPasta ??
        ExploradorService.nomeDoCaminho(ultimaPastaValida!);
    final nomeAulaBruto = (nomeUltimaAula != null && nomeUltimaAula!.trim().isNotEmpty)
        ? nomeUltimaAula!
        : (ultimaAulaValida != null
            ? (nomeDaChaveSync(ultimaAulaValida!) ??
                ExploradorService.nomeDoCaminho(ultimaAulaValida!))
            : null);
    final nomeAula = nomeAulaBruto != null
        ? ExploradorService.limparExtensao(nomeAulaBruto)
        : null;
    final stats = estatisticasUltimaPasta;
    final progressoAula = progressoUltimaAula;

    final double barraValor = progressoAula != null && progressoAula.progresso > 0
        ? progressoAula.progresso
        : (stats?.progressoMedio ?? 0.0);
    final int porcentagemExibida = stats != null && stats.temArquivos
        ? stats.porcentagem
        : ((progressoAula?.progresso ?? 0.0) * 100).round();

    String? detalheTempo;
    if (progressoAula != null && progressoAula.duracaoSegundos > 0) {
      final pos = formatarDuracao(Duration(seconds: progressoAula.posicaoSegundos));
      final dur = formatarDuracao(Duration(seconds: progressoAula.duracaoSegundos));
      detalheTempo = 'parou em $pos / $dur';
    } else if (progressoAula != null && progressoAula.progresso > 0) {
      detalheTempo = '${(progressoAula.progresso * 100).round()}% concluído';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFF222227),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Colors.blueAccent.withValues(alpha: 0.11),
            const Color(0xFF222227),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.blueAccent.withValues(alpha: 0.28),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: Colors.blueAccent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'CONTINUAR DE ONDE PAROU',
                    style: GoogleFonts.inter(
                      color: Colors.blueAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                    ),
                  ),
                ],
              ),
              if (stats != null && stats.temArquivos)
                Text(
                  '${stats.textoContagem} • $porcentagemExibida%',
                  style: GoogleFonts.inter(
                    color: stats.concluido ? Colors.green : Colors.white70,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            tituloCurso,
            style: GoogleFonts.inter(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
            overflow: TextOverflow.ellipsis,
          ),
          if (nomeAula != null) ...[
            const SizedBox(height: 4),
            Text(
              detalheTempo != null ? 'Aula: $nomeAula • $detalheTempo' : 'Aula: $nomeAula',
              style: GoogleFonts.inter(
                color: Colors.white70,
                fontSize: 13.5,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: barraValor.clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: Colors.white.withValues(alpha: 0.08),
              valueColor: AlwaysStoppedAnimation<Color>(
                (stats?.concluido ?? false) ? Colors.green : Colors.blueAccent,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              if (ultimaAulaValida != null) ...[
                ElevatedButton.icon(
                  onPressed: onRetomarAula,
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: const Text('Retomar aula'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blueAccent,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: onAbrirUltimaPasta,
                  icon: const Icon(Icons.folder_open_rounded, size: 17),
                  label: const Text('Abrir pasta do módulo'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ] else ...[
                ElevatedButton.icon(
                  onPressed: onAbrirUltimaPasta,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  label: const Text('Abrir pasta do módulo'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blueAccent,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGradeCursos() {
    final entries = meusCursos.entries.toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        final colunas = constraints.maxWidth >= 760 ? 3 : 2;
        const gap = 14.0;
        final larguraCard = (constraints.maxWidth - (gap * (colunas - 1))) / colunas;

        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final entry in entries)
              SizedBox(
                width: larguraCard,
                child: _CardCursoHome(
                  nome: entry.value,
                  estatisticas: estatisticasCursos[entry.key],
                  eDrive: ePastaDrive(entry.key),
                  vinculadoDrive: vinculosDrive.containsKey(entry.key),
                  onTap: () => onSelecionarCurso(entry.key),
                ),
              ),
            SizedBox(
              width: larguraCard,
              child: _CardAdicionarCursoHome(onTap: onAdicionarCurso),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBotaoContaSync() {
    final sincronizando = statusSync == StatusSync.sincronizando;
    final erroSync = statusSync == StatusSync.erro;
    final cor = !driveConectado
        ? Colors.white70
        : (erroSync ? Colors.amber : (sincronizando ? Colors.blueAccent : Colors.green));
    final texto = !driveConectado
        ? 'Conectar Google'
        : (sincronizando ? 'Sincronizando...' : (erroSync ? 'Sync offline' : 'Drive'));
    final tooltip = !driveConectado
        ? 'Conectar conta Google (Drive + Sync)'
        : 'Google Drive conectado${emailDrive != null ? ' ($emailDrive)' : ''}';

    return Tooltip(
      message: tooltip,
      child: OutlinedButton.icon(
        onPressed: onGerenciarGoogleDrive,
        icon: sincronizando
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(
                driveConectado
                    ? (erroSync ? Icons.cloud_off_rounded : Icons.cloud_done_rounded)
                    : Icons.cloud_outlined,
                size: 16,
                color: cor,
              ),
        label: Text(texto),
        style: OutlinedButton.styleFrom(
          foregroundColor: cor,
          side: BorderSide(
            color: driveConectado
                ? cor.withValues(alpha: 0.35)
                : Colors.white.withValues(alpha: 0.14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
    );
  }

  Widget _buildFaixaUltimaAnotacao(MapEntry<String, String> entry) {
    final nomeArquivo = resolverNomeAnotacao?.call(entry.key) ??
        ExploradorService.nomeDoCaminho(entry.key);
    final titulo = ExploradorService.limparExtensao(nomeArquivo);
    return Material(
      color: Colors.amber.withValues(alpha: 0.06),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.amber.withValues(alpha: 0.2)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onAbrirAnotacao(entry.key, nomeArquivo),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              const Icon(Icons.note_alt_rounded, color: Colors.amber, size: 18),
              const SizedBox(width: 10),
              Text(
                'Última anotação:',
                style: GoogleFonts.inter(
                  color: Colors.amber,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$titulo — ${entry.value.replaceAll('\n', ' ')}',
                  style: GoogleFonts.inter(
                    color: Colors.white70,
                    fontSize: 12.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PilarDiscreto extends StatelessWidget {
  final IconData icone;
  final Color cor;
  final String titulo;
  final String subtitulo;

  const _PilarDiscreto({
    required this.icone,
    required this.cor,
    required this.titulo,
    required this.subtitulo,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icone, color: cor, size: 20),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              titulo,
              style: GoogleFonts.inter(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              subtitulo,
              style: GoogleFonts.inter(
                color: Colors.white54,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CardCursoHome extends StatefulWidget {
  final String nome;
  final EstatisticasProgresso? estatisticas;
  final bool eDrive;
  final bool vinculadoDrive;
  final VoidCallback onTap;

  const _CardCursoHome({
    required this.nome,
    required this.estatisticas,
    this.eDrive = false,
    this.vinculadoDrive = false,
    required this.onTap,
  });

  @override
  State<_CardCursoHome> createState() => _CardCursoHomeState();
}

class _CardCursoHomeState extends State<_CardCursoHome> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final stats = widget.estatisticas;
    final concluido = stats?.concluido ?? false;
    final porcentagem = stats?.porcentagem ?? 0;
    final progresso = stats?.progressoMedio ?? 0.0;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF27272A).withValues(alpha: _hover ? 0.95 : 0.65),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _hover
                  ? Colors.blueAccent.withValues(alpha: 0.4)
                  : Colors.white.withValues(alpha: 0.07),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    concluido
                        ? Icons.check_circle_rounded
                        : (widget.eDrive
                            ? Icons.cloud_rounded
                            : (widget.vinculadoDrive
                                ? Icons.cloud_sync_rounded
                                : Icons.bookmark_rounded)),
                    color: concluido ? Colors.green : Colors.blueAccent,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.nome,
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (concluido && (widget.eDrive || widget.vinculadoDrive)) ...[
                    const SizedBox(width: 6),
                    Icon(
                      widget.eDrive ? Icons.cloud_rounded : Icons.cloud_sync_rounded,
                      color: Colors.white54,
                      size: 14,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    (stats != null && stats.temArquivos)
                        ? stats.textoContagem
                        : 'Abrir curso',
                    style: GoogleFonts.inter(
                      color: Colors.white60,
                      fontSize: 12,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (stats != null && stats.temArquivos)
                    Text(
                      '$porcentagem%',
                      style: GoogleFonts.inter(
                        color: concluido ? Colors.green : Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: progresso,
                  minHeight: 4,
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    concluido ? Colors.green : Colors.blueAccent,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardAdicionarCursoHome extends StatefulWidget {
  final VoidCallback onTap;

  const _CardAdicionarCursoHome({required this.onTap});

  @override
  State<_CardAdicionarCursoHome> createState() => _CardAdicionarCursoHomeState();
}

class _CardAdicionarCursoHomeState extends State<_CardAdicionarCursoHome> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 98,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _hover ? Colors.white.withValues(alpha: 0.05) : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _hover
                  ? Colors.white.withValues(alpha: 0.24)
                  : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.add_rounded,
                  size: 18,
                  color: _hover ? Colors.white : Colors.white60,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Adicionar curso',
                    style: GoogleFonts.inter(
                      color: _hover ? Colors.white : Colors.white60,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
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
