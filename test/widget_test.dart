import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hub_app/main.dart';
import 'package:hub_app/models/item_explorador.dart';
import 'package:hub_app/services/armazenamento_service.dart';
import 'package:hub_app/services/explorador_service.dart';
import 'package:hub_app/services/google_auth_service.dart';
import 'package:hub_app/services/google_drive_service.dart';
import 'package:hub_app/services/sync_service.dart';
import 'package:hub_app/ui/screens/layout_principal.dart';
import 'package:hub_app/ui/widgets/dialogos_hub.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String docsPath;

  _FakePathProvider(this.docsPath);

  @override
  Future<String?> getApplicationDocumentsPath() async => docsPath;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('HubApp — Landing Page, fluxos reais e persistência interna', () {
    late Directory tempRoot;
    late Directory fakeDocs;
    late Directory courseDir;

    setUp(() {
      tempRoot = Directory.systemTemp.createTempSync('hub_app_widget_test_');
      fakeDocs = Directory('${tempRoot.path}${Platform.pathSeparator}docs')..createSync();
      courseDir = Directory('${tempRoot.path}${Platform.pathSeparator}Direito Constitucional')..createSync();
      PathProviderPlatform.instance = _FakePathProvider(fakeDocs.path);
    });

    tearDown(() async {
      await Future.delayed(const Duration(milliseconds: 100));
      if (tempRoot.existsSync()) {
        try {
          tempRoot.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    testWidgets('CA-02: renderiza Landing Page de 1º uso sem sidebar e sem exceções', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        await tester.pumpWidget(const HubApp());
        await Future.delayed(const Duration(milliseconds: 150));
      });
      await tester.pumpAndSettle();

      expect(find.text('HUB'), findsOneWidget);
      expect(find.text('Bem-vindo ao seu HUB de Estudos'), findsOneWidget);
      expect(find.text('Adicionar Curso'), findsOneWidget);
      expect(find.text('Abrir Pasta Local'), findsOneWidget);
      expect(find.text('CONTINUAR DE ONDE PAROU'), findsNothing);
      expect(find.text('MEUS CURSOS'), findsNothing);
    });

    testWidgets('abre curso pela Landing Page, salva progresso internamente e NÃO cria .progresso.json', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final videoFile = File('${courseDir.path}${Platform.pathSeparator}Aula 01 - Intro.mp4')..writeAsStringSync('');
      File('${fakeDocs.path}${Platform.pathSeparator}hub_cursos.json').writeAsStringSync(
        jsonEncode({courseDir.path: 'Curso Teste'}),
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(const HubApp());
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      expect(find.text('SEUS CURSOS'), findsOneWidget);
      expect(find.text('Curso Teste'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.text('Curso Teste'));
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      expect(find.text('Aula 01 - Intro'), findsWidgets);

      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Marcar como concluído'));
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      // Não polui a pasta do curso
      final legado = File('${courseDir.path}${Platform.pathSeparator}.progresso.json');
      expect(legado.existsSync(), isFalse);

      // Persiste internamente em hub_progresso.json
      final interno = File('${fakeDocs.path}${Platform.pathSeparator}hub_progresso.json');
      expect(interno.existsSync(), isTrue);
      final jsonSalvo = jsonDecode(interno.readAsStringSync()) as Map<String, dynamic>;
      final chave = ExploradorService.normalizarCaminho(videoFile.path);
      expect(jsonSalvo.containsKey(chave), isTrue);
      expect((jsonSalvo[chave] as Map)['progresso'], 1.0);
      expect((jsonSalvo[chave] as Map)['concluido'], isTrue);
    });

    testWidgets('CA-06: pasta removida em hub_estado.json não quebra e clicar em curso apagado exibe SnackBar', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final pastaInexistente = '${tempRoot.path}${Platform.pathSeparator}Pasta_Removida';
      File('${fakeDocs.path}${Platform.pathSeparator}hub_cursos.json').writeAsStringSync(
        jsonEncode({pastaInexistente: 'Curso Removido'}),
      );
      File('${fakeDocs.path}${Platform.pathSeparator}hub_estado.json').writeAsStringSync(
        jsonEncode({'ultimaPastaAberta': pastaInexistente}),
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(const HubApp());
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      expect(find.text('CONTINUAR DE ONDE PAROU'), findsNothing);

      await tester.runAsync(() async {
        await tester.tap(find.text('Curso Removido'));
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.textContaining('Pasta não encontrada'), findsOneWidget);
    });

    testWidgets('desmarcar concluído no modal de progresso reseta 100% para 0%', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final videoFile = File('${courseDir.path}${Platform.pathSeparator}Aula 01.mp4')..writeAsStringSync('');
      File('${fakeDocs.path}${Platform.pathSeparator}hub_cursos.json').writeAsStringSync(
        jsonEncode({courseDir.path: 'Curso Modal'}),
      );
      File('${fakeDocs.path}${Platform.pathSeparator}hub_progresso.json').writeAsStringSync(
        jsonEncode({
          ExploradorService.normalizarCaminho(videoFile.path): {'progresso': 1.0, 'concluido': true},
        }),
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(const HubApp());
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.text('Curso Modal'));
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Ajustar Progresso'));
      await tester.pumpAndSettle();

      expect(find.text('Atualizar Progresso'), findsOneWidget);
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();

      expect(find.text('0%'), findsOneWidget);

      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async => Future.delayed(const Duration(milliseconds: 250)));
      await tester.pump();

      final interno = File('${fakeDocs.path}${Platform.pathSeparator}hub_progresso.json');
      final jsonSalvo = jsonDecode(interno.readAsStringSync()) as Map<String, dynamic>;
      final registro = jsonSalvo[ExploradorService.normalizarCaminho(videoFile.path)] as Map<String, dynamic>;
      expect(registro['progresso'], 0.0);
      expect(registro['concluido'], isFalse);
    });

    testWidgets('exibe estado vazio para pasta vazia e filtro sem resultados com botão Limpar filtro', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final pastaVazia = Directory('${tempRoot.path}${Platform.pathSeparator}Vazia')..createSync();
      File('${courseDir.path}${Platform.pathSeparator}Apostila.pdf').writeAsStringSync('');
      File('${fakeDocs.path}${Platform.pathSeparator}hub_cursos.json').writeAsStringSync(
        jsonEncode({
          pastaVazia.path: 'Curso Vazio',
          courseDir.path: 'Curso So PDF',
        }),
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(const HubApp());
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.text('Curso Vazio'));
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();
      expect(find.text('Esta pasta está vazia'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.text('Curso So PDF'));
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();
      expect(find.text('Apostila'), findsWidgets);

      await tester.tap(find.text('Vídeos'));
      await tester.pump();
      expect(find.text('Nenhum item corresponde ao filtro atual'), findsOneWidget);

      await tester.tap(find.text('Limpar filtro'));
      await tester.pump();
      expect(find.text('Apostila'), findsWidgets);
    });

    testWidgets('remover curso na sidebar exibe SnackBar com Desfazer e restaura o atalho', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      File('${fakeDocs.path}${Platform.pathSeparator}hub_cursos.json').writeAsStringSync(
        jsonEncode({courseDir.path: 'Curso Removivel'}),
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(const HubApp());
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.text('Curso Removivel'));
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();
      expect(find.text('MEUS CURSOS'), findsOneWidget);

      await tester.tap(find.byTooltip('Opções do curso'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Remover atalho'));
        await Future.delayed(const Duration(milliseconds: 150));
      });
      await tester.pumpAndSettle();

      expect(find.text('Curso Removivel'), findsNothing);
      expect(find.text('Desfazer'), findsOneWidget);

      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async => Future.delayed(const Duration(milliseconds: 150)));
      await tester.pump();

      expect(find.text('Curso Removivel'), findsOneWidget);
    });

    testWidgets('janela mínima 900x600 renderiza SidebarHub com cursos e anotações sem overflow', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sub1 = Directory('${courseDir.path}${Platform.pathSeparator}Mod 1')..createSync();
      final sub2 = Directory('${sub1.path}${Platform.pathSeparator}Sub 1')..createSync();
      final aula = File('${sub2.path}${Platform.pathSeparator}Aula 01.mp4')..writeAsStringSync('');

      final cursos = <String, String>{
        for (var i = 1; i <= 6; i++)
          '${courseDir.path}${i == 1 ? '' : '_$i'}': 'Curso Exemplo $i',
      };
      File('${fakeDocs.path}${Platform.pathSeparator}hub_cursos.json').writeAsStringSync(
        jsonEncode(cursos),
      );
      File('${fakeDocs.path}${Platform.pathSeparator}hub_anotacoes.json').writeAsStringSync(
        jsonEncode({
          ExploradorService.normalizarCaminho(aula.path): 'Anotação de revisão',
        }),
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(const HubApp());
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.text('Curso Exemplo 1'));
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      expect(find.text('MEUS CURSOS'), findsOneWidget);
      expect(find.text('EXPLORADOR'), findsOneWidget);
      expect(find.text('ÚLTIMAS ANOTAÇÕES'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Landing Page recorrente: abre na Home, retoma módulo, testa filtros/módulo e volta ao Início', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final moduloDir = Directory('${courseDir.path}${Platform.pathSeparator}Modulo 01')..createSync();
      final aulaMod = File('${moduloDir.path}${Platform.pathSeparator}Aula Mod 01.mp4')..writeAsStringSync('');
      final aula1 = File('${courseDir.path}${Platform.pathSeparator}Aula 01 - Concluida.mp4')..writeAsStringSync('');
      final aula2 = File('${courseDir.path}${Platform.pathSeparator}Aula 02 - Pendente.mp4')..writeAsStringSync('');
      File('${courseDir.path}${Platform.pathSeparator}legenda.srt').writeAsStringSync('');

      File('${fakeDocs.path}${Platform.pathSeparator}hub_cursos.json').writeAsStringSync(
        jsonEncode({courseDir.path: 'Curso Completo'}),
      );
      File('${fakeDocs.path}${Platform.pathSeparator}hub_progresso.json').writeAsStringSync(
        jsonEncode({
          ExploradorService.normalizarCaminho(aula1.path): {'progresso': 1.0, 'concluido': true},
          ExploradorService.normalizarCaminho(aula2.path): {
            'progresso': 0.5,
            'concluido': false,
            'posicaoSegundos': 600,
            'duracaoSegundos': 1200,
          },
        }),
      );
      File('${fakeDocs.path}${Platform.pathSeparator}hub_estado.json').writeAsStringSync(
        jsonEncode({
          'ultimaPastaAberta': courseDir.path,
          'ultimoCursoRaiz': courseDir.path,
          'ultimaAulaAberta': aula2.path,
        }),
      );

      // CA-01: Abre na Landing Page (não salta direto para a lista de arquivos)
      await tester.runAsync(() async {
        await tester.pumpWidget(const HubApp());
        await Future.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();

      expect(find.text('CONTINUAR DE ONDE PAROU'), findsOneWidget);
      expect(find.text('Retomar aula'), findsOneWidget);
      expect(find.text('Abrir pasta do módulo'), findsOneWidget);
      expect(find.text('MEUS CURSOS'), findsNothing);

      // CA-03: Clica em "Abrir pasta do módulo" e entra no Explorador
      await tester.runAsync(() async {
        await tester.tap(find.text('Abrir pasta do módulo'));
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      expect(find.text('Direito Constitucional'), findsWidgets);
      expect(find.text('1 de 3 aulas'), findsOneWidget);
      expect(find.text('50%'), findsWidgets);
      expect(find.text('CONTINUAR DE ONDE PAREI'), findsOneWidget);

      // Filtros e busca
      await tester.tap(find.text('Não assistidas'));
      await tester.pump();
      expect(find.text('Aula 01 - Concluida'), findsNothing);
      expect(find.text('Aula 02 - Pendente'), findsWidgets);

      await tester.enterText(find.byType(TextField), 'Pendente');
      await tester.pump();
      expect(find.text('Modulo 01'), findsNothing);

      await tester.tap(find.byTooltip('Limpar busca'));
      await tester.pump();
      await tester.tap(find.text('Qualquer status'));
      await tester.pump();

      // Concluir módulo inteiro
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Marcar pasta como concluída'));
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      expect(find.text('2 de 3 aulas'), findsOneWidget);
      final interno = File('${fakeDocs.path}${Platform.pathSeparator}hub_progresso.json');
      final jsonSalvo = jsonDecode(interno.readAsStringSync()) as Map<String, dynamic>;
      expect((jsonSalvo[ExploradorService.normalizarCaminho(aulaMod.path)] as Map)['concluido'], isTrue);
      expect(find.byTooltip('Abrir no player externo'), findsNWidgets(2));

      // CA-05: Voltar para a Landing Page clicando no logo HUB da sidebar
      await tester.tap(find.byTooltip('Voltar para a tela inicial'));
      await tester.pumpAndSettle();

      expect(find.text('CONTINUAR DE ONDE PAROU'), findsOneWidget);
      expect(find.text('MEUS CURSOS'), findsNothing);
    });

    testWidgets('mostrarDialogoAnotacao insere minutagem atual e pula ao clicar no chip', (WidgetTester tester) async {
      Duration? tempoPulou;
      String? textoRetornado;

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  textoRetornado = await mostrarDialogoAnotacao(
                    context,
                    nomeExibicao: 'Aula 02 - Vetores.mp4',
                    textoInicial: 'Resumo inicial',
                    posicaoAtualVideo: const Duration(minutes: 14, seconds: 22),
                    onPularParaTempo: (t) => tempoPulou = t,
                  );
                },
                child: const Text('Abrir Modal'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir Modal'));
      await tester.pumpAndSettle();

      expect(find.text('+ Marcar [14:22]'), findsOneWidget);
      await tester.tap(find.text('+ Marcar [14:22]'));
      await tester.pump();

      expect(find.text('14:22'), findsOneWidget);
      await tester.tap(find.text('14:22'));
      await tester.pumpAndSettle();

      expect(tempoPulou, const Duration(minutes: 14, seconds: 22));
      expect(textoRetornado, contains('[14:22]'));
    });

    testWidgets('reapontar pasta movida preserva 100% do progresso e das anotações', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final pastaAntiga = '${tempRoot.path}${Platform.pathSeparator}Curso_Antigo';
      final pastaNova = Directory('${tempRoot.path}${Platform.pathSeparator}Curso_Movido')..createSync();
      final aulaNova = File('${pastaNova.path}${Platform.pathSeparator}Aula 01.mp4')..writeAsStringSync('');
      final aulaAntigaPath = ExploradorService.normalizarCaminho('$pastaAntiga${Platform.pathSeparator}Aula 01.mp4');

      File('${fakeDocs.path}${Platform.pathSeparator}hub_cursos.json').writeAsStringSync(
        jsonEncode({pastaAntiga: 'Curso Movido'}),
      );
      File('${fakeDocs.path}${Platform.pathSeparator}hub_progresso.json').writeAsStringSync(
        jsonEncode({
          aulaAntigaPath: {
            'progresso': 0.8,
            'concluido': false,
            'posicaoSegundos': 480,
            'duracaoSegundos': 600,
          },
        }),
      );
      File('${fakeDocs.path}${Platform.pathSeparator}hub_anotacoes.json').writeAsStringSync(
        jsonEncode({aulaAntigaPath: '[08:00] Ponto chave'}),
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: LayoutPrincipal(
              selecionarPasta: ({confirmButtonText}) async => pastaNova.path,
            ),
          ),
        );
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      // Clica no curso cuja pasta antiga não existe mais -> abre SnackBar com "Reapontar pasta"
      await tester.runAsync(() async {
        await tester.tap(find.text('Curso Movido'));
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      expect(find.text('Reapontar pasta'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.text('Reapontar pasta'));
        await Future.delayed(const Duration(milliseconds: 350));
      });
      await tester.pumpAndSettle();

      // Verifica que abriu a pasta nova com progresso 80% e anotação preservados
      expect(find.text('Aula 01'), findsWidgets);
      expect(find.text('80%'), findsWidgets);

      final chaveNova = ExploradorService.normalizarCaminho(aulaNova.path);
      final progSalvo = jsonDecode(
        File('${fakeDocs.path}${Platform.pathSeparator}hub_progresso.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final notasSalvas = jsonDecode(
        File('${fakeDocs.path}${Platform.pathSeparator}hub_anotacoes.json').readAsStringSync(),
      ) as Map<String, dynamic>;

      expect(progSalvo.containsKey(chaveNova), isTrue);
      expect((progSalvo[chaveNova] as Map)['progresso'], 0.8);
      expect(notasSalvas[chaveNova], '[08:00] Ponto chave');

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('CA-05: não trava na inicialização se hub_estado.json tiver gdrive:// desconectado',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      File('${fakeDocs.path}${Platform.pathSeparator}hub_estado.json').writeAsStringSync(
        jsonEncode({
          'ultimaPastaAberta': 'gdrive://folder/pasta_antiga',
          'ultimaAulaAberta': 'gdrive://file/aula_antiga',
          'velocidadeReproducao': 1.0,
        }),
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: LayoutPrincipal(
              armazenamentoService: ArmazenamentoService(
                obterDiretorioBase: () async => fakeDocs,
              ),
              googleAuthService: GoogleAuthService(
                obterDiretorioBase: () async => fakeDocs,
              ),
            ),
          ),
        );
        await Future.delayed(const Duration(milliseconds: 150));
      });
      await tester.pumpAndSettle();

      // Abre normalmente na tela inicial sem crash
      expect(find.text('Bem-vindo ao seu HUB de Estudos'), findsOneWidget);
    });

    testWidgets('CA-02/CA-03: curso do Google Drive sincroniza, exibe progresso, navega e volta nível',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      File('${fakeDocs.path}${Platform.pathSeparator}hub_gdrive_auth.json').writeAsStringSync(
        jsonEncode({
          'clientId': 'cid',
          'clientSecret': 'csec',
          'accessToken': 'tok_ui',
          'refreshToken': 'ref_ui',
          'expiresAt': DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String(),
          'emailUsuario': 'aluno.drive@gmail.com',
        }),
      );

      final mockHttp = MockClient((req) async {
        // SyncService (appDataFolder) entrega curso + progresso vindo de outro dispositivo
        if (req.method == 'GET' && req.url.queryParameters['spaces'] == 'appDataFolder') {
          return http.Response(
            jsonEncode({
              'files': [
                {'id': 'sync_ui_1', 'name': 'hub_app_sync_v2.json'},
              ],
            }),
            200,
          );
        }
        if (req.method == 'GET' && req.url.path.endsWith('/sync_ui_1')) {
          return http.Response(
            jsonEncode({
              'versao': 2,
              'cursosDrive': {
                criarChavePastaDrive('curso_cloud'): 'Curso Nuvem',
              },
              'progresso': {
                'sync://curso_cloud/01 Introducao.mp4': {
                  'progresso': 1.0,
                  'concluido': true,
                  'atualizadoEmMs': 5000,
                },
              },
              'anotacoes': {},
              'velocidadeReproducao': 1.0,
            }),
            200,
          );
        }
        if (req.method == 'PATCH' && req.url.path.endsWith('/sync_ui_1')) {
          return http.Response(jsonEncode({'id': 'sync_ui_1'}), 200);
        }

        final q = req.url.queryParameters['q'] ?? '';
        if (q.contains("'curso_cloud' in parents")) {
          return http.Response(
            jsonEncode({
              'files': [
                {
                  'id': 'sub_m1',
                  'name': 'Modulo 01',
                  'mimeType': 'application/vnd.google-apps.folder',
                  'modifiedTime': '2026-01-10T10:00:00Z',
                },
                {
                  'id': 'vid_intro',
                  'name': '01 Introducao.mp4',
                  'mimeType': 'video/mp4',
                  'modifiedTime': '2026-01-11T10:00:00Z',
                },
              ],
            }),
            200,
          );
        }
        if (q.contains("'sub_m1' in parents")) {
          return http.Response(
            jsonEncode({
              'files': [
                {
                  'id': 'pdf_apostila',
                  'name': 'Apostila 01.pdf',
                  'mimeType': 'application/pdf',
                  'modifiedTime': '2026-01-12T10:00:00Z',
                },
              ],
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'files': []}), 200);
      });

      final armazenamento = ArmazenamentoService(
        obterDiretorioBase: () async => fakeDocs,
      );
      final auth = GoogleAuthService(
        httpClient: mockHttp,
        obterDiretorioBase: () async => fakeDocs,
      );
      final drive = GoogleDriveService(authService: auth, httpClient: mockHttp);
      final sync = SyncService(authService: auth, httpClient: mockHttp);

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: LayoutPrincipal(
              armazenamentoService: armazenamento,
              googleAuthService: auth,
              googleDriveService: drive,
              syncService: sync,
            ),
          ),
        );
        await Future.delayed(const Duration(milliseconds: 600));
      });
      await tester.pumpAndSettle();

      // Curso veio sincronizado da nuvem e já exibe 50%
      expect(find.text('Curso Nuvem'), findsOneWidget);
      expect(find.text('Drive'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);

      // Entra no curso do Drive
      await tester.runAsync(() async {
        await tester.tap(find.text('Curso Nuvem'));
        await Future.delayed(const Duration(milliseconds: 150));
      });
      await tester.pumpAndSettle();

      expect(find.text('Modulo 01'), findsOneWidget);
      expect(find.text('01 Introducao'), findsOneWidget);
      expect(find.text('1 de 2 aulas'), findsOneWidget);

      // Entra na subpasta Modulo 01
      await tester.runAsync(() async {
        await tester.tap(find.text('Modulo 01'));
        await Future.delayed(const Duration(milliseconds: 150));
      });
      await tester.pumpAndSettle();

      expect(find.text('Apostila 01'), findsWidgets);

      // Volta nível usando o botão Voltar
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Voltar nível'));
        await Future.delayed(const Duration(milliseconds: 150));
      });
      await tester.pumpAndSettle();

      expect(find.text('01 Introducao'), findsOneWidget);
    });
  });
}
