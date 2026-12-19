# Backlog Futuro — Auditoria Completa `/dev-squad` — HUB App `v2.1.1+4` (Windows + Ubuntu Linux)

> **Status**: Tarefa futura (backlog salvo em modo somente leitura — nenhum código de produção alterado).
> **Data**: 2026-12-19 | **Versão auditada**: `2.1.1+4` (`3a3c7c6`).
> **Especialistas envolvidos**: Diretor de Design (UI/UX), Code Reviewer (Auditor) e Arquiteto / Tech Lead.
> **Auditoria complementar (QA 6 agentes)**: [01_AUDITORIA_QA_6_AGENTES_V2.1.1.md](./01_AUDITORIA_QA_6_AGENTES_V2.1.1.md)

---

## 1. Auditoria de Design (UI/UX) — Windows & Ubuntu

### Crítico (P0)
- [ ] **C1. Card Hero da Landing Page ignora `nomeUltimaAula`**: exibe o ID bruto do Drive (`gdrive://file/...`) em vez do nome real (`tela_boas_vindas.dart:371-375`).
- [ ] **C2. Responsividade na janela mínima `900×600`**:
  - `SidebarHub` estoura verticalmente (`~638px > 600px`) esmagando "Últimas Anotações" (`sidebar_hub.dart:132, 290`).
  - Cabeçalho do Explorador reduz o título da pasta para ~6 caracteres em `900px` de largura e deixa < 2 cards visíveis em `600px` de altura (`layout_principal.dart:1785-2045`) → migrar para `CustomScrollView` (slivers) e busca adaptativa.
- [ ] **C3. Controles de janela ausentes no `PlayerVideoScreen` em modo janela**: sem minimizar/maximizar/fechar enquanto o player está aberto fora do fullscreen (`player_video_screen.dart:432`).

### Alto (P1)
- [ ] **A1. Vínculo Local ↔ Drive sem "Desvincular" nem visualização da pasta vinculada** (`sidebar_hub.dart:207`, `layout_principal.dart:666`).
- [ ] **A2. Superlotação na Sidebar (`MEUS CURSOS`)**: 3 botões inline esmagam o nome do curso → agrupar ações secundárias em menu `⋮` (`PopupMenuButton`) + clique direito.
- [ ] **A3. Sem feedback de loading na Landing Page ao abrir curso do Drive**: demora 1–3s sem spinner (`layout_principal.dart:981, 1717`).
- [ ] **A4. Diferenciação visual fraca entre Curso Local / Local Vinculado / Drive**: badges discretos (`Local`, `Local • Sync`, `Drive`) preservados mesmo quando 100% concluído.
- [ ] **A5. Ergonomia de barra de janela no Ubuntu (GNOME / Wayland)**: avaliar `TitleBarStyle.normal` no Linux ou controles no padrão GNOME com suporte a resize nas bordas.
- [ ] **A6. Acesso à Conta Google & Status de Sync offline bloqueados dentro do Explorador**: adicionar rodapé de status clicável na `SidebarHub`.

### Médio / Baixo (P2)
- [ ] **M1.** Remover costura horizontal entre `BarraJanelaHub` e o `RadialGradient` da Landing Page.
- [ ] **M2.** Atualizar copy do 1º uso para refletir Google Drive + Sync.
- [ ] **M3.** Modal de Anotações: pausar vídeo ou ler posição ao vivo no `+ Marcar`, scroll interno em `600px` e confirmação ao fechar com texto não salvo.
- [ ] **M4.** Padronizar `borderRadius: 12`, adicionar `Enter` (`onSubmitted`) em `mostrarDialogoNomearCurso` e `PopScope` no modal OAuth.
- [ ] **M5.** Corrigir tooltip/botão `"Abrir no player externo"` → `"Abrir no navegador"` para vídeos do Drive (`item_arquivo.dart:176`, `player_video_screen.dart:882`).
- [ ] **M6.** Atalhos de teclado no Explorador (`Ctrl+F`, `Alt+←`, `Esc`, `F5`) e legenda `?` + fix de foco no Player.
- [ ] **B1–B3.** Contraste WCAG AA em textos `white54`/`white38`, alinhamento de altura entre cards da Home e indicador de cálculo de estatísticas nos cards Drive.

---

## 2. Auditoria de Code Review — Qualidade, Performance e Testes

### Bloqueante
- [ ] **CR1. Cascata de I/O e sync a cada 3s no Player**: `PlayerVideoScreen._registrarProgressoAtual` invalida todos os caches, reescreve `hub_progresso.json`, recalcula todos os cursos e agenda sync a cada 3s → usar atualização incremental $O(1)$ de estatísticas + debounce adaptativo (30–60s durante vídeo; flush no pause/troca/fechamento).
- [ ] **CR2. Sync periódico de 15s faz `PATCH` incondicional e `setState` global**: só enviar `PATCH` quando houver divergência (*dirty-flag* / comparação de payload) e pausar timer com app em segundo plano.
- [ ] **CR3. Rebuild completo do `PlayerVideoScreen` a cada tick de posição + `seek()` por pixel no `Slider`**: mover posição/duração para `ValueNotifier<Duration>` e disparar `seek` só em `onChangeEnd`.
- [ ] **CR4. 3 instâncias de `http.Client` nunca fechadas (`close()`)**: compartilhar `http.Client` e fechar em `dispose()`.
- [ ] **CR5. `_reapontarPastaCurso` perde `_vinculosDrive` e `_timestampsAnotacoes`** (`layout_principal.dart:757-850`).
- [ ] **CR6. Diálogo OAuth (`barrierDismissible` ineficaz + `setStateDialog` pós-dispose)** (`dialogo_google_drive.dart:159, 422, 440`).

### Importante (Refatoração & Cobertura de Testes)
- [ ] **CR7. Quebrar arquivos inchados**:
  - `layout_principal.dart` (2.147 LOC) → `HubController` + `ExploradorController` + `ExploradorHeader` + `BannerContinuarEstudo`.
  - `player_video_screen.dart` (932 LOC) → `PlayerTopoOverlay` + `PlayerControlesInferiores` + `PlayerErroView`.
  - `tela_boas_vindas.dart` (897 LOC) → `HomePrimeiroUso` + `HomeCardContinuar` + `HomeGradeCursos`.
  - `dialogo_google_drive.dart` (684 LOC) → 3 arquivos dedicados (`dialogo_fonte_curso`, `dialogo_conta_google`, `seletor_pasta_drive_dialog`).
- [ ] **CR8. Remover duplicação e código morto**: apagar `ordenarEntidades`/`filtrarEntidades` legados em `ExploradorService`, unificar `SyncService.mesclarEstado`, extrair helper genérico em `ArmazenamentoService` e helper `obterProgressoItem`.
- [ ] **CR9. TTL/LRU nos caches do `GoogleDriveService`** + botão "Atualizar pasta do Drive" (`forcarAtualizacao: true`).
- [ ] **CR10. Cobertura de testes faltante**: adicionar testes para `PlayerVideoScreen` (0%), `dialogo_google_drive.dart` (0%), `PlataformaService` (0%), caminhos POSIX em `services_test.dart`, e bordas HTTP 401/404/500/paginação em `google_drive_test.dart`.

---

## 3. Auditoria Arquitetural — Multiplataforma, Sync v3 & Distribuição

### Decisões Arquiteturais Futuras (ADRs Planejadas)
- **ADR-008 (Camadas com `ChangeNotifier` + `Repositories`)**: separar `models/`, `repositories/` (I/O puro atômico), `services/` (stateless), `controllers/` (`BibliotecaController`, `ExploradorController`, `SyncController`) e `ui/` fina — zero dependências pesadas externas.
- **ADR-009 (Persistência Atômica & Diretório Padrão do SO)**: escrita atômica (`.tmp` → `flush` → `.bak` → `rename`) + migração transparente de `Documents/` para `ApplicationSupportDirectory` (`%APPDATA%\hub_app` no Windows, `~/.local/share/hub_app` no Linux com `chmod 600` nos tokens).
- **ADR-010 (Sync v3 para Dual-Boot & 2.000+ aulas)**:
  - Calibração de *clock skew* (Windows RTC local vs Ubuntu RTC UTC) via header HTTP `Date` + Hybrid Logical Clock (HLC).
  - Tombstones persistidos para exclusão de cursos Drive e anotações + `dirty-flag` + checagem de `md5Checksum`/`If-Match`.
  - Compressão `gzip` no `hub_app_sync_v2.json` + pool paralelo (6–8 requests) na travessia do Drive + recuperação automática de token `401` em aulas > 1h.
- **ADR-011 (Empacotamento Nativo & CI/CD Unificado)**:
  - Atualizar `APPLICATION_ID` Linux (sair de `com.example.hub_app`) e `Runner.rc` Windows; embutir ícone nativo + `.desktop` e fonte `Inter` offline.
  - Matrix CI (`windows-latest` + `ubuntu-24.04`) gerando pacote **`.deb`** no Ubuntu (declarando `Depends: libmpv2, libgtk-3-0`) e `.zip` Windows automaticamente.
  - `UpdateCheckService` leve consultando GitHub Releases API (`releases/latest`) para avisar sobre novas versões.

---

## Plano Macro Sugerido para Execução Futura

1. **Fase 1 (Estabilidade & Segurança Crítica)**: correções da Onda 1 da Auditoria QA + escrita atômica + cascata de 3s do player + `xdg-open` detached no Ubuntu.
2. **Fase 2 (Refatoração & UI `900×600`)**: extração de controllers/widgets do `LayoutPrincipal`, correções P0/P1 de Design (Hero Card, Sidebar menu `⋮`, Desvincular Drive, controles de janela no Player).
3. **Fase 3 (Sync v3 & OAuth Hardening)**: PKCE + `state`, calibração de clock dual-boot, tombstones persistidos, dirty-flag + gzip + recovery de token em aulas > 1h.
4. **Fase 4 (Distribuição Profissional Windows + Ubuntu)**: pacote `.deb` com `libmpv2` + ícone oficial + fonte `Inter` offline + CI matrix + notificação de atualização.
