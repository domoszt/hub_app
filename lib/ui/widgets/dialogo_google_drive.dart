import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/item_explorador.dart';
import '../../services/google_auth_service.dart';
import '../../services/google_drive_service.dart';
import '../../services/sync_service.dart';

/// Pergunta ao usuário de onde deseja adicionar o curso: Computador ou Google Drive.
Future<OrigemItem?> mostrarDialogoEscolherFonteCurso(
  BuildContext context, {
  required bool driveConectado,
  String? emailDrive,
}) {
  return showDialog<OrigemItem>(
    context: context,
    builder: (context) {
      return AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(
          'Adicionar Curso',
          style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _OpcaoFonteCard(
                icone: Icons.computer_rounded,
                corIcone: Colors.blueAccent,
                titulo: 'Pasta do Computador',
                subtitulo: 'Arquivos locais no seu PC — funciona 100% offline.',
                onTap: () => Navigator.pop(context, OrigemItem.local),
              ),
              const SizedBox(height: 12),
              _OpcaoFonteCard(
                icone: Icons.cloud_outlined,
                corIcone: driveConectado ? Colors.green : Colors.amber,
                titulo: 'Google Drive',
                subtitulo: driveConectado
                    ? 'Conectado${emailDrive != null ? ' ($emailDrive)' : ''} — streaming + sync automático.'
                    : 'Conecte sua conta Google para assistir em streaming e sincronizar.',
                onTap: () => Navigator.pop(context, OrigemItem.googleDrive),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar', style: TextStyle(color: Colors.white54)),
          ),
        ],
      );
    },
  );
}

class _OpcaoFonteCard extends StatelessWidget {
  final IconData icone;
  final Color corIcone;
  final String titulo;
  final String subtitulo;
  final VoidCallback onTap;

  const _OpcaoFonteCard({
    required this.icone,
    required this.corIcone,
    required this.titulo,
    required this.subtitulo,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.04),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: corIcone.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icone, color: corIcone, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitulo,
                      style: GoogleFonts.inter(
                        color: Colors.white60,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white54, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

/// Modal unificado da Conta Google (Drive + Sincronização em nuvem).
/// Exibe login em 1 clique quando as credenciais estão embutidas no build,
/// ou campos de fallback caso o app tenha sido compilado sem `gdrive_config.json`.
/// Retorna `true` se o usuário terminou conectado.
Future<bool> mostrarDialogoConectarGoogleDrive(
  BuildContext context, {
  required GoogleAuthService authService,
  StatusSync statusSync = StatusSync.desconectado,
  DateTime? ultimoSync,
  Future<void> Function()? onSincronizarAgora,
}) async {
  final idController = TextEditingController(text: authService.sessaoAtual.clientId);
  final secretController = TextEditingController(text: authService.sessaoAtual.clientSecret);
  bool carregando = false;
  bool sincronizandoManual = false;
  String? erro;

  String formatarHora(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  try {
    final resultado = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            final conectado = authService.estaConectado;
            final email = authService.sessaoAtual.emailUsuario;
            final usarEmbutidas = authService.temCredenciaisEmbutidas;

            return PopScope(
              canPop: !sincronizandoManual,
              onPopInvokedWithResult: (didPop, _) {
                if (didPop && carregando) {
                  authService.cancelarConexaoAtual();
                }
              },
              child: AlertDialog(
              backgroundColor: Theme.of(context).colorScheme.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              title: Row(
                children: [
                  Icon(
                    conectado ? Icons.cloud_done_rounded : Icons.cloud_outlined,
                    color: conectado ? Colors.green : Colors.blueAccent,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Conta Google & Sync',
                    style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 18),
                  ),
                ],
              ),
              content: SizedBox(
                width: 500,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (conectado) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.green.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.green.withValues(alpha: 0.3)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.check_circle, color: Colors.green, size: 20),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      email != null
                                          ? 'Conectado como $email'
                                          : 'Conta Google conectada',
                                      style: GoogleFonts.inter(
                                        color: Colors.white,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                ultimoSync != null
                                    ? 'Última sincronização hoje às ${formatarHora(ultimoSync)} (Drive + progresso/anotações).'
                                    : (statusSync == StatusSync.erro
                                        ? 'Última tentativa de sincronização falhou. Verifique sua internet.'
                                        : 'Sincronização automática ativa entre Windows e Ubuntu.'),
                                style: const TextStyle(color: Colors.white70, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        if (onSincronizarAgora != null) ...[
                          const SizedBox(height: 14),
                          OutlinedButton.icon(
                            onPressed: sincronizandoManual
                                ? null
                                : () async {
                                    setStateDialog(() {
                                      sincronizandoManual = true;
                                      erro = null;
                                    });
                                      try {
                                        await onSincronizarAgora();
                                        if (context.mounted) {
                                          Navigator.pop(context, true);
                                        }
                                      } catch (e) {
                                        if (context.mounted) {
                                          setStateDialog(() {
                                            sincronizandoManual = false;
                                            erro = 'Falha ao sincronizar: $e';
                                          });
                                        }
                                      }
                                  },
                            icon: sincronizandoManual
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.sync_rounded, size: 17),
                            label: Text(
                              sincronizandoManual ? 'Sincronizando...' : 'Sincronizar agora',
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.blueAccent,
                              side: BorderSide(color: Colors.blueAccent.withValues(alpha: 0.4)),
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                      ] else if (usarEmbutidas) ...[
                        Text(
                          'Conecte sua conta Google para assistir cursos do Drive em streaming e sincronizar seu progresso e anotações automaticamente entre Windows e Ubuntu.',
                          style: GoogleFonts.inter(
                            color: Colors.white70,
                            fontSize: 13.5,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.lock_outline_rounded, color: Colors.white54, size: 17),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Seus arquivos do Drive são abertos em modo somente leitura. O progresso fica salvo na pasta oculta do app na sua própria conta Google.',
                                  style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.4),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else ...[
                        Text(
                          'Informe seu Client ID e Client Secret (App para computador) gerados gratuitamente no Google Cloud Console. Tudo fica salvo apenas no seu PC.',
                          style: GoogleFonts.inter(color: Colors.white70, fontSize: 13),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: idController,
                          enabled: !carregando,
                          style: const TextStyle(fontSize: 13, color: Colors.white),
                          decoration: const InputDecoration(
                            labelText: 'Client ID',
                            hintText: 'xxxx.apps.googleusercontent.com',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: secretController,
                          enabled: !carregando,
                          obscureText: true,
                          style: const TextStyle(fontSize: 13, color: Colors.white),
                          decoration: const InputDecoration(
                            labelText: 'Client Secret',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'Passo rápido: Google Cloud Console → Ativar "Google Drive API" → Tela de permissão OAuth → Credenciais → ID do cliente OAuth (App para computador).',
                            style: TextStyle(color: Colors.white54, fontSize: 11.5, height: 1.4),
                          ),
                        ),
                      ],
                      if (erro != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          erro!,
                          style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
                        ),
                      ],
                      if (carregando) ...[
                        const SizedBox(height: 16),
                        const Row(
                          children: [
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Aguardando autorização no navegador...',
                                style: TextStyle(color: Colors.white70, fontSize: 12.5),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                if (conectado)
                  TextButton(
                    onPressed: carregando || sincronizandoManual
                        ? null
                        : () async {
                            await authService.desconectar();
                            if (context.mounted) {
                              setStateDialog(() => erro = null);
                            }
                          },
                    child: const Text('Desconectar', style: TextStyle(color: Colors.redAccent)),
                  ),
                TextButton(
                  onPressed: sincronizandoManual
                      ? null
                      : () async {
                          if (carregando) {
                            await authService.cancelarConexaoAtual();
                          }
                          if (context.mounted) {
                            Navigator.pop(context, authService.estaConectado);
                          }
                        },
                  child: Text(
                    conectado ? 'Fechar' : 'Cancelar',
                    style: const TextStyle(color: Colors.white54),
                  ),
                ),
                if (!conectado)
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blueAccent,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: carregando
                        ? null
                        : () async {
                            if (!usarEmbutidas) {
                              final cid = idController.text.trim();
                              final csec = secretController.text.trim();
                              if (cid.isEmpty || csec.isEmpty) {
                                setStateDialog(() {
                                  erro = 'Preencha o Client ID e o Client Secret.';
                                });
                                return;
                              }
                              setStateDialog(() {
                                carregando = true;
                                erro = null;
                              });
                              try {
                                await authService.salvarCredenciais(
                                  clientId: cid,
                                  clientSecret: csec,
                                );
                                await authService.conectarViaNavegador();
                                if (context.mounted) {
                                  Navigator.pop(context, true);
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  setStateDialog(() {
                                    carregando = false;
                                    erro = '$e';
                                  });
                                }
                              }
                              return;
                            }

                            setStateDialog(() {
                              carregando = true;
                              erro = null;
                            });
                            try {
                              await authService.conectarViaNavegador();
                              if (context.mounted) {
                                Navigator.pop(context, true);
                              }
                            } catch (e) {
                              if (context.mounted) {
                                setStateDialog(() {
                                  carregando = false;
                                  erro = '$e';
                                });
                              }
                            }
                          },
                    icon: const Icon(Icons.login_rounded, size: 17),
                    label: const Text('Conectar com Google'),
                  ),
              ],
            ),
            );
          },
        );
      },
    );
    return resultado ?? authService.estaConectado;
  } finally {
    idController.dispose();
    secretController.dispose();
  }
}

/// Navegador/seletor de pastas do Google Drive dentro do próprio HUB App.
/// Reutilizado tanto para adicionar cursos do Drive quanto para vincular um curso local ao Drive.
Future<ItemExplorador?> mostrarSeletorPastaGoogleDrive(
  BuildContext context, {
  required GoogleDriveService driveService,
  String titulo = 'Escolher Pasta do Google Drive',
  String textoConfirmar = 'Selecionar esta pasta',
}) {
  return showDialog<ItemExplorador>(
    context: context,
    builder: (context) => _SeletorPastaDriveDialog(
      driveService: driveService,
      titulo: titulo,
      textoConfirmar: textoConfirmar,
    ),
  );
}

class _SeletorPastaDriveDialog extends StatefulWidget {
  final GoogleDriveService driveService;
  final String titulo;
  final String textoConfirmar;

  const _SeletorPastaDriveDialog({
    required this.driveService,
    required this.titulo,
    required this.textoConfirmar,
  });

  @override
  State<_SeletorPastaDriveDialog> createState() => _SeletorPastaDriveDialogState();
}

class _SeletorPastaDriveDialogState extends State<_SeletorPastaDriveDialog> {
  bool _compartilhados = false;
  bool _carregando = true;
  int _versao = 0;
  String? _erro;
  List<ItemExplorador> _pastasVisiveis = [];
  final List<ItemExplorador> _pilha = [];

  ItemExplorador? get _pastaAtual => _pilha.isEmpty ? null : _pilha.last;

  @override
  void initState() {
    super.initState();
    _carregarNivelAtual();
  }

  Future<void> _carregarNivelAtual() async {
    final versao = ++_versao;
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final List<ItemExplorador> itens;
      if (_pastaAtual == null) {
        itens = await widget.driveService.listarPastasRaiz(
          compartilhadosComigo: _compartilhados,
        );
      } else {
        final todos = await widget.driveService.listarPasta(_pastaAtual!.chave);
        itens = todos.where((i) => i.isPasta).toList();
      }
      if (!mounted || versao != _versao) return;
      setState(() {
        _pastasVisiveis = itens;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted || versao != _versao) return;
      setState(() {
        _erro = '$e';
        _carregando = false;
      });
    }
  }

  void _alternarAba(bool compartilhados) {
    if (_compartilhados == compartilhados) return;
    setState(() {
      _compartilhados = compartilhados;
      _pilha.clear();
    });
    _carregarNivelAtual();
  }

  void _entrarPasta(ItemExplorador pasta) {
    setState(() => _pilha.add(pasta));
    _carregarNivelAtual();
  }

  void _voltar() {
    if (_pilha.isEmpty) return;
    setState(() => _pilha.removeLast());
    _carregarNivelAtual();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Row(
        children: [
          const Icon(Icons.cloud_outlined, color: Colors.blueAccent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              widget.titulo,
              style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 17),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        height: 400,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ChoiceChip(
                  label: const Text('Meu Drive'),
                  selected: !_compartilhados,
                  onSelected: (_) => _alternarAba(false),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Compartilhados comigo'),
                  selected: _compartilhados,
                  onSelected: (_) => _alternarAba(true),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (_pilha.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    tooltip: 'Voltar',
                    onPressed: _voltar,
                  ),
                Expanded(
                  child: Text(
                    _pilha.isEmpty
                        ? (_compartilhados ? 'Compartilhados comigo' : 'Meu Drive')
                        : _pilha.map((p) => p.nome).join(' / '),
                    style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const Divider(color: Colors.white12, height: 12),
            Expanded(
              child: _carregando
                  ? const Center(child: CircularProgressIndicator())
                  : _erro != null
                      ? Center(
                          child: Text(
                            _erro!,
                            style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                            textAlign: TextAlign.center,
                          ),
                        )
                      : _pastasVisiveis.isEmpty
                          ? const Center(
                              child: Text(
                                'Nenhuma subpasta aqui.\nVocê pode selecionar a pasta atual abaixo.',
                                style: TextStyle(color: Colors.white54, fontSize: 13),
                                textAlign: TextAlign.center,
                              ),
                            )
                          : ListView.builder(
                              itemCount: _pastasVisiveis.length,
                              itemBuilder: (context, index) {
                                final pasta = _pastasVisiveis[index];
                                return ListTile(
                                  dense: true,
                                  leading: const Icon(
                                    Icons.folder_rounded,
                                    color: Colors.amber,
                                    size: 20,
                                  ),
                                  title: Text(
                                    pasta.nome,
                                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: TextButton(
                                    onPressed: () => Navigator.pop(context, pasta),
                                    child: const Text('Escolher'),
                                  ),
                                  onTap: () => _entrarPasta(pasta),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar', style: TextStyle(color: Colors.white54)),
        ),
        if (_pastaAtual != null)
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blueAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, _pastaAtual),
            icon: const Icon(Icons.check_rounded, size: 17),
            label: Text(widget.textoConfirmar),
          ),
      ],
    );
  }
}
