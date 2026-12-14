import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hub_app/main.dart';
import 'package:hub_app/services/explorador_service.dart';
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

  group('HubApp — Fluxos reais e persistência interna', () {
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

    testWidgets('renderiza estado inicial sem exceções', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const HubApp());
      await tester.pump();

      expect(find.text('HUB'), findsOneWidget);
      expect(find.text('HUB de Estudos'), findsOneWidget);
      expect(find.text('MEUS CURSOS'), findsOneWidget);
      expect(find.text('Adicionar Curso'), findsOneWidget);
      expect(find.text('Abrir Pasta Local'), findsOneWidget);
    });

    testWidgets('abre curso, calcula progresso recursivo assíncrono e NÃO cria .progresso.json na pasta', (WidgetTester tester) async {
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
        await Future.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump();

      expect(find.text('Curso Teste'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.text('Curso Teste'));
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pump();

      expect(find.text('Aula 01 - Intro'), findsWidgets);

      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Marcar como concluído'));
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pump();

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

    testWidgets('clicar em curso com pasta apagada não quebra e exibe SnackBar', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final pastaInexistente = '${tempRoot.path}${Platform.pathSeparator}Pasta_Removida';
      File('${fakeDocs.path}${Platform.pathSeparator}hub_cursos.json').writeAsStringSync(
        jsonEncode({pastaInexistente: 'Curso Removido'}),
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(const HubApp());
        await Future.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump();

      await tester.tap(find.text('Curso Removido'));
      await tester.runAsync(() async => Future.delayed(const Duration(milliseconds: 150)));
      await tester.pump();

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
        await Future.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump();

      await tester.runAsync(() async {
        await tester.tap(find.text('Curso Modal'));
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pump();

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
        await Future.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump();

      // Abre pasta vazia
      await tester.runAsync(() async {
        await tester.tap(find.text('Curso Vazio'));
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      expect(find.text('Esta pasta está vazia'), findsOneWidget);

      // Abre pasta só com PDF e aplica filtro Vídeos
      await tester.runAsync(() async {
        await tester.tap(find.text('Curso So PDF'));
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      expect(find.text('Apostila'), findsWidgets);

      await tester.tap(find.text('Vídeos'));
      await tester.pump();
      expect(find.text('Nenhum item corresponde ao filtro atual'), findsOneWidget);

      await tester.tap(find.text('Limpar filtro'));
      await tester.pump();
      expect(find.text('Apostila'), findsWidgets);
    });

    testWidgets('remover curso exibe SnackBar com Desfazer e restaura o atalho', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      File('${fakeDocs.path}${Platform.pathSeparator}hub_cursos.json').writeAsStringSync(
        jsonEncode({courseDir.path: 'Curso Removivel'}),
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(const HubApp());
        await Future.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump();
      expect(find.text('Curso Removivel'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Remover atalho'));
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

    testWidgets('CA-1, CA-3, CA-4 e CA-5: retoma última pasta, mostra % na sidebar, filtra por status/busca e conclui módulo', (WidgetTester tester) async {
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
        }),
      );
      File('${fakeDocs.path}${Platform.pathSeparator}hub_estado.json').writeAsStringSync(
        jsonEncode({
          'ultimaPastaAberta': courseDir.path,
          'ultimoCursoRaiz': courseDir.path,
        }),
      );

      // CA-1: Já reabre direto na última pasta sem precisar clicar
      await tester.runAsync(() async {
        await tester.pumpWidget(const HubApp());
        await Future.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();

      expect(find.text('Direito Constitucional'), findsWidgets);
      expect(find.text('1 de 3 aulas'), findsOneWidget);
      // CA-3: Porcentagem aparece na sidebar Meus Cursos (33%)
      expect(find.text('33%'), findsWidgets);
      // Banner de próxima aula pendente aponta para Aula 02
      expect(find.text('PRÓXIMA AULA PENDENTE'), findsOneWidget);

      // CA-4: Filtro "Não assistidas" oculta Aula 01 e mantém Aula 02
      await tester.tap(find.text('Não assistidas'));
      await tester.pump();
      expect(find.text('Aula 01 - Concluida'), findsNothing);
      expect(find.text('Aula 02 - Pendente'), findsWidgets);

      // CA-4: Busca filtra em tempo real
      await tester.enterText(find.byType(TextField), 'Pendente');
      await tester.pump();
      expect(find.text('Aula 02 - Pendente'), findsWidgets);
      expect(find.text('Modulo 01'), findsNothing);

      // Limpa busca e status
      await tester.tap(find.byTooltip('Limpar busca'));
      await tester.pump();
      await tester.tap(find.text('Qualquer status'));
      await tester.pump();

      // CA-5: Concluir módulo inteiro (Modulo 01) marca Aula Mod 01 no armazenamento interno
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Marcar pasta como concluída'));
        await Future.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      expect(find.text('2 de 3 aulas'), findsOneWidget);
      final interno = File('${fakeDocs.path}${Platform.pathSeparator}hub_progresso.json');
      final jsonSalvo = jsonDecode(interno.readAsStringSync()) as Map<String, dynamic>;
      expect((jsonSalvo[ExploradorService.normalizarCaminho(aulaMod.path)] as Map)['concluido'], isTrue);
      expect(File('${moduloDir.path}${Platform.pathSeparator}.progresso.json').existsSync(), isFalse);
      expect(find.text('Aula 02 - Pendente'), findsWidgets);
      expect(aula2.existsSync(), isTrue);
      // CA-9: Cards de vídeo exibem o botão discreto "Abrir no player externo"
      expect(find.byTooltip('Abrir no player externo'), findsNWidgets(2));
    });
  });
}
