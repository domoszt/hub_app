# Contexto Técnico — HUB App (`hub_app`)

> Mantido pelo **Guardião de Contexto**.
> Última atualização: 2026-12-19 (versão `2.2.0+5` — Blindagem completa de segurança, OAuth PKCE+state, escrita atômica `.tmp`/`.bak`, Sync resiliente sem no-op PATCH, Player blindado e UX/Linux polish pós-auditorias).

---

## 1. Visão Geral do Projeto

- **Nome do pacote**: `hub_app` (`version: 2.2.0+5`, `publish_to: none`)
- **Propósito**: Aplicativo desktop de estudos (**HUB de Estudos**) multiplataforma que unifica pastas locais de cursos e pastas do **Google Drive** em uma plataforma completa de videoaulas — com progresso automático por segundo, player embutido estilo YouTube (local e streaming), anotações com minutagens clicáveis `[mm:ss]`, sincronização automática em nuvem via `appDataFolder` da própria conta Google e vínculo bidirecional entre cursos locais (Windows) e pastas equivalentes no Drive (Ubuntu).
- **Plataformas alvo**: **Windows Desktop** (`windows/`) e **Ubuntu Linux Desktop** (`linux/`).

---

## 2. Stack e Dependências Verificadas

- **Flutter**: `3.44.9` (`stable`) | **Dart SDK**: `3.12.2` | **Linter**: `flutter_lints: ^6.0.0`
- **Dependências principais** (`pubspec.yaml`):
  - `google_fonts: ^8.2.1`
  - `file_selector: ^1.1.0`
  - `path_provider: ^2.1.6`
  - `path: ^1.9.1`
  - `http: ^1.6.0` (OAuth 2.0 loopback PKCE/state, Google Drive API v3 e Sync `appDataFolder`)
  - `crypto: ^3.0.7` (SHA-256 para PKCE `S256` no fluxo OAuth 2.0)
  - `media_kit: ^1.2.6`, `media_kit_video: ^2.0.1`, `media_kit_libs_video: ^1.0.7` (player de vídeo nativo `libmpv` com suporte a streaming HTTP autenticado)
  - `window_manager: ^0.5.2` (janela frameless `TitleBarStyle.hidden` + tela cheia real)
- **Dev dependencies**: `flutter_test`, `flutter_lints`, `path_provider_platform_interface`.

---

## 3. Estrutura Real do Repositório

```text
hub_app/
├── AGENTS.md                                  # Regras permanentes (Modo Diretor + 7 Papéis)
├── .agents/skills/sistema-7-papeis/SKILL.md   # Playbook detalhado dos 7 papéis
├── .github/workflows/build-linux.yml          # CI/CD GitHub Actions para build Ubuntu Linux x64
├── docs/
│   ├── CONTEXTO_TECNICO.md                    # Este mapa técnico vivo
│   └── screenshots/                           # Capturas exibidas no README.md
├── lib/
│   ├── main.dart                              # Entrypoint, MediaKit/WindowManager init e HubApp
│   ├── models/
│   │   ├── item_explorador.dart               # OrigemItem, ItemExplorador, chaves gdrive:// e sync://
│   │   ├── progresso_arquivo.dart             # ProgressoArquivo (com atualizadoEmMs), EstatisticasProgresso, EstadoApp, extrairMinutagens
│   │   └── preferencias_listagem.dart         # CriterioOrdenacao, FiltroTipo, FiltroStatus, NoArvore
│   ├── services/
│   │   ├── armazenamento_service.dart         # Persistência JSON 100% interna (cursos, progresso, anotações, vínculos, metadados)
│   │   ├── explorador_service.dart            # Caminhos, listagem assíncrona, ordenação natural, filtros unificados e resolução sync://
│   │   ├── google_auth_service.dart           # OAuth 2.0 Desktop loopback (drive.readonly + drive.appdata + userinfo.email) + 1-clique embutido
│   │   ├── google_drive_service.dart          # Google Drive API v3 (listagem paginada, cache, progresso recursivo, streaming alt=media)
│   │   ├── sync_service.dart                  # Sincronização bidirecional via appDataFolder (last-write-wins por aula/anotação)
│   │   └── plataforma_service.dart            # Abertura cross-platform de URLs/arquivos (Windows rundll32/explorer e Linux xdg-open)
│   └── ui/
│       ├── screens/
│       │   ├── layout_principal.dart          # Orquestração Home ↔ Explorador (Local + Drive + Sync + Vínculo Local↔Drive)
│       │   └── player_video_screen.dart       # Player embutido estilo YouTube (local + streaming Drive, sem controles de janela)
│       └── widgets/
│           ├── tela_boas_vindas.dart          # Landing Page com status Conta Google/Sync e cards com badges de nuvem
│           ├── barra_janela_hub.dart          # Barra frameless integrada (DragToMoveArea + controles)
│           ├── sidebar_hub.dart               # Meus Cursos (Local/Drive/Vinculado), Explorador e Últimas Anotações
│           ├── card_progresso_pasta.dart      # Card de progresso (X de Y aulas • Z%)
│           ├── item_arquivo.dart              # Card alinhado de pasta/vídeo/texto com botão player externo
│           ├── dialogos_hub.dart              # Modais de curso, progresso e anotações com chips de minutagem [mm:ss]
│           └── dialogo_google_drive.dart      # Modais de fonte do curso, Conta Google & Sync 1-clique e seletor de pastas Drive
├── linux/                                     # Runner nativo Ubuntu Linux (título "HUB")
├── windows/                                   # Runner nativo Windows Desktop (título "HUB")
└── test/
    ├── services_test.dart                     # Testes unitários de modelos, explorador e armazenamento
    ├── google_drive_test.dart                 # Testes unitários de OAuth loopback, Drive API v3, SyncService e chaves sync://
    └── widget_test.dart                       # Testes de widget/integração (Landing Page, fluxos locais, Drive, sync e resiliência)
```

---

## 4. Persistência de Dados e Sincronização

O aplicativo **nunca cria nem escreve arquivos** dentro das pastas de cursos do usuário (nem no HD local, nem no Google Drive). Tudo fica centralizado em `<AppDocuments>/` e sincronizado opcionalmente na pasta oculta `appDataFolder` da conta Google:

| Arquivo Local (`<AppDocuments>/`) | Conteúdo |
| :--- | :--- |
| `hub_cursos.json` | Mapa `{ "<caminho_ou_gdrive>": "<nome_exibicao>" }` |
| `hub_progresso.json` | Mapa `{ "<chave>": { "progresso", "concluido", "posicaoSegundos", "duracaoSegundos", "atualizadoEmMs" } }` |
| `hub_anotacoes.json` | Mapa `{ "<chave>": "<texto>" }` |
| `hub_anotacoes_meta.json` | Timestamps `atualizadoEmMs` por anotação (para merge *last-write-wins*) |
| `hub_vinculos.json` | Vínculos `{ "<caminhoLocal>": "gdrive://folder/<id>" }` |
| `hub_estado.json` | `{ "ultimaPastaAberta", "ultimoCursoRaiz", "ultimaAulaAberta", "velocidadeReproducao", "velocidadeAtualizadaEmMs" }` |
| `hub_cursos_removidos.json` | Tombstones `{ "gdrive://folder/<id>": removidoEmMs }` para remoções sincronizadas |
| `hub_gdrive_auth.json` | Sessão OAuth local (`chmod 600` no Linux; fora do Git; nunca enviado ao repositório) |

- **Credenciais de build 1-clique**: `gdrive_config.json` (ignorado no `.gitignore`) injetado via `--dart-define-from-file=gdrive_config.json`.
- **Chaves canônicas de vínculo Local ↔ Drive**: `sync://<driveFolderId>/<caminhoRelativoComBarras>`, permitindo assistir localmente no Windows e continuar do segundo exato via Google Drive no Ubuntu (e vice-versa).

---

## 5. Estado Atual de Qualidade

- **`flutter analyze`**: **0 issues**.
- **`flutter test`**: **39/39 testes passando** (unitários de segurança/persistência atômica/backup `.bak`, OAuth PKCE+state+single-flight, Drive API v3 com retry 401 e cache resiliente, Sync `appDataFolder` com tombstones e no-op PATCH avoidance, e testes de widget/integração incluindo janela mínima `900x600`).
- **Build Windows Release**: verificado (`v2.2.0`, `hub_app.exe` abrindo com `STDERR` vazio).
- **Build Ubuntu Linux**: automatizado via `.github/workflows/build-linux.yml` (`ubuntu-24.04` + `-march=x86-64` + `libepoxy-dev`, verificado em `v2.2.0`).

---

## 6. Histórico de Auditorias (Concluídas na `v2.2.0`)

- **Auditoria QA (6 agentes — 3 Windows + 3 Ubuntu, 35 achados)**: [01_AUDITORIA_QA_6_AGENTES_V2.1.1.md](./auditorias/01_AUDITORIA_QA_6_AGENTES_V2.1.1.md) — **Resolvida na `v2.2.0`**.
- **Auditoria Dev Squad (Design UI/UX + Code Review + Arquitetura)**: [02_AUDITORIA_DEV_SQUAD_V2.1.1.md](./auditorias/02_AUDITORIA_DEV_SQUAD_V2.1.1.md) — **Resolvida na `v2.2.0`**.

---

## 7. Decisões Arquiteturais (ADRs)

- **ADR-001 / ADR-002 (2026-12-11)**: Sistema Operacional de 7 Papéis + Modo Diretor (Orquestrador Automático).
- **ADR-003 (2026-12-11)**: Migração do progresso para armazenamento 100% interno (`hub_progresso.json`), eliminando `.progresso.json` nas pastas do usuário.
- **ADR-004 (2026-12-11)**: Player embutido híbrido com `media_kit` + janela frameless via `window_manager` (controles de janela ocultos durante reprodução de vídeo).
- **ADR-005 (2026-12-14)**: Landing Page de Boas-Vindas (`tela_boas_vindas.dart`) em tela cheia sem sidebar na abertura do app.
- **ADR-006 (2026-12-14)**: Minutagens clicáveis `[mm:ss]` nas anotações e reapontamento de pasta local movida (`remapearCaminho`).
- **ADR-007 (2026-12-19)**: HUB App v2 — Multiplataforma Windows + Ubuntu Linux, integração Google Drive somente leitura (`drive.readonly`), sincronização em nuvem sem backend próprio via `drive.appdata` (`appDataFolder`) e vínculo bidirecional Local ↔ Drive usando chaves relativas `sync://<driveFolderId>/<relativo>`.
- **ADR-008 (2026-12-19)**: Hardening `v2.2.0` — OAuth PKCE (`S256`) + `state` anti-CSRF + `chmod 600` (Linux), bloqueio de executáveis/URLs não-HTTP, escrita atômica `.tmp`/`.bak` serializada por arquivo, tombstones persistentes de remoção/anotações, no-op PATCH avoidance, player blindado contra corridas/perda de progresso e menu `⋮` na sidebar.
