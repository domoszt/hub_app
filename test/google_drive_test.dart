import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hub_app/models/item_explorador.dart';
import 'package:hub_app/models/progresso_arquivo.dart';
import 'package:hub_app/services/explorador_service.dart';
import 'package:hub_app/services/google_auth_service.dart';
import 'package:hub_app/services/google_drive_service.dart';
import 'package:hub_app/services/sync_service.dart';
import 'package:path/path.dart' as p;

void main() {
  group('ItemExplorador, chaves gdrive:// e sync://', () {
    test('identifica e extrai IDs de pastas/arquivos Drive e chaves canônicas sync://', () {
      final pasta = criarChavePastaDrive('folder_123');
      final arquivo = criarChaveArquivoDrive('file_456');
      final syncKey = criarChaveSyncRelativa(pasta, r'Modulo 01\Aula 01.mp4');

      expect(pasta, 'gdrive://folder/folder_123');
      expect(arquivo, 'gdrive://file/file_456');
      expect(syncKey, 'sync://folder_123/Modulo 01/Aula 01.mp4');
      expect(eChaveDrive(pasta), isTrue);
      expect(ePastaDrive(pasta), isTrue);
      expect(eArquivoDrive(arquivo), isTrue);
      expect(eChaveSync(syncKey), isTrue);
      expect(eChaveVirtual(syncKey), isTrue);
      expect(nomeDaChaveSync(syncKey), 'Aula 01.mp4');
      expect(extrairIdDrive(pasta), 'folder_123');
      expect(extrairIdDrive(arquivo), 'file_456');

      // Vínculo local (Windows ou Linux) → mesma chave canônica sync:// usada no Drive
      final raizLocal = p.join(Directory.systemTemp.path, 'Cursos', 'Fisica');
      final vinculos = {raizLocal: pasta};
      final resolvida = ExploradorService.resolverChaveSyncLocal(
        p.join(raizLocal, 'Modulo 01', 'Aula 01.mp4'),
        vinculos,
      );
      expect(resolvida, syncKey);
    });
  });

  group('GoogleAuthService — OAuth loopback, refresh e credenciais embutidas', () {
    late Directory tempDocs;

    setUp(() {
      tempDocs = Directory.systemTemp.createTempSync('hub_gdrive_auth_v2_');
    });

    tearDown(() async {
      await Future.delayed(const Duration(milliseconds: 50));
      if (tempDocs.existsSync()) {
        try {
          tempDocs.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    test('conecta via loopback com escopo drive.appdata, renova token e desconecta', () async {
      int refreshCalls = 0;
      String? urlAberta;
      String? tokenBodyRecebido;
      final mockHttp = MockClient((req) async {
        if (req.url.toString().contains('oauth2.googleapis.com/token')) {
          if (req.body.contains('grant_type=authorization_code')) {
            tokenBodyRecebido = req.body;
            return http.Response(
              jsonEncode({
                'access_token': 'token_inicial',
                'refresh_token': 'refresh_abc',
                'expires_in': 3600,
              }),
              200,
            );
          }
          if (req.body.contains('grant_type=refresh_token')) {
            refreshCalls++;
            return http.Response(
              jsonEncode({
                'access_token': 'token_renovado',
                'expires_in': 3600,
              }),
              200,
            );
          }
        }
        if (req.url.toString().contains('oauth2.googleapis.com/revoke')) {
          return http.Response('', 200);
        }
        if (req.url.toString().contains('userinfo')) {
          return http.Response(jsonEncode({'email': 'estudante@gmail.com'}), 200);
        }
        return http.Response('Not Found', 404);
      });

      final auth = GoogleAuthService(
        httpClient: mockHttp,
        obterDiretorioBase: () async => tempDocs,
        defaultClientId: 'embutido-id',
        defaultClientSecret: 'embutido-secret',
      );
      expect(auth.temCredenciaisEmbutidas, isTrue);

      final sessao = await auth.conectarViaNavegador(
        abrirNavegador: (url) async {
          urlAberta = url;
          final uri = Uri.parse(url);
          final redirect = Uri.parse(uri.queryParameters['redirect_uri']!);
          final state = uri.queryParameters['state']!;
          final callbackUri = redirect.replace(
            queryParameters: {'code': 'codigo_v2', 'state': state},
          );
          final client = HttpClient();
          final request = await client.getUrl(callbackUri);
          final response = await request.close();
          await response.drain<void>();
          client.close();
        },
      );

      expect(urlAberta, contains('drive.readonly'));
      expect(urlAberta, contains('drive.appdata'));
      expect(urlAberta, contains('code_challenge_method=S256'));
      expect(urlAberta, contains('state='));
      expect(tokenBodyRecebido, contains('code_verifier='));
      expect(sessao.conectado, isTrue);
      expect(sessao.emailUsuario, 'estudante@gmail.com');

      // Simula expiração e testa refresh single-flight (3 chamadas simultâneas = 1 HTTP)
      final arquivo = File('${tempDocs.path}${Platform.pathSeparator}hub_gdrive_auth.json');
      final jsonSalvo = jsonDecode(arquivo.readAsStringSync()) as Map<String, dynamic>;
      jsonSalvo['expiresAt'] =
          DateTime.now().toUtc().subtract(const Duration(minutes: 5)).toIso8601String();
      arquivo.writeAsStringSync(jsonEncode(jsonSalvo));

      final auth2 = GoogleAuthService(
        httpClient: mockHttp,
        obterDiretorioBase: () async => tempDocs,
        defaultClientId: 'embutido-id',
        defaultClientSecret: 'embutido-secret',
      );
      await auth2.carregarSessao();
      final tokens = await Future.wait([
        auth2.obterAccessTokenValido(),
        auth2.obterAccessTokenValido(),
        auth2.obterAccessTokenValido(),
      ]);
      expect(tokens, everyElement('token_renovado'));
      expect(refreshCalls, 1);

      await auth2.desconectar();
      expect(auth2.estaConectado, isFalse);
      expect(auth2.sessaoAtual.temCredenciais, isTrue);
    });
  });

  group('GoogleDriveService e SyncService (appDataFolder)', () {
    late Directory tempDocs;

    setUp(() {
      tempDocs = Directory.systemTemp.createTempSync('hub_gdrive_sync_v2_');
      File('${tempDocs.path}${Platform.pathSeparator}hub_gdrive_auth.json').writeAsStringSync(
        jsonEncode({
          'clientId': 'cid',
          'clientSecret': 'csec',
          'accessToken': 'tok_valido',
          'refreshToken': 'ref_valido',
          'expiresAt': DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String(),
          'emailUsuario': 'teste@gmail.com',
        }),
      );
    });

    tearDown(() async {
      await Future.delayed(const Duration(milliseconds: 50));
      if (tempDocs.existsSync()) {
        try {
          tempDocs.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    test('GoogleDriveService gera chaves sync:// e calcula progresso recursivo', () async {
      final mockHttp = MockClient((req) async {
        final q = req.url.queryParameters['q'] ?? '';
        if (q.contains("'pasta_curso' in parents")) {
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
                  'id': 'vid_1',
                  'name': 'Aula 01.mp4',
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
                  'id': 'vid_2',
                  'name': 'Aula 02.mp4',
                  'mimeType': 'video/mp4',
                  'modifiedTime': '2026-01-12T10:00:00Z',
                },
              ],
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'files': []}), 200);
      });

      final auth = GoogleAuthService(
        httpClient: mockHttp,
        obterDiretorioBase: () async => tempDocs,
      );
      await auth.carregarSessao();
      final drive = GoogleDriveService(authService: auth, httpClient: mockHttp);

      final chaveCurso = criarChavePastaDrive('pasta_curso');
      // Progresso salvo no Windows local vinculado (usa chave canônica sync://)
      final progresso = {
        'sync://pasta_curso/Modulo 01/Aula 02.mp4': const ProgressoArquivo(
          progresso: 1.0,
          concluido: true,
          atualizadoEmMs: 1000,
        ),
      };

      final stats = await drive.calcularEstatisticasRecursivas(
        chaveCurso,
        progresso,
        chaveCursoRaiz: chaveCurso,
      );
      expect(stats.totalArquivos, 2);
      expect(stats.arquivosConcluidos, 1);
      expect(stats.porcentagem, 50);

      final stream = await drive.obterMidiaStreaming(criarChaveArquivoDrive('vid_1'));
      expect(stream.url, contains('files/vid_1?alt=media'));
      expect(stream.headers['Authorization'], 'Bearer tok_valido');
    });

    test('SyncService mescla progresso e anotações via appDataFolder (last-write-wins)', () async {
      String? payloadEnviado;
      final mockHttp = MockClient((req) async {
        // Busca arquivo no appDataFolder
        if (req.method == 'GET' &&
            req.url.queryParameters['spaces'] == 'appDataFolder') {
          return http.Response(
            jsonEncode({
              'files': [
                {'id': 'sync_file_1', 'name': 'hub_app_sync_v2.json'},
              ],
            }),
            200,
          );
        }
        // Download do JSON remoto
        if (req.method == 'GET' && req.url.path.endsWith('/sync_file_1')) {
          return http.Response(
            jsonEncode({
              'versao': 2,
              'cursosDrive': {
                'gdrive://folder/curso_ubuntu': 'Curso Ubuntu',
              },
              'progresso': {
                // Remoto mais recente (ts 2000 > local 1000) -> deve vencer
                'sync://curso_ubuntu/Aula 01.mp4': {
                  'progresso': 0.8,
                  'concluido': false,
                  'posicaoSegundos': 480,
                  'duracaoSegundos': 600,
                  'atualizadoEmMs': 2000,
                },
                // Remoto mais antigo (ts 500 < local 3000) -> local deve vencer
                'sync://curso_ubuntu/Aula 02.mp4': {
                  'progresso': 0.2,
                  'concluido': false,
                  'atualizadoEmMs': 500,
                },
              },
              'anotacoes': {
                'sync://curso_ubuntu/Aula 01.mp4': {
                  'texto': 'Nota feita no Ubuntu',
                  'atualizadoEmMs': 2500,
                },
              },
              'velocidadeReproducao': 1.5,
            }),
            200,
          );
        }
        // PATCH atualizando arquivo remoto
        if (req.method == 'PATCH' && req.url.path.endsWith('/sync_file_1')) {
          payloadEnviado = req.body;
          return http.Response(jsonEncode({'id': 'sync_file_1'}), 200);
        }
        return http.Response('Not Found', 404);
      });

      final auth = GoogleAuthService(
        httpClient: mockHttp,
        obterDiretorioBase: () async => tempDocs,
      );
      await auth.carregarSessao();
      final sync = SyncService(authService: auth, httpClient: mockHttp);

      final res = await sync.sincronizar(
        cursosLocais: {r'D:\Local': 'Curso Local'},
        progressoLocal: {
          'sync://curso_ubuntu/Aula 01.mp4': const ProgressoArquivo(
            progresso: 0.3,
            concluido: false,
            atualizadoEmMs: 1000,
          ),
          'sync://curso_ubuntu/Aula 02.mp4': const ProgressoArquivo(
            progresso: 1.0,
            concluido: true,
            atualizadoEmMs: 3000,
          ),
        },
        anotacoesLocais: {
          'sync://curso_ubuntu/Aula 01.mp4': 'Nota antiga Windows',
        },
        timestampsAnotacoesLocais: {
          'sync://curso_ubuntu/Aula 01.mp4': 1000,
        },
        velocidadeLocal: 1.0,
      );

      // Preservou curso local e trouxe curso do Drive remoto
      expect(res.cursosMesclados[r'D:\Local'], 'Curso Local');
      expect(res.cursosMesclados['gdrive://folder/curso_ubuntu'], 'Curso Ubuntu');

      // Last-write-wins por aula
      expect(res.progressoMesclado['sync://curso_ubuntu/Aula 01.mp4']!.progresso, 0.8);
      expect(res.progressoMesclado['sync://curso_ubuntu/Aula 02.mp4']!.concluido, isTrue);

      // Last-write-wins para anotações
      expect(res.anotacoesMescladas['sync://curso_ubuntu/Aula 01.mp4'], 'Nota feita no Ubuntu');
      expect(res.velocidadeReproducao, 1.5);

      // Payload enviado para nuvem não vaza caminho local D:\Local
      expect(payloadEnviado, isNotNull);
      final enviado = jsonDecode(payloadEnviado!) as Map<String, dynamic>;
      expect((enviado['cursosDrive'] as Map).containsKey(r'D:\Local'), isFalse);
      expect((enviado['cursosDrive'] as Map).containsKey('gdrive://folder/curso_ubuntu'), isTrue);
    });

    test('SyncService não duplica curso do Drive quando já existe pasta local vinculada no PC', () async {
      String? payloadEnviado;
      final mockHttp = MockClient((req) async {
        if (req.method == 'GET' && req.url.queryParameters['spaces'] == 'appDataFolder') {
          return http.Response(
            jsonEncode({
              'files': [
                {'id': 'sync_vinc_1', 'name': 'hub_app_sync_v2.json'},
              ],
            }),
            200,
          );
        }
        if (req.method == 'GET' && req.url.path.endsWith('/sync_vinc_1')) {
          return http.Response(
            jsonEncode({
              'versao': 2,
              'cursosDrive': {
                'gdrive://folder/espcex_id': 'EsPCEx',
                'gdrive://folder/tjce_id': 'TJCE',
              },
              'progresso': {},
              'anotacoes': {},
              'velocidadeReproducao': 1.0,
            }),
            200,
          );
        }
        if (req.method == 'PATCH' && req.url.path.endsWith('/sync_vinc_1')) {
          payloadEnviado = req.body;
          return http.Response(jsonEncode({'id': 'sync_vinc_1'}), 200);
        }
        return http.Response('Not Found', 404);
      });

      final auth = GoogleAuthService(
        httpClient: mockHttp,
        obterDiretorioBase: () async => tempDocs,
      );
      await auth.carregarSessao();
      final sync = SyncService(authService: auth, httpClient: mockHttp);

      // No Windows, o usuário já tem as 2 pastas locais vinculadas a espcex_id e tjce_id
      final res = await sync.sincronizar(
        cursosLocais: {
          r'D:\EsPCEx': 'EsPCEx',
          r'D:\TJCE': 'TJCE',
          'gdrive://folder/espcex_id': 'EsPCEx', // duplicata antiga deve ser limpa
        },
        progressoLocal: const {},
        anotacoesLocais: const {},
        timestampsAnotacoesLocais: const {},
        velocidadeLocal: 1.0,
        pastasDriveVinculadasLocalmente: const {
          'gdrive://folder/espcex_id',
          'gdrive://folder/tjce_id',
        },
      );

      // No Windows ficam apenas os 2 cursos locais (zero duplicação!)
      expect(res.cursosMesclados.length, 2);
      expect(res.cursosMesclados.containsKey(r'D:\EsPCEx'), isTrue);
      expect(res.cursosMesclados.containsKey(r'D:\TJCE'), isTrue);
      expect(res.cursosMesclados.containsKey('gdrive://folder/espcex_id'), isFalse);
      expect(res.cursosMesclados.containsKey('gdrive://folder/tjce_id'), isFalse);
      // Como o estado da nuvem já é idêntico, economiza PATCH no-op!
      expect(res.houveUpload, isFalse);
      expect(payloadEnviado, isNull);

      // Quando há uma alteração real de progresso, envia PATCH preservando ambos os cursos do Drive
      final resComProgresso = await sync.sincronizar(
        cursosLocais: {
          r'D:\EsPCEx': 'EsPCEx',
          r'D:\TJCE': 'TJCE',
        },
        progressoLocal: {
          'sync://espcex_id/Aula 01.mp4': const ProgressoArquivo(
            progresso: 1.0,
            concluido: true,
            atualizadoEmMs: 5000,
          ),
        },
        anotacoesLocais: const {},
        timestampsAnotacoesLocais: const {},
        velocidadeLocal: 1.0,
        pastasDriveVinculadasLocalmente: const {
          'gdrive://folder/espcex_id',
          'gdrive://folder/tjce_id',
        },
      );
      expect(resComProgresso.houveUpload, isTrue);
      final enviado = jsonDecode(payloadEnviado!) as Map<String, dynamic>;
      final cursosNuvem = enviado['cursosDrive'] as Map<String, dynamic>;
      expect(cursosNuvem['gdrive://folder/espcex_id'], 'EsPCEx');
      expect(cursosNuvem['gdrive://folder/tjce_id'], 'TJCE');
    });

    test('SyncService respeita tombstones de anotações, cursos removidos, velocidade 1.0x e fallback 404', () async {
      bool criouNovoArquivo = false;
      String? payloadCriado;
      final mockHttp = MockClient((req) async {
        if (req.method == 'GET' && req.url.queryParameters['spaces'] == 'appDataFolder') {
          return http.Response(
            jsonEncode({
              'files': [
                {'id': 'sync_stale_404', 'name': 'hub_app_sync_v2.json'},
              ],
            }),
            200,
          );
        }
        if (req.method == 'GET' && req.url.path.endsWith('/sync_stale_404')) {
          return http.Response(
            jsonEncode({
              'versao': 2,
              'cursosDrive': {
                'gdrive://folder/removido_id': 'Curso Removido',
              },
              'progresso': {},
              'anotacoes': {
                'sync://curso/Aula 01.mp4': {
                  'texto': 'Nota antiga que foi apagada',
                  'atualizadoEmMs': 1000,
                },
              },
              'velocidadeReproducao': 1.75,
              'velocidadeAtualizadaEmMs': 1000,
            }),
            200,
          );
        }
        if (req.method == 'PATCH' && req.url.path.endsWith('/sync_stale_404')) {
          return http.Response('Not Found', 404);
        }
        if (req.method == 'POST' && req.url.toString().contains('uploadType=multipart')) {
          criouNovoArquivo = true;
          payloadCriado = req.body;
          return http.Response(jsonEncode({'id': 'sync_novo_id'}), 200);
        }
        return http.Response('Not Found', 404);
      });

      final auth = GoogleAuthService(
        httpClient: mockHttp,
        obterDiretorioBase: () async => tempDocs,
      );
      await auth.carregarSessao();
      final sync = SyncService(authService: auth, httpClient: mockHttp);

      final res = await sync.sincronizar(
        cursosLocais: const {},
        progressoLocal: const {},
        // Anotação foi apagada localmente em ts=5000 (ausente do mapa, mas presente nos timestamps)
        anotacoesLocais: const {},
        timestampsAnotacoesLocais: const {'sync://curso/Aula 01.mp4': 5000},
        // Velocidade voltou para 1.0x em ts=6000 (> remoto 1000)
        velocidadeLocal: 1.0,
        velocidadeLocalAtualizadaEmMs: 6000,
        // Curso do Drive foi removido localmente em ts=7000
        cursosDriveRemovidos: const {'gdrive://folder/removido_id': 7000},
      );

      expect(res.anotacoesMescladas.containsKey('sync://curso/Aula 01.mp4'), isFalse);
      expect(res.cursosMesclados.containsKey('gdrive://folder/removido_id'), isFalse);
      expect(res.cursosDriveRemovidosMesclados['gdrive://folder/removido_id'], 7000);
      expect(res.velocidadeReproducao, 1.0);
      expect(res.velocidadeAtualizadaEmMs, 6000);
      expect(criouNovoArquivo, isTrue);
      expect(payloadCriado, isNotNull);
    });

    test('GoogleDriveService faz retry em 401 e não envenena cache em erro de rede', () async {
      int tentativasDrive = 0;
      bool falharRede = false;
      final mockHttp = MockClient((req) async {
        if (req.url.toString().contains('oauth2.googleapis.com/token')) {
          return http.Response(
            jsonEncode({'access_token': 'tok_renovado_401', 'expires_in': 3600}),
            200,
          );
        }
        if (falharRede) {
          throw const SocketException('Sem internet');
        }
        tentativasDrive++;
        if (tentativasDrive == 1) {
          return http.Response('Unauthorized', 401);
        }
        return http.Response(
          jsonEncode({
            'files': [
              {
                'id': 'vid_ok',
                'name': 'Aula 01.mp4',
                'mimeType': 'video/mp4',
                'modifiedTime': '2026-01-10T10:00:00Z',
              },
            ],
          }),
          200,
        );
      });

      final auth = GoogleAuthService(
        httpClient: mockHttp,
        obterDiretorioBase: () async => tempDocs,
      );
      await auth.carregarSessao();
      final drive = GoogleDriveService(authService: auth, httpClient: mockHttp);

      // 1) Falha de rede não grava 0% no cache
      falharRede = true;
      final statsErro = await drive.calcularEstatisticasRecursivas(
        'gdrive://folder/pasta_rede',
        const {},
      );
      expect(statsErro.totalArquivos, 0);
      expect(drive.obterEstatisticaEmCache('gdrive://folder/pasta_rede'), isNull);

      // 2) Rede volta e primeiro call recebe 401 → renova token e conclui na segunda tentativa
      falharRede = false;
      final statsOk = await drive.calcularEstatisticasRecursivas(
        'gdrive://folder/pasta_rede',
        const {},
      );
      expect(statsOk.totalArquivos, 1);
      expect(drive.obterEstatisticaEmCache('gdrive://folder/pasta_rede')?.totalArquivos, 1);
      expect(tentativasDrive, 2);
    });
  });
}
