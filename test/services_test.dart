import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_app/models/item_explorador.dart';
import 'package:hub_app/models/preferencias_listagem.dart';
import 'package:hub_app/models/progresso_arquivo.dart';
import 'package:hub_app/services/armazenamento_service.dart';
import 'package:hub_app/services/explorador_service.dart';
import 'package:hub_app/services/plataforma_service.dart';
import 'package:path/path.dart' as p;

void main() {
  group('ProgressoArquivo e EstatisticasProgresso', () {
    test('fromDynamic aplica clamp 0..1 e lida com valores inválidos', () {
      expect(ProgressoArquivo.fromDynamic(null), ProgressoArquivo.zerado);
      expect(
        ProgressoArquivo.fromDynamic({'progresso': 1.8, 'concluido': true}),
        const ProgressoArquivo(progresso: 1.0, concluido: true),
      );
      expect(
        ProgressoArquivo.fromDynamic({'progresso': -0.5, 'concluido': false}),
        const ProgressoArquivo(progresso: 0.0, concluido: false),
      );
      expect(
        ProgressoArquivo.fromDynamic({'progresso': '0.45', 'concluido': false}),
        const ProgressoArquivo(progresso: 0.45, concluido: false),
      );
      expect(
        ProgressoArquivo.fromDynamic({'progresso': 'invalido'}),
        ProgressoArquivo.zerado,
      );
    });

    test('EstatisticasProgresso calcula média, contagem e porcentagem corretamente', () {
      const stats = EstatisticasProgresso(1.5, 2, 1);
      expect(stats.progressoMedio, 0.75);
      expect(stats.porcentagem, 75);
      expect(stats.concluido, isFalse);
      expect(stats.textoContagem, '1 de 2 aulas');

      const concluida = EstatisticasProgresso(1.0, 1, 1);
      expect(concluida.porcentagem, 100);
      expect(concluida.concluido, isTrue);
      expect(concluida.textoContagem, '1 de 1 aula');
    });

    test('CA-7 e CA-8: aPartirDaReproducao calcula posição/percentual e conclui em >= 90%', () {
      final metade = ProgressoArquivo.aPartirDaReproducao(
        posicaoSegundos: 60,
        duracaoSegundos: 120,
      );
      expect(metade.progresso, 0.5);
      expect(metade.concluido, isFalse);
      expect(metade.posicaoSegundos, 60);
      expect(metade.duracaoSegundos, 120);

      final concluida = ProgressoArquivo.aPartirDaReproducao(
        posicaoSegundos: 108,
        duracaoSegundos: 120,
      );
      expect(concluida.progresso, 1.0);
      expect(concluida.concluido, isTrue);
      expect(formatarDuracao(const Duration(seconds: 65)), '01:05');
      expect(formatarDuracao(const Duration(seconds: 3723)), '01:02:03');
    });

    test('extrairMinutagens extrai [mm:ss] e [hh:mm:ss] sem duplicatas e em ordem', () {
      const texto = 'Ver [14:22] teorema, depois [01:02:05] revisão, repetir [14:22], ignorar [10:99] e [04:05] início.';
      final lista = extrairMinutagens(texto);
      expect(lista.length, 3);
      expect(lista[0].rotulo, '04:05');
      expect(lista[0].tempo, const Duration(minutes: 4, seconds: 5));
      expect(lista[1].rotulo, '14:22');
      expect(lista[1].tempo, const Duration(minutes: 14, seconds: 22));
      expect(lista[2].rotulo, '01:02:05');
      expect(lista[2].tempo, const Duration(hours: 1, minutes: 2, seconds: 5));
    });
  });

  group('ExploradorService — caminhos, ordenação e cálculo assíncrono com cache', () {
    late Directory tempRoot;
    late ExploradorService explorador;

    setUp(() {
      tempRoot = Directory.systemTemp.createTempSync('hub_explorador_test_');
      explorador = ExploradorService();
    });

    tearDown(() async {
      await Future.delayed(const Duration(milliseconds: 50));
      if (tempRoot.existsSync()) {
        try {
          tempRoot.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    test('comparacaoNatural ordena números naturalmente', () {
      final aulas = ['Aula 10.mp4', 'Aula 2.mp4', 'Aula 1.mp4'];
      aulas.sort(ExploradorService.comparacaoNatural);
      expect(aulas, ['Aula 1.mp4', 'Aula 2.mp4', 'Aula 10.mp4']);
    });

    test('estaDentroDaRaiz evita falso positivo entre prefixos parecidos', () {
      final base = Directory.systemTemp.path;
      final raiz = p.join(base, 'Cursos', 'TJ');
      final parecida = p.join(base, 'Cursos', 'TJCE');
      final filha = p.join(raiz, 'Mod01');
      expect(ExploradorService.estaDentroDaRaiz(parecida, raiz), isFalse);
      expect(ExploradorService.estaDentroDaRaiz(filha, raiz), isTrue);
      expect(ExploradorService.estaDentroDaRaiz(raiz, raiz), isTrue);
    });

    test('remapearCaminho migra raiz e subpastas sem afetar prefixos parecidos', () {
      final base = Directory.systemTemp.path;
      final raizAntiga = p.join(base, 'Cursos', 'TJ');
      final raizNova = p.join(base, 'Estudos', 'TJ_Novo');
      final parecida = p.join(base, 'Cursos', 'TJCE', 'Aula 01.mp4');

      expect(
        ExploradorService.remapearCaminho(
          p.join(raizAntiga, 'Mod01', 'Aula 01.mp4'),
          raizAntiga: raizAntiga,
          raizNova: raizNova,
        ),
        ExploradorService.normalizarCaminho(p.join(raizNova, 'Mod01', 'Aula 01.mp4')),
      );
      expect(
        ExploradorService.remapearCaminho(
          raizAntiga,
          raizAntiga: raizAntiga,
          raizNova: raizNova,
        ),
        ExploradorService.normalizarCaminho(raizNova),
      );
      expect(
        ExploradorService.remapearCaminho(
          parecida,
          raizAntiga: raizAntiga,
          raizNova: raizNova,
        ),
        isNull,
      );
    });

    test('limparExtensao remove extensões válidas sem truncar pontos no título', () {
      expect(ExploradorService.limparExtensao('Aula 01.mp4'), 'Aula 01');
      expect(ExploradorService.limparExtensao('Material.pdf'), 'Material');
      expect(ExploradorService.limparExtensao('Aula 01 - Art. 5'), 'Aula 01 - Art. 5');
    });

    test('construirArvore gera níveis corretos para subpastas', () {
      final raiz = p.join(tempRoot.path, 'Curso');
      final sub = p.join(raiz, 'Modulo 1', 'Parte A');
      final arvore = ExploradorService.construirArvore(raiz, sub);

      expect(arvore.length, 3);
      expect(arvore[0].nome, 'Curso');
      expect(arvore[0].nivel, 0);
      expect(arvore[1].nome, 'Modulo 1');
      expect(arvore[1].nivel, 1);
      expect(arvore[2].nome, 'Parte A');
      expect(arvore[2].nivel, 2);
    });

    test('carregarPasta e calcularEstatisticasRecursivas operam assincronamente com cache', () async {
      final sub = Directory(p.join(tempRoot.path, 'Modulo 01'))..createSync();
      final f1 = File(p.join(tempRoot.path, 'Aula 10.mp4'))..writeAsStringSync('');
      final f2 = File(p.join(tempRoot.path, 'Aula 2.mp4'))..writeAsStringSync('');
      final f3 = File(p.join(sub.path, 'Aula 1.mp4'))..writeAsStringSync('');
      File(p.join(tempRoot.path, '.oculto')).writeAsStringSync('');

      final carregado = await explorador.carregarPasta(tempRoot.path);
      expect(carregado.entidades.length, 3); // ignora .oculto
      expect(carregado.datasModificacao.length, 3);

      final ordenadas = explorador.ordenarEntidades(
        carregado.entidades,
        criterio: CriterioOrdenacao.nome,
        crescente: true,
        datasModificacao: carregado.datasModificacao,
      );
      expect(ordenadas.first, isA<Directory>());
      expect(ExploradorService.nomeDoCaminho(ordenadas[1].path), 'Aula 2.mp4');
      expect(ExploradorService.nomeDoCaminho(ordenadas[2].path), 'Aula 10.mp4');

      final progresso = {
        ExploradorService.normalizarCaminho(f1.path): const ProgressoArquivo(progresso: 1.0, concluido: true),
        ExploradorService.normalizarCaminho(f2.path): const ProgressoArquivo(progresso: 0.5, concluido: false),
        ExploradorService.normalizarCaminho(f3.path): const ProgressoArquivo(progresso: 1.0, concluido: true),
      };

      final stats = await explorador.calcularEstatisticasRecursivas(tempRoot.path, progresso);
      expect(stats.totalArquivos, 3);
      expect(stats.somaProgresso, 2.5);

      // Subpasta deve estar populada no cache
      final cacheSub = explorador.obterEstatisticaEmCache(sub.path);
      expect(cacheSub, isNotNull);
      expect(cacheSub!.totalArquivos, 1);
      expect(cacheSub.concluido, isTrue);

      // Invalidação limpa cache
      explorador.invalidarCacheEstatisticas();
      expect(explorador.obterEstatisticaEmCache(sub.path), isNull);
    });

    test('CA-2: ignora arquivos auxiliares (.srt, .zip) na contagem de progresso', () async {
      final v1 = File(p.join(tempRoot.path, 'Aula 01.mp4'))..writeAsStringSync('');
      File(p.join(tempRoot.path, 'Aula 02.mp4')).writeAsStringSync('');
      File(p.join(tempRoot.path, 'Aula 01.srt')).writeAsStringSync('');
      File(p.join(tempRoot.path, 'extras.zip')).writeAsStringSync('');

      final progresso = {
        ExploradorService.normalizarCaminho(v1.path):
            const ProgressoArquivo(progresso: 1.0, concluido: true),
      };

      final stats = await explorador.calcularEstatisticasRecursivas(tempRoot.path, progresso);
      expect(stats.totalArquivos, 2);
      expect(stats.arquivosConcluidos, 1);
      expect(stats.porcentagem, 50);
      expect(stats.textoContagem, '1 de 2 aulas');
    });
  });

  group('ArmazenamentoService — persistência interna isolada', () {
    late Directory tempDocs;
    late ArmazenamentoService service;

    setUp(() {
      tempDocs = Directory.systemTemp.createTempSync('hub_storage_test_');
      service = ArmazenamentoService(obterDiretorioBase: () async => tempDocs);
    });

    tearDown(() async {
      await Future.delayed(const Duration(milliseconds: 50));
      if (tempDocs.existsSync()) {
        try {
          tempDocs.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    test('salva e recarrega cursos, anotações e progresso interno', () async {
      await service.salvarCursos({r'D:\Cursos\A': 'Curso A'});
      await service.salvarAnotacoes({r'D:\Cursos\A\Aula1.mp4': 'Nota teste'});
      await service.salvarProgresso({
        r'D:\Cursos\A\Aula1.mp4': const ProgressoArquivo(progresso: 0.8, concluido: false),
      });

      final cursos = await service.carregarCursos();
      final anotacoes = await service.carregarAnotacoes();
      final progresso = await service.carregarProgresso();

      expect(cursos[ExploradorService.normalizarCaminho(r'D:\Cursos\A')], 'Curso A');
      expect(anotacoes[ExploradorService.normalizarCaminho(r'D:\Cursos\A\Aula1.mp4')], 'Nota teste');
      expect(
        progresso[ExploradorService.normalizarCaminho(r'D:\Cursos\A\Aula1.mp4')],
        const ProgressoArquivo(progresso: 0.8, concluido: false),
      );
    });

    test('salva e recarrega EstadoApp (ultimaPastaAberta, ultimaAulaAberta e velocidade)', () async {
      await service.salvarEstado(
        const EstadoApp(
          ultimaPastaAberta: r'D:\Cursos\A\Mod01',
          ultimoCursoRaiz: r'D:\Cursos\A',
          ultimaAulaAberta: r'D:\Cursos\A\Mod01\Aula1.mp4',
          velocidadeReproducao: 1.5,
        ),
      );
      final estado = await service.carregarEstado();
      expect(estado.ultimaPastaAberta, ExploradorService.normalizarCaminho(r'D:\Cursos\A\Mod01'));
      expect(estado.ultimoCursoRaiz, ExploradorService.normalizarCaminho(r'D:\Cursos\A'));
      expect(estado.ultimaAulaAberta, ExploradorService.normalizarCaminho(r'D:\Cursos\A\Mod01\Aula1.mp4'));
      expect(estado.velocidadeReproducao, 1.5);
    });

    test('lida com JSON corrompido sem lançar exceção', () async {
      File(p.join(tempDocs.path, 'hub_progresso.json')).writeAsStringSync('{corrompido');
      final progresso = await service.carregarProgresso();
      expect(progresso, isEmpty);
    });

    test('recupera dados automaticamente do .bak quando o JSON principal corrompe', () async {
      await service.salvarProgresso({
        'sync://pasta1/aula01.mp4': const ProgressoArquivo(progresso: 0.75, concluido: false),
      });
      await service.salvarProgresso({
        'sync://pasta1/aula01.mp4': const ProgressoArquivo(progresso: 1.0, concluido: true),
      });

      // Corrompe o arquivo principal (mantendo o .bak da gravação anterior)
      File(p.join(tempDocs.path, 'hub_progresso.json')).writeAsStringSync('{truncado');

      final recuperado = await service.carregarProgresso();
      expect(recuperado['sync://pasta1/aula01.mp4']?.progresso, 0.75);
    });

    test('salva e recarrega tombstones de cursos do Drive removidos', () async {
      await service.salvarCursosDriveRemovidos({
        'gdrive://folder/abc123': 1700000000000,
      });
      final tombstones = await service.carregarCursosDriveRemovidos();
      expect(tombstones['gdrive://folder/abc123'], 1700000000000);
    });
  });

  group('Hardening v2.2 — Segurança, NaN/Infinity e chaves sync://', () {
    test('PlataformaService bloqueia extensões executáveis e URLs não-HTTP', () {
      expect(PlataformaService.eExtensaoPerigosa('instalador.exe'), isTrue);
      expect(PlataformaService.eExtensaoPerigosa('script.BAT'), isTrue);
      expect(PlataformaService.eExtensaoPerigosa('payload.ps1'), isTrue);
      expect(PlataformaService.eExtensaoPerigosa('run.sh'), isTrue);
      expect(PlataformaService.eExtensaoPerigosa('Aula 01.mp4'), isFalse);
      expect(PlataformaService.eExtensaoPerigosa('Apostila.pdf'), isFalse);

      expect(PlataformaService.eUrlHttpSegura('https://accounts.google.com/o/oauth2'), isTrue);
      expect(PlataformaService.eUrlHttpSegura('http://127.0.0.1:8080/callback'), isTrue);
      expect(PlataformaService.eUrlHttpSegura('file:///C:/Windows/calc.exe'), isFalse);
      expect(PlataformaService.eUrlHttpSegura('javascript:alert(1)'), isFalse);
      expect(PlataformaService.eUrlHttpSegura('cmd.exe /c dir'), isFalse);
    });

    test('limparExtensao nunca oculta extensões executáveis perigosas', () {
      expect(ExploradorService.limparExtensao('Aula 01.mp4'), 'Aula 01');
      expect(ExploradorService.limparExtensao('Apostila.pdf.exe'), 'Apostila.pdf.exe');
      expect(ExploradorService.limparExtensao('resumo.bat'), 'resumo.bat');
    });

    test('ProgressoArquivo e EstadoApp tratam NaN/Infinity com segurança', () {
      final p1 = ProgressoArquivo.fromDynamic({
        'progresso': double.nan,
        'concluido': false,
        'posicaoSegundos': double.infinity,
      });
      expect(p1.progresso, 0.0);
      expect(p1.posicaoSegundos, 0);

      final p2 = ProgressoArquivo.fromDynamic({
        'progresso': 0.2,
        'concluido': true,
      });
      expect(p2.progresso, 1.0);
      expect(p2.concluido, isTrue);

      final estado = EstadoApp.fromDynamic({
        'velocidadeReproducao': double.nan,
        'velocidadeAtualizadaEmMs': 1700000000000,
      });
      expect(estado.velocidadeReproducao, 1.0);
      expect(estado.velocidadeAtualizadaEmMs, 1700000000000);
    });

    test('criarChaveSyncRelativa sanitiza segmentos vazios e traversal ..', () {
      expect(
        criarChaveSyncRelativa('gdrive://folder/abc', '  Mod 01 / ../Aula 01.mp4 '),
        'sync://abc/Mod 01/Aula 01.mp4',
      );
      expect(
        () => criarChaveSyncRelativa('gdrive://folder/', 'Aula.mp4'),
        throwsArgumentError,
      );
    });
  });
}
