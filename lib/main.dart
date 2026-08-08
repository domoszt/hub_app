import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const HubApp());
}

enum CriterioOrdenacao { nome, data }
enum FiltroTipo { todos, videos, textos }

class EstatisticasProgresso {
  final double somaProgresso;
  final int totalArquivos;

  EstatisticasProgresso(this.somaProgresso, this.totalArquivos);
}

class HubApp extends StatelessWidget {
  const HubApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HUB',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF18181B),
        colorScheme: const ColorScheme.dark(
          primary: Colors.blueAccent,
          surface: Color(0xFF27272A),
        ),
        textTheme: GoogleFonts.interTextTheme(
          Theme.of(context).textTheme,
        ).apply(
          bodyColor: Colors.white70,
          displayColor: Colors.white,
        ),
      ),
      home: const LayoutPrincipal(),
    );
  }
}

class LayoutPrincipal extends StatefulWidget {
  const LayoutPrincipal({super.key});

  @override
  State<LayoutPrincipal> createState() => _LayoutPrincipalState();
}

class _LayoutPrincipalState extends State<LayoutPrincipal> {
  String? _caminhoRaiz;
  String? _caminhoPastaAtual;
  String? _nomePastaAtual;
  List<FileSystemEntity> _conteudoDaPasta = [];
  Map<String, dynamic> _dadosProgresso = {};
  
  Map<String, String> _anotacoesGlobais = {};
  
  // NOVO: Dicionário para guardar os cursos favoritos (Caminho -> Nome de Exibição)
  Map<String, String> _meusCursos = {};

  CriterioOrdenacao _criterioAtual = CriterioOrdenacao.nome;
  bool _ordemCrescente = true;
  FiltroTipo _filtroAtual = FiltroTipo.todos;

  @override
  void initState() {
    super.initState();
    _carregarAnotacoesGlobais();
    _carregarCursosGlobais(); // Inicia o carregamento dos atalhos
  }

  // =========================================================
  // MOTOR DE CURSOS (FAVORITOS)
  // =========================================================
  Future<File> get _arquivoCursos async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}${Platform.pathSeparator}hub_cursos.json');
  }

  Future<void> _carregarCursosGlobais() async {
    try {
      final file = await _arquivoCursos;
      if (await file.exists()) {
        final contents = await file.readAsString();
        if (contents.isNotEmpty) {
          setState(() {
            _meusCursos = Map<String, String>.from(jsonDecode(contents));
          });
        }
      }
    } catch (e) {
      debugPrint("Erro ao carregar cursos: $e");
    }
  }

  Future<void> _salvarCursosNoDisco() async {
    try {
      final file = await _arquivoCursos;
      await file.writeAsString(jsonEncode(_meusCursos));
    } catch (e) {
      debugPrint("Erro ao salvar cursos: $e");
    }
  }

  Future<void> _adicionarNovoCurso() async {
    final String? caminhoEscolhido = await getDirectoryPath(
      confirmButtonText: 'Selecionar Pasta do Curso',
    );

    if (caminhoEscolhido != null) {
      final nomeSugerido = caminhoEscolhido.split(Platform.pathSeparator).last;
      final controller = TextEditingController(text: nomeSugerido);

      if (!mounted) return;

      showDialog(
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
                  setState(() {
                    _meusCursos[caminhoEscolhido] = controller.text.trim().isEmpty 
                        ? nomeSugerido 
                        : controller.text.trim();
                  });
                  _salvarCursosNoDisco();
                  Navigator.pop(context);
                },
                child: const Text('Salvar Atalho', style: TextStyle(color: Colors.white)),
              ),
            ],
          );
        },
      );
    }
  }

  void _removerCurso(String caminho) {
    setState(() {
      _meusCursos.remove(caminho);
    });
    _salvarCursosNoDisco();
  }

  // =========================================================
  // MOTOR DE ANOTAÇÕES
  // =========================================================
  Future<File> get _arquivoAnotacoes async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}${Platform.pathSeparator}hub_anotacoes.json');
  }

  Future<void> _carregarAnotacoesGlobais() async {
    try {
      final file = await _arquivoAnotacoes;
      if (await file.exists()) {
        final contents = await file.readAsString();
        if (contents.isNotEmpty) {
          setState(() {
            _anotacoesGlobais = Map<String, String>.from(jsonDecode(contents));
          });
        }
      }
    } catch (e) {
      debugPrint("Erro ao carregar anotações: $e");
    }
  }

  Future<void> _salvarAnotacao(String caminhoAbsoluto, String texto) async {
    setState(() {
      if (texto.trim().isEmpty) {
        _anotacoesGlobais.remove(caminhoAbsoluto);
      } else {
        _anotacoesGlobais[caminhoAbsoluto] = texto;
      }
    });
    
    try {
      final file = await _arquivoAnotacoes;
      await file.writeAsString(jsonEncode(_anotacoesGlobais));
    } catch (e) {
      debugPrint("Erro ao salvar anotação: $e");
    }
  }

  void _abrirPainelAnotacao(String caminhoAbsoluto, String nomeExibicao) {
    final controller = TextEditingController(text: _anotacoesGlobais[caminhoAbsoluto] ?? '');

    showDialog(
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
                  _limparExtensao(nomeExibicao),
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
                fillColor: Colors.black.withOpacity(0.2),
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
              onPressed: () {
                _salvarAnotacao(caminhoAbsoluto, controller.text);
                Navigator.pop(context);
              },
              child: const Text('Salvar Anotação', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  // =========================================================
  // MOTOR DE ARQUIVOS E NAVEGAÇÃO
  // =========================================================
  bool get _podeVoltar {
    if (_caminhoPastaAtual == null || _caminhoRaiz == null) return false;
    return _caminhoPastaAtual != _caminhoRaiz;
  }

  Future<void> _abrirDiretorio() async {
    final String? caminhoEscolhido = await getDirectoryPath(
      confirmButtonText: 'Escolher Pasta Workspace',
    );

    if (caminhoEscolhido != null) {
      setState(() {
        _caminhoRaiz = caminhoEscolhido;
      });
      _carregarPasta(caminhoEscolhido);
    }
  }

  Future<void> _carregarPasta(String caminho) async {
    final diretorio = Directory(caminho);
    
    // Atualiza a raiz se estiver abrindo algo via "Meus Cursos" que está fora da raiz atual
    if (_caminhoRaiz == null || !caminho.startsWith(_caminhoRaiz!)) {
      setState(() {
        _caminhoRaiz = caminho;
      });
    }
    
    final caminhoJson = '${diretorio.path}${Platform.pathSeparator}.progresso.json';
    final arquivoProgresso = File(caminhoJson);
    Map<String, dynamic> dadosCarregados = {};

    if (!arquivoProgresso.existsSync()) {
      dadosCarregados = {"arquivos": {}};
      arquivoProgresso.writeAsStringSync(jsonEncode(dadosCarregados));
      
      if (Platform.isWindows) {
        Process.runSync('attrib', ['+h', arquivoProgresso.path]);
      }
    } else {
      try {
        final conteudoJson = arquivoProgresso.readAsStringSync();
        if (conteudoJson.isNotEmpty) {
          dadosCarregados = jsonDecode(conteudoJson);
        }
      } catch (e) {
        debugPrint("Erro ao ler JSON: $e");
      }
    }

    if (!dadosCarregados.containsKey('arquivos')) {
      dadosCarregados['arquivos'] = {};
    }

    final conteudoBruto = diretorio.listSync();
    final conteudoFiltrado = conteudoBruto.where((entidade) {
      final nome = entidade.path.split(Platform.pathSeparator).last;
      return !nome.startsWith('.');
    }).toList();

    setState(() {
      _caminhoPastaAtual = caminho;
      _nomePastaAtual = caminho.split(Platform.pathSeparator).last;
      _conteudoDaPasta = conteudoFiltrado;
      _dadosProgresso = dadosCarregados;
      _aplicarOrdenacao();
    });
  }

  int _comparacaoNatural(String a, String b) {
    final exp = RegExp(r'(\d+)|([^\d]+)');
    final matchesA = exp.allMatches(a).map((m) => m.group(0)!).toList();
    final matchesB = exp.allMatches(b).map((m) => m.group(0)!).toList();

    for (var i = 0; i < matchesA.length && i < matchesB.length; i++) {
      final partA = matchesA[i];
      final partB = matchesB[i];

      final numA = int.tryParse(partA);
      final numB = int.tryParse(partB);

      if (numA != null && numB != null) {
        final cmp = numA.compareTo(numB);
        if (cmp != 0) return cmp;
      } else {
        final cmp = partA.compareTo(partB);
        if (cmp != 0) return cmp;
      }
    }
    return matchesA.length.compareTo(matchesB.length);
  }

  void _aplicarOrdenacao() {
    _conteudoDaPasta.sort((a, b) {
      if (a is Directory && b is File) return -1;
      if (a is File && b is Directory) return 1;

      int comparacao = 0;
      if (_criterioAtual == CriterioOrdenacao.nome) {
        final nomeA = a.path.split(Platform.pathSeparator).last.toLowerCase();
        final nomeB = b.path.split(Platform.pathSeparator).last.toLowerCase();
        comparacao = _comparacaoNatural(nomeA, nomeB);
      } else if (_criterioAtual == CriterioOrdenacao.data) {
        final dataA = a.statSync().modified;
        final dataB = b.statSync().modified;
        comparacao = dataA.compareTo(dataB);
      }

      return _ordemCrescente ? comparacao : -comparacao;
    });
  }

  Future<void> _salvarProgressoNoDisco() async {
    if (_caminhoPastaAtual == null) return;
    
    final caminhoJson = '$_caminhoPastaAtual${Platform.pathSeparator}.progresso.json';
    final arquivoProgresso = File(caminhoJson);
    
    try {
      if (Platform.isWindows && arquivoProgresso.existsSync()) {
        Process.runSync('attrib', ['-h', arquivoProgresso.path]);
      }
      
      arquivoProgresso.writeAsStringSync(jsonEncode(_dadosProgresso));
      
      if (Platform.isWindows) {
        Process.runSync('attrib', ['+h', arquivoProgresso.path]);
      }
    } catch (e) {
      debugPrint("Erro ao salvar progresso: $e");
    }
  }

  void _atualizarProgresso(String nomeArquivo, double novoProgresso, bool concluido) {
    setState(() {
      _dadosProgresso['arquivos'][nomeArquivo] = {
        'progresso': novoProgresso,
        'concluido': concluido,
      };
    });
    _salvarProgressoNoDisco();
  }

  EstatisticasProgresso _obterEstatisticasRecursivas(Directory diretorio) {
    int totalArquivos = 0;
    double somaProgresso = 0.0;

    try {
      final caminhoJson = '${diretorio.path}${Platform.pathSeparator}.progresso.json';
      final arquivoProgresso = File(caminhoJson);
      
      Map<String, dynamic> dados = {};
      if (arquivoProgresso.existsSync()) {
        final conteudoJson = arquivoProgresso.readAsStringSync();
        if (conteudoJson.isNotEmpty) {
          dados = jsonDecode(conteudoJson);
        }
      }
      
      final arquivosNoJson = dados['arquivos'] as Map<String, dynamic>? ?? {};
      final conteudo = diretorio.listSync();

      for (var entidade in conteudo) {
        final nome = entidade.path.split(Platform.pathSeparator).last;
        if (nome.startsWith('.')) continue;

        if (entidade is File) {
          totalArquivos++;
          if (arquivosNoJson.containsKey(nome)) {
            somaProgresso += (arquivosNoJson[nome]['progresso'] ?? 0.0).toDouble();
          }
        } else if (entidade is Directory) {
          final statsFilho = _obterEstatisticasRecursivas(entidade);
          totalArquivos += statsFilho.totalArquivos;
          somaProgresso += statsFilho.somaProgresso;
        }
      }
    } catch (e) {
      // Ignora pastas protegidas do sistema
    }

    return EstatisticasProgresso(somaProgresso, totalArquivos);
  }

  void _abrirPainelProgresso(String nomeArquivo, double progressoAtual, bool concluidoAtual) {
    double progressoTemporario = progressoAtual;
    bool concluidoTemporario = concluidoAtual;

    showDialog(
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
                    _limparExtensao(nomeArquivo),
                    style: const TextStyle(color: Colors.white70, fontSize: 14),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Text(
                        '${(progressoTemporario * 100).toInt()}%',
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
                              progressoTemporario = valor;
                              concluidoTemporario = (valor == 1.0);
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SwitchListTile(
                    title: const Text('Marcar como concluído'),
                    activeColor: Colors.green,
                    value: concluidoTemporario,
                    onChanged: (valor) {
                      setStateDialog(() {
                        concluidoTemporario = valor;
                        if (valor) progressoTemporario = 1.0;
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
                    _atualizarProgresso(nomeArquivo, progressoTemporario, concluidoTemporario);
                    Navigator.pop(context);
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

  List<Map<String, dynamic>> _construirArvore() {
    if (_caminhoRaiz == null || _caminhoPastaAtual == null) return [];
    
    List<Map<String, dynamic>> arvore = [];
    final rootName = _caminhoRaiz!.split(Platform.pathSeparator).last;
    arvore.add({'nome': rootName, 'caminho': _caminhoRaiz!, 'nivel': 0});
    
    if (_caminhoPastaAtual!.length > _caminhoRaiz!.length) {
      String relative = _caminhoPastaAtual!.substring(_caminhoRaiz!.length);
      if (relative.startsWith(Platform.pathSeparator)) {
        relative = relative.substring(1);
      }
      
      final parts = relative.split(Platform.pathSeparator);
      String currentPath = _caminhoRaiz!;
      
      for (int i = 0; i < parts.length; i++) {
        if (parts[i].isEmpty) continue;
        currentPath += Platform.pathSeparator + parts[i];
        arvore.add({'nome': parts[i], 'caminho': currentPath, 'nivel': i + 1});
      }
    }
    
    return arvore;
  }

  String _limparExtensao(String nome) {
    if (nome.contains('.')) {
      return nome.substring(0, nome.lastIndexOf('.'));
    }
    return nome;
  }

  bool _eVideo(String nome) {
    final ext = nome.toLowerCase();
    return ext.endsWith('.mp4') || ext.endsWith('.mkv') || ext.endsWith('.avi') || ext.endsWith('.mov');
  }

  bool _eTexto(String nome) {
    final ext = nome.toLowerCase();
    return ext.endsWith('.pdf') || ext.endsWith('.txt') || ext.endsWith('.epub');
  }

  List<FileSystemEntity> get _conteudoFiltrado {
    if (_filtroAtual == FiltroTipo.todos) return _conteudoDaPasta;

    return _conteudoDaPasta.where((entidade) {
      if (entidade is Directory) return true;
      final nome = entidade.path.split(Platform.pathSeparator).last;
      if (_filtroAtual == FiltroTipo.videos) return _eVideo(nome);
      if (_filtroAtual == FiltroTipo.textos) return _eTexto(nome);
      return true;
    }).toList();
  }

  Widget _buildFiltroBotao(String texto, IconData icone, FiltroTipo tipo) {
    final isSelected = _filtroAtual == tipo;
    return Material(
      color: isSelected ? Colors.white.withOpacity(0.08) : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          setState(() {
            _filtroAtual = tipo;
          });
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 8.0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icone,
                size: 16,
                color: isSelected ? Colors.white : Colors.white38,
              ),
              const SizedBox(width: 8),
              Text(
                texto,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected ? Colors.white : Colors.white38,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final arvore = _construirArvore();
    final listaExibicao = _conteudoFiltrado;
    
    double progressoGlobal = 0.0;
    int porcentagemGlobal = 0;
    bool temArquivosDeep = false;

    if (_caminhoPastaAtual != null) {
      final statsGlobais = _obterEstatisticasRecursivas(Directory(_caminhoPastaAtual!));
      if (statsGlobais.totalArquivos > 0) {
        temArquivosDeep = true;
        progressoGlobal = statsGlobais.somaProgresso / statsGlobais.totalArquivos;
        porcentagemGlobal = (progressoGlobal * 100).toInt();
      }
    }

    return Scaffold(
      body: Row(
        children: [
          Container(
            width: 280,
            color: Theme.of(context).colorScheme.surface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.all(24.0),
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
                    ],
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
                          color: Colors.white38,
                          letterSpacing: 1.2,
                        ),
                      ),
                      InkWell(
                        onTap: _adicionarNovoCurso,
                        borderRadius: BorderRadius.circular(4),
                        child: const Icon(Icons.add_rounded, color: Colors.white54, size: 18),
                      ),
                    ],
                  ),
                ),
                
                if (_meusCursos.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24.0, vertical: 8.0),
                    child: Text(
                      'Nenhum curso favoritado',
                      style: TextStyle(color: Colors.white24, fontSize: 13),
                    ),
                  )
                else
                  Expanded(
                    flex: 1,
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 0),
                      itemCount: _meusCursos.length,
                      itemBuilder: (context, index) {
                        final caminho = _meusCursos.keys.elementAt(index);
                        final nome = _meusCursos[caminho]!;
                        
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 24.0),
                          visualDensity: const VisualDensity(horizontal: 0, vertical: -4),
                          leading: const Icon(Icons.bookmark_rounded, color: Colors.blueAccent, size: 16),
                          title: Text(
                            nome,
                            style: GoogleFonts.inter(
                              color: Colors.white70,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.close_rounded, size: 14, color: Colors.white24),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () => _removerCurso(caminho),
                            tooltip: 'Remover atalho',
                          ),
                          onTap: () {
                            _carregarPasta(caminho);
                          },
                        );
                      },
                    ),
                  ),

                const Divider(color: Colors.white12, height: 1),
                // ========================================================

                const SizedBox(height: 16),
                
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0),
                  child: Text(
                    'EXPLORADOR',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.white38,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                
                const SizedBox(height: 8),
                
                if (arvore.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24.0, vertical: 8.0),
                    child: Text(
                      'Selecione um curso acima ou abra uma pasta local.',
                      style: TextStyle(color: Colors.white54, fontSize: 13),
                    ),
                  )
                else
                  Expanded(
                    flex: 1,
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: arvore.length,
                      itemBuilder: (context, index) {
                        final item = arvore[index];
                        final bool isAtivo = item['caminho'] == _caminhoPastaAtual;
                        
                        return InkWell(
                          onTap: () {
                            if (!isAtivo) _carregarPasta(item['caminho']);
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border(
                                left: BorderSide(
                                  color: isAtivo ? Colors.blueAccent : Colors.transparent,
                                  width: 3,
                                )
                              )
                            ),
                            padding: EdgeInsets.only(
                              left: 20.0 + (item['nivel'] * 16.0), 
                              top: 10, bottom: 10, right: 16
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isAtivo ? Icons.folder_open_rounded : Icons.folder_rounded,
                                  color: isAtivo ? Colors.blueAccent : Colors.white54,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    item['nome'],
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
                  
                const Divider(color: Colors.white12, height: 1),
                
                Padding(
                  padding: const EdgeInsets.fromLTRB(24.0, 16.0, 24.0, 16.0),
                  child: Text(
                    'ÚLTIMAS ANOTAÇÕES',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.white38,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                
                Expanded(
                  flex: 1,
                  child: _anotacoesGlobais.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 24.0),
                          child: Text(
                            'Nenhuma anotação criada',
                            style: TextStyle(color: Colors.white24, fontSize: 13),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 0),
                          itemCount: _anotacoesGlobais.length,
                          itemBuilder: (context, index) {
                            final chaveAnotacao = _anotacoesGlobais.keys.elementAt(_anotacoesGlobais.length - 1 - index);
                            final textoAnotacao = _anotacoesGlobais[chaveAnotacao]!;
                            final nomeArquivoAnotacao = chaveAnotacao.split(Platform.pathSeparator).last;

                            return InkWell(
                              onTap: () => _abrirPainelAnotacao(chaveAnotacao, nomeArquivoAnotacao),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 8.0),
                                padding: const EdgeInsets.all(12.0),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.03),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: Colors.white.withOpacity(0.05)),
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
                                            _limparExtensao(nomeArquivoAnotacao),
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
                                      style: const TextStyle(color: Colors.white54, fontSize: 11),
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
                
                // O botão de "Abrir Workspace" avulso foi rebaixado para o rodapé ou removido 
                // para incentivar o uso dos cursos, mas mantive um botão rápido embaixo se precisar.
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: ElevatedButton.icon(
                    onPressed: _abrirDiretorio,
                    icon: const Icon(Icons.folder_open_rounded, size: 16),
                    label: const Text('Navegar Manualmente', style: TextStyle(fontSize: 12)),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 40),
                      backgroundColor: Colors.white.withOpacity(0.05),
                      foregroundColor: Colors.white54,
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

          // PAINEL DIREITO MANTIDO EXATAMENTE IGUAL
          Expanded(
            child: Container(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: _caminhoPastaAtual == null 
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.bookmark_add_outlined, size: 64, color: Colors.white.withOpacity(0.1)),
                        const SizedBox(height: 16),
                        Text(
                          'HUB de Estudos',
                          style: GoogleFonts.inter(
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                            color: Colors.white54,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Adicione seus cursos favoritos na barra lateral para começar.',
                          style: TextStyle(color: Colors.white38),
                        ),
                      ],
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(32.0, 32.0, 32.0, 16.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                IconButton(
                                  icon: Icon(Icons.arrow_back_rounded, color: _podeVoltar ? Colors.white70 : Colors.white24),
                                  tooltip: _podeVoltar ? 'Voltar nível' : 'Você está na raiz',
                                  onPressed: _podeVoltar ? () {
                                    final pastaPai = Directory(_caminhoPastaAtual!).parent.path;
                                    _carregarPasta(pastaPai);
                                  } : null,
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.white.withOpacity(0.05),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Text(
                                    _nomePastaAtual!,
                                    style: GoogleFonts.inter(
                                      fontSize: 28,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                
                                Tooltip(
                                  message: 'Inverter Ordem',
                                  child: IconButton(
                                    icon: Icon(
                                      _ordemCrescente ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                                      color: Colors.white70,
                                      size: 20,
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _ordemCrescente = !_ordemCrescente;
                                        _aplicarOrdenacao();
                                      });
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                PopupMenuButton<CriterioOrdenacao>(
                                  icon: const Icon(Icons.sort_rounded, color: Colors.white70),
                                  tooltip: 'Ordenar por',
                                  color: Theme.of(context).colorScheme.surface,
                                  onSelected: (CriterioOrdenacao criterio) {
                                    setState(() {
                                      _criterioAtual = criterio;
                                      _aplicarOrdenacao();
                                    });
                                  },
                                  itemBuilder: (BuildContext context) => <PopupMenuEntry<CriterioOrdenacao>>[
                                    PopupMenuItem<CriterioOrdenacao>(
                                      value: CriterioOrdenacao.nome,
                                      child: Text(
                                        'Nome',
                                        style: TextStyle(
                                          color: _criterioAtual == CriterioOrdenacao.nome ? Colors.blueAccent : Colors.white,
                                          fontWeight: _criterioAtual == CriterioOrdenacao.nome ? FontWeight.bold : FontWeight.normal,
                                        ),
                                      ),
                                    ),
                                    PopupMenuItem<CriterioOrdenacao>(
                                      value: CriterioOrdenacao.data,
                                      child: Text(
                                        'Data de Modificação',
                                        style: TextStyle(
                                          color: _criterioAtual == CriterioOrdenacao.data ? Colors.blueAccent : Colors.white,
                                          fontWeight: _criterioAtual == CriterioOrdenacao.data ? FontWeight.bold : FontWeight.normal,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 20),
                            Row(
                              children: [
                                _buildFiltroBotao('Todos', Icons.apps_rounded, FiltroTipo.todos),
                                const SizedBox(width: 4),
                                _buildFiltroBotao('Vídeos', Icons.play_circle_outline_rounded, FiltroTipo.videos),
                                const SizedBox(width: 4),
                                _buildFiltroBotao('Textos', Icons.picture_as_pdf_outlined, FiltroTipo.textos),
                              ],
                            ),
                            
                            if (temArquivosDeep) ...[
                              const SizedBox(height: 24),
                              Container(
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.surface,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: porcentagemGlobal == 100 
                                      ? Colors.green.withOpacity(0.3) 
                                      : Colors.white.withOpacity(0.05)
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          'Progresso da Pasta Atual',
                                          style: GoogleFonts.inter(
                                            color: Colors.white70,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 14,
                                          ),
                                        ),
                                        Text(
                                          '$porcentagemGlobal%',
                                          style: GoogleFonts.inter(
                                            color: porcentagemGlobal == 100 ? Colors.green : Colors.blueAccent,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 16,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: LinearProgressIndicator(
                                        value: progressoGlobal,
                                        backgroundColor: Colors.white.withOpacity(0.05),
                                        valueColor: AlwaysStoppedAnimation<Color>(
                                          porcentagemGlobal == 100 ? Colors.green : Colors.blueAccent,
                                        ),
                                        minHeight: 8,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ]
                          ],
                        ),
                      ),
                      
                      Expanded(
                        child: ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 32.0),
                          itemCount: listaExibicao.length,
                          itemBuilder: (context, index) {
                            final arquivo = listaExibicao[index];
                            final nomeArquivoCompleto = arquivo.path.split(Platform.pathSeparator).last;
                            final isPasta = arquivo is Directory;
                            
                            double progressoReal = 0.0;
                            bool concluidoReal = false;

                            if (isPasta) {
                              final statsFilha = _obterEstatisticasRecursivas(arquivo);
                              if (statsFilha.totalArquivos > 0) {
                                progressoReal = statsFilha.somaProgresso / statsFilha.totalArquivos;
                                concluidoReal = progressoReal == 1.0;
                              }
                            } else {
                              final dadosArquivo = _dadosProgresso['arquivos'][nomeArquivoCompleto];
                              if (dadosArquivo != null) {
                                progressoReal = (dadosArquivo['progresso'] ?? 0.0).toDouble();
                                concluidoReal = dadosArquivo['concluido'] ?? false;
                              }
                            }

                            return _ItemArquivo(
                              nomeCompleto: nomeArquivoCompleto,
                              nomeExibicao: isPasta ? nomeArquivoCompleto : _limparExtensao(nomeArquivoCompleto),
                              isPasta: isPasta,
                              eVideo: _eVideo(nomeArquivoCompleto),
                              eTexto: _eTexto(nomeArquivoCompleto),
                              progresso: progressoReal,
                              concluido: concluidoReal,
                              temAnotacao: _anotacoesGlobais.containsKey(arquivo.path),
                              onTap: isPasta 
                                ? () {
                                    _carregarPasta(arquivo.path);
                                  } 
                                : () {
                                    Process.run('explorer', [arquivo.path]);
                                  },
                              onEditProgresso: isPasta ? null : () {
                                _abrirPainelProgresso(nomeArquivoCompleto, progressoReal, concluidoReal);
                              },
                              onToggleConcluido: isPasta ? null : () {
                                _atualizarProgresso(nomeArquivoCompleto, concluidoReal ? 0.0 : 1.0, !concluidoReal);
                              },
                              onEditAnotacao: isPasta ? null : () {
                                _abrirPainelAnotacao(arquivo.path, nomeArquivoCompleto);
                              },
                            );
                          },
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

class _ItemArquivo extends StatelessWidget {
  final String nomeCompleto;
  final String nomeExibicao;
  final bool isPasta;
  final bool eVideo;
  final bool eTexto;
  final double progresso;
  final bool concluido;
  final bool temAnotacao;
  final VoidCallback? onTap;
  final VoidCallback? onEditProgresso;
  final VoidCallback? onToggleConcluido;
  final VoidCallback? onEditAnotacao;

  const _ItemArquivo({
    required this.nomeCompleto,
    required this.nomeExibicao,
    required this.isPasta,
    this.eVideo = false,
    this.eTexto = false,
    this.progresso = 0.0,
    this.concluido = false,
    this.temAnotacao = false,
    this.onTap,
    this.onEditProgresso,
    this.onToggleConcluido,
    this.onEditAnotacao,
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

    return Container(
      margin: const EdgeInsets.only(bottom: 12.0),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface.withOpacity(0.4),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: concluido ? Colors.green.withOpacity(0.3) : Colors.white.withOpacity(0.05)
        ),
      ),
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
                        color: concluido ? Colors.white54 : Colors.white,
                        fontWeight: FontWeight.w500,
                        fontSize: 15,
                        decoration: concluido ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: progresso,
                              backgroundColor: Colors.white.withOpacity(0.05),
                              valueColor: AlwaysStoppedAnimation<Color>(
                                concluido ? Colors.green : Colors.blueAccent,
                              ),
                              minHeight: 6,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '${(progresso * 100).toInt()}%',
                          style: GoogleFonts.inter(
                            color: Colors.white54,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              
              if (!isPasta)
                Row(
                  children: [
                    IconButton(
                      icon: Icon(
                        temAnotacao ? Icons.note_alt_rounded : Icons.note_add_outlined,
                        size: 20, 
                        color: temAnotacao ? Colors.amber : Colors.white54,
                      ),
                      onPressed: onEditAnotacao,
                      tooltip: temAnotacao ? 'Ver Anotação' : 'Criar Anotação',
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_rounded, size: 20, color: Colors.white54),
                      onPressed: onEditProgresso,
                      tooltip: 'Ajustar Progresso',
                    ),
                    IconButton(
                      icon: Icon(
                        concluido ? Icons.check_circle : Icons.circle_outlined,
                        color: concluido ? Colors.green : Colors.white38,
                      ),
                      onPressed: onToggleConcluido,
                      tooltip: concluido ? 'Desmarcar' : 'Marcar como concluído',
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}