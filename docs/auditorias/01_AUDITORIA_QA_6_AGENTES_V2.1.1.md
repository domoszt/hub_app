# Dossiê de Auditoria QA — HUB App `v2.1.1` (6 Agentes: 3 Windows + 3 Ubuntu)

> **Modo**: Somente leitura (nenhum código de produção foi alterado).
> **Escopo**: Auditoria adversarial completa de segurança, concorrência/sync, persistência, player embutido, UI e compatibilidade Windows + Ubuntu Linux.

---

## Resumo Executivo

Os **6 agentes** identificaram **38 achados únicos** (já deduplicados entre os times), classificados em:

| Severidade | Quantidade | Principais Riscos |
| :--- | :---: | :--- |
| 🔴 **Crítico** | **12** | Execução arbitrária via extensão oculta, `xdg-open` travando OAuth no Ubuntu, perda de progresso no seek/revisão do player, anotações/cursos que ressuscitam no sync, sobrescrita de dados do Ubuntu ao vincular pasta no Windows, escrita não-atômica em JSON e permissões `0644` nos tokens Linux. |
| 🟠 **Alto** | **14** | Falta de `state` e PKCE no OAuth, falta de `.timeout()` e retry `401`/`429` nas APIs HTTP, injeção na query `q` do Drive, `velocidadeReproducao` presa fora de `1.0x`, `nomeUltimaAula` ignorado na Home, `sidebar` com overflow em `900x600`, symlinks ignorados no Ubuntu e conflito `GtkHeaderBar` vs `TitleBarStyle.hidden`. |
| 🟡 **Médio** | **9** | Cache de estatísticas envenenado em falha de rede, race condition no seletor de pastas do Drive, `404` no `SyncService`, `Slider` disparando dezenas de seeks no streaming, foco de teclado no player e falta de opção "Desvincular do Drive". |
| 🟢 **Baixo** | **3** | `http.Client` não fechado no `dispose`, `temAnotacao` no player consultando chave bruta e flash preto `#000000` na abertura GTK. |

---

## 🔴 ONDA 1 — Críticos (Segurança, Perda de Dados e Travamentos)

### Segurança & Execução de Sistema
1. **Execução arbitrária de arquivos mascarados por `limparExtensao` + `explorer.exe`** (`plataforma_service.dart:25`, `explorador_service.dart:92`, `layout_principal.dart:1465`)
   - *Brecha*: Um arquivo `Aula 01.pdf.exe` ou `Resumo.pdf.bat` dentro de um curso baixado aparece na lista como `Aula 01.pdf` e é executado diretamente ao clicar.
   - *Correção*: Bloquear extensões executáveis (`.exe`, `.bat`, `.cmd`, `.ps1`, `.vbs`, `.lnk`, `.msi`, `.sh`, etc.) em `abrirArquivoLocal` e nunca ocultar extensões fora da allowlist de estudo em `limparExtensao`.
2. **Falta de validação de esquema em `PlataformaService.abrirUrl` (`rundll32`)** (`plataforma_service.dart:8-14`)
   - *Brecha*: `rundll32 url.dll,FileProtocolHandler` aceita qualquer protocolo (`file://`, `ms-msdt:`, caminhos UNC `\\host\share`).
   - *Correção*: Validar estritamente `uri.scheme == 'http' || uri.scheme == 'https'` e `uri.host.isNotEmpty`.
3. **Tokens OAuth em texto plano com permissão `0644` em `~/Documents` no Linux** (`google_auth_service.dart:145, 171`)
   - *Brecha*: No Ubuntu, `hub_gdrive_auth.json` nasce legível por outros usuários locais e exposto na pasta `Documentos`.
   - *Correção*: Aplicar `chmod 600` no Linux após gravar (via arquivo temporário + rename atômico) e mover para diretório de suporte da aplicação ou proteger permissões na criação.

### Travamento & Compatibilidade Ubuntu
4. **`Process.run('xdg-open', ...)` trava o login OAuth indefinidamente no Ubuntu** (`plataforma_service.dart:15-17`, `google_auth_service.dart:260`)
   - *Brecha*: Se o navegador não estava aberto antes, ele herda `stdout`/`stderr` do `Process.run`, impedindo a Future de concluir (inclusive bloqueando o timeout de 3 min) até o usuário fechar o navegador inteiro.
   - *Correção*: Usar `Process.start('xdg-open', [alvo], mode: ProcessStartMode.detached)` no Linux com fallback para `gio open`.
5. **`VideoControllerConfiguration()` padrão no Linux pode causar SIGSEGV/tela preta em GPUs sem `EGLImageKHR`** (`player_video_screen.dart:121-129`)
   - *Brecha*: Em notebooks antigos/VMs/NVIDIA sem `EGL_KHR_gl_texture_2D_image`, `media_kit_video` no Linux pode dar crash ou tela preta.
   - *Correção*: Usar modo software seguro como padrão ou oferecer fallback automático/botão de aceleração de hardware no player.

### Perda de Dados — Player & Persistência
6. **Player sobrescreve progresso para `0%` no seek inicial e desmarca aulas já concluídas (`100%`) ao rever** (`player_video_screen.dart:161-171, 334-360`)
   - *Brecha*: (a) Antes do seek inicial concluir no streaming, `position` emite `00:00` e grava `0%` na nuvem; (b) Reabrir uma aula concluída (`100%`) por >3s desmarca `concluido: false`!
   - *Correção*: Bloquear `_registrarProgressoAtual` enquanto `_seekPendenteSegundos != null` e preservar `concluido: true` quando a aula já estava concluída.
7. **Race condition ao trocar de aula rápido (Next/Prev) + crash pós-`dispose` no Player** (`player_video_screen.dart:258-332`)
   - *Brecha*: Sem contador de versão em `_carregarIndice` e sem `if (!mounted) return;` após `File.exists()` / `_player.open()`, trocar rápido grava progresso na aula errada e fechar rápido crasha o player descartado.
   - *Correção*: Versionar `_carregarIndice` e checar `mounted` após cada `await` + parar vídeo anterior (`_player.stop()`) antes de abrir o próximo.
8. **Fechar a janela (`Alt+F4` ou `X`) não salva progresso do Player nem conclui sync pendente** (`main.dart:14-29`, `barra_janela_hub.dart:123`)
   - *Brecha*: `windowManager.setPreventClose(true)` não está ativo, encerrando o processo sem flush final.
   - *Correção*: Interceptar `onWindowClose` para salvar progresso/flush pendente antes de destruir a janela.
9. **Escrita não-atômica e concorrente nos JSONs (`ArmazenamentoService`)** (`armazenamento_service.dart:49, 81, 117, 153, 187, 220`)
   - *Brecha*: `writeAsString` direto trunca o arquivo; queda de energia ou escrita simultânea corrompe o JSON e `carregar*` retorna `{}` zerando todo o histórico. Além disso, no Ubuntu minimal se `~/Documents` não existir, `writeAsString` falha sem `dir.create(recursive: true)`.
   - *Correção*: Fila/lock por arquivo + `dir.create(recursive: true)` + escrita atômica (`.tmp` → `flush` → `rename`).

### Perda de Dados — Sync & Vínculo Local ↔ Drive
10. **Anotação apagada, curso Drive removido e "Desfazer" conclusão de pasta ressuscitam da nuvem** (`sync_service.dart:76-92, 112-131`, `layout_principal.dart:852, 1350`)
    - *Brecha*:
      - Apagar anotação remove a chave de `_anotacoesGlobais`, mas `sync_service.dart:121` testa `!anotacoesMescladas.containsKey(k)` e ressuscita a nota antiga da nuvem.
      - Remover curso Drive usa um `Set` só em RAM (PC B ou reinício ressuscita o curso).
      - Clicar em **"Desfazer"** após concluir uma pasta restaura timestamps antigos/nulos que perdem no LWW e a nuvem remarca a pasta como 100% em 800ms!
    - *Correção*: Respeitar tombstones com timestamp em `anotacoes` e `cursosDrive`, e carimbar `agoraMs` no "Desfazer".
11. **`_vincularCursoAoDrive` pode sobrescrever progresso real do Ubuntu com zeros locais + `_reapontarPastaCurso` perde `_vinculosDrive`** (`layout_principal.dart:670-722, 757-850`)
    - *Brecha*: Vincular sem fazer pull prévio carimba registros locais legados (`0%`) com `agoraMs`, sobrescrevendo o progresso do Ubuntu; mover/reapontar pasta vinculada deixa `_vinculosDrive` apontando para o caminho antigo (zerando o curso para `0%`).
    - *Correção*: Fazer pull antes da migração, nunca carimbar legado com `agoraMs`, remover chaves locais duplicadas após migrar, e remapear `_vinculosDrive` + `_timestampsAnotacoes` em `_reapontarPastaCurso`.
12. **Split-brain (arquivo `hub_app_sync_v2.json` duplicado) e Lost Update sem `If-Match`/versão no PATCH** (`sync_service.dart:67, 176-180, 204-228`)
    - *Brecha*: Primeiro sync simultâneo em dois PCs cria 2 arquivos `hub_app_sync_v2.json` separados; syncs simultâneos podem sobrescrever a edição do outro PC.
    - *Correção*: Buscar `pageSize: '10'` com `orderBy: 'modifiedTime desc'`, mesclar e apagar duplicatas automaticamente; re-checar `version`/revisão no PATCH.

---

## 🟠 ONDA 2 — Altos (Segurança OAuth, Rede Hostil, Sync & UI)

13. **OAuth sem `state` (CSRF no callback `127.0.0.1`) e sem PKCE (`S256`)** (`google_auth_service.dart:209-218, 275-289`) — adicionar `state` aleatório + PKCE `S256` (RFC 8252).
14. **Modal OAuth fecha ao clicar fora/Esc deixando servidor `127.0.0.1` preso por 3 min + `setStateDialog` pós-dispose** (`dialogo_google_drive.dart:159, 422, 440`) — usar `barrierDismissible: false`, `PopScope`, botão Cancelar funcional que fecha o `HttpServer` e checagem `context.mounted`.
15. **Ausência de `.timeout(...)` em todas as chamadas HTTP e sem retry em `401` / backoff em `429`/`503`** (`google_auth_service.dart`, `google_drive_service.dart`, `sync_service.dart`) — centralizar helper HTTP com timeout de 20s, 1 retry após refresh em `401` e backoff exponencial.
16. **Injeção na query `q` da Drive API (`folderId` com `'`)** (`google_drive_service.dart:81, 111, 234`) — validar IDs com regex `^[a-zA-Z0-9_-]+$` e usar `Uri.encodeComponent`.
17. **Token de streaming do Drive expira em aulas > 1h sem renovação automática** (`player_video_screen.dart:181, 292`) — ao receber erro de rede/401 no player Drive, renovar token e retomar do segundo atual.
18. **`velocidadeReproducao` nunca consegue voltar para `1.0x`** (`sync_service.dart:133-138`) — adicionar `velocidadeAtualizadaEmMs` (LWW) em vez de sobrescrever sempre que local for `1.0x`.
19. **Retomar subpasta do Drive gera chaves `sync://<subId>/...` erradas em vez de `sync://<rootId>/...`** (`layout_principal.dart:447-455, 1123-1147`) — persistir a trilha do Drive no `EstadoApp`.
20. **`nomeUltimaAula` ignorado na `TelaBoasVindas` (exibe ID bruto do Drive)** (`tela_boas_vindas.dart:371-375`) e **"Retomar aula" desconectado abre navegador indevidamente** (`layout_principal.dart:457-462`).
21. **Case-sensitivity no Windows (`d:\` vs `D:\`), `sync://` (maiúsculas/espaços/Unicode NFC vs NFD) e `.trim()` quebrando pastas POSIX com espaço final** (`explorador_service.dart:34`, `item_explorador.dart:32-40`).
22. **Symlinks válidos ignorados no Ubuntu/Windows** (`explorador_service.dart:176, 440`) — resolver tipo com `FileSystemEntity.type(..., followLinks: true)` + proteção contra ciclos.
23. **Crash com `NaN`/`Infinity` em `ProgressoArquivo`/`EstadoApp`/`carregarTimestampsAnotacoes`** (`progresso_arquivo.dart:71, 89, 208`) e **crash `ArgumentError` se `playlistCaminhos` vier vazia** (`player_video_screen.dart:111`).
24. **Overflow vertical na `SidebarHub` em `900x600`** (`sidebar_hub.dart:132, 290`) e **conflito `GtkHeaderBar`/`first_frame_cb` vs `window_manager` no Ubuntu** (`linux/runner/my_application.cc:18, 46`, `lib/main.dart:14-29`).
25. **`_reapontarPastaCurso` permite colisão com curso existente ou subpasta do mesmo curso** (`layout_principal.dart:767-812`) + **Argument Injection com vírgula `,` no `explorer.exe`** (`plataforma_service.dart:25`).
26. **`calcularEstatisticasRecursivas` do Drive envenena o cache com `0%` em falha de rede e faz N+1 sequencial** (`google_drive_service.dart:166-222`).

---

## 🟡 ONDA 3 — Médios e Baixos (Polimento e Estabilidade Fina)

27. **`_syncFileIdCache` obsoleto (404)** não recria o arquivo em `SyncService` + **boundary multipart fixo** (`sync_service.dart:67, 236, 249`).
28. **Falta opção "Desvincular do Drive"** e **`_removerCurso` deixa vínculo zumbi em `_vinculosDrive`** (`layout_principal.dart:852`).
29. **Sync periódico cancela clique em pasta do Drive (`++_versaoCarregamento` compartilhado)** (`layout_principal.dart:382`) e **desconectar durante sync em voo volta status para `sincronizado`** (`layout_principal.dart:309`).
30. **Slider do player dispara seeks por frame no streaming** (usar `onChangeEnd`) e **foco de teclado em botões quebra `Espaço`/`←`/`→`** (`player_video_screen.dart:616, 769`).
31. **Race condition no `_SeletorPastaDriveDialog`** ao trocar abas rápido (`dialogo_google_drive.dart:510`).
32. **`mostrarDialogoProgresso` zera `posicaoSegundos`/`duracaoSegundos`** ao ajustar progresso manualmente (`dialogos_hub.dart:319`).
33. **Atalhos do Drive (`shortcut`) e Google Docs nativos** não tratados (`google_drive_service.dart:281`).
34. **Múltiplas instâncias no Linux (`G_APPLICATION_NON_UNIQUE`)**, `APPLICATION_ID` genérico (`com.example.hub_app`), `CFLAGS/CXXFLAGS="-march=x86-64"` para `mimalloc` e ícone/desktop embutidos no `.tar.gz` (`linux/`, `build-linux.yml`).
35. **`temAnotacao` no player consulta chave bruta**, `http.Client` sem `close()` e flash preto `#000000` na abertura GTK.
