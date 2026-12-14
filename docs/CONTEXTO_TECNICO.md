# Contexto Técnico — HUB App (`hub_app`)

> Mantido pelo **Guardião de Contexto**.
> Última atualização: 2026-12-11 (após conclusão das Fases 1, 2, 3, 4A, 4B e janela frameless).

---

## 1. Visão Geral do Projeto

- **Nome do pacote**: `hub_app` (`version: 1.0.0+1`, `publish_to: none`)
- **Propósito**: Aplicativo desktop de estudos (**HUB de Estudos**) que transforma pastas locais de cursos em uma plataforma completa de videoaulas offline: atalhos favoritos com `%` ao vivo, continuidade ("Continuar de onde parei"), filtros por tipo/status, busca rápida, conclusão de módulos inteiros, anotações por aula e **player embutido híbrido** estilo YouTube com progresso automático por segundo.
- **Plataforma alvo**: **Windows Desktop** (`windows/`).

---

## 2. Stack e Dependências Verificadas

- **Flutter**: `3.44.9` (`stable`) | **Dart SDK**: `3.12.2` | **Linter**: `flutter_lints: ^6.0.0`
- **Dependências principais** (`pubspec.yaml`):
  - `google_fonts: ^8.2.1`
  - `file_selector: ^1.1.0`
  - `path_provider: ^2.1.6`
  - `path: ^1.9.1`
  - `media_kit: ^1.2.6`, `media_kit_video: ^2.0.1`, `media_kit_libs_video: ^1.0.7` (player de vídeo nativo `libmpv`)
  - `window_manager: ^0.5.2` (janela frameless `TitleBarStyle.hidden` + tela cheia real do Windows)
- **Dev dependencies**: `flutter_test`, `flutter_lints`, `path_provider_platform_interface`.

---

## 3. Estrutura Real do Repositório

```text
hub_app/
├── AGENTS.md                                  # Regras permanentes (Modo Diretor + 7 Papéis)
├── .agents/skills/sistema-7-papeis/SKILL.md   # Playbook detalhado dos 7 papéis
├── docs/CONTEXTO_TECNICO.md                   # Este mapa técnico vivo
├── lib/
│   ├── main.dart                              # Entrypoint, MediaKit/WindowManager init e HubApp
│   ├── models/
│   │   ├── progresso_arquivo.dart             # ProgressoArquivo, EstatisticasProgresso, EstadoApp, formatarDuracao
│   │   └── preferencias_listagem.dart         # CriterioOrdenacao, FiltroTipo, FiltroStatus, NoArvore
│   ├── services/
│   │   ├── armazenamento_service.dart         # Persistência 100% interna (JSONs em AppDocuments)
│   │   └── explorador_service.dart            # Caminhos (package:path), listagem/cache assíncronos, ordenação natural
│   └── ui/
│       ├── screens/
│       │   ├── layout_principal.dart          # Tela principal (continuidade, busca, filtros, lista)
│       │   └── player_video_screen.dart       # Player embutido estilo YouTube (Stack + auto-hide + tela cheia real)
│       └── widgets/
│           ├── tela_boas_vindas.dart          # Landing Page de entrada (1º uso e recorrente, sem sidebar)
│           ├── barra_janela_hub.dart          # Barra frameless integrada (DragToMoveArea + controles)
│           ├── sidebar_hub.dart               # Sidebar compacta (Meus Cursos com %, Explorador, Anotações)
│           ├── card_progresso_pasta.dart      # Card de progresso (X de Y aulas • Z%)
│           ├── item_arquivo.dart              # Card alinhado de pasta/vídeo/texto com botão player externo
│           └── dialogos_hub.dart              # Diálogos com dispose() seguro de TextEditingController
├── test/
│   ├── services_test.dart                     # 12 testes unitários de modelos e serviços
│   └── widget_test.dart                       # 7 testes de widget/integração com pastas temporárias
└── windows/runner/main.cpp                    # Título nativo da janela atualizado para "HUB"
```

---

## 4. Persistência de Dados (100% Interna — Zero Poluição nas Pastas)

O aplicativo **nunca cria nem escreve arquivos** dentro das pastas de cursos do usuário. Tudo fica centralizado em `<AppDocuments>/`:

| Arquivo | Conteúdo |
| :--- | :--- |
| `hub_cursos.json` | Mapa `{ "<caminho_normalizado>": "<nome_exibicao>" }` |
| `hub_anotacoes.json` | Mapa `{ "<caminho_arquivo>": "<texto>" }` |
| `hub_progresso.json` | Mapa `{ "<caminho_arquivo>": { "progresso", "concluido", "posicaoSegundos", "duracaoSegundos" } }` |
| `hub_estado.json` | `{ "ultimaPastaAberta", "ultimoCursoRaiz", "ultimaAulaAberta", "velocidadeReproducao" }` |

---

## 5. Estado Atual de Qualidade

- **`flutter analyze`**: **0 issues**.
- **`flutter test`**: **19/19 testes passando** (modelos, serviços assíncronos, persistência interna, bordas de caminho/JSON e fluxos de UI).
- **Performance**: zero I/O síncrono na thread de UI (`build()`, `ListView.builder` e `.sort()`), estatísticas recursivas assíncronas com cache em memória e `followLinks: false`.
- **Player de vídeo**: `media_kit` com renderização compatível (`enableHardwareAcceleration: false`, `hwdec: 'no'`), retomada no segundo exato, conclusão automática em `>= 90%`, velocidade persistida, tela cheia real estilo YouTube com auto-hide e botão discreto **"Abrir no player externo"**.

---

## 6. Decisões Arquiteturais (ADRs)

- **ADR-001 / ADR-002 (2026-12-11)**: Sistema Operacional de 7 Papéis + Modo Diretor (Orquestrador Automático).
- **ADR-003 (2026-12-11)**: Migração do progresso para armazenamento 100% interno (`hub_progresso.json`), eliminando `.progresso.json` nas pastas do usuário e `attrib +h`.
- **ADR-004 (2026-12-11)**: Adoção de player embutido híbrido com `media_kit` (renderização software compatível no Windows) mantendo abertura externa opcional + janela frameless via `window_manager`.
- **ADR-005 (2026-12-14)**: Adoção de Landing Page de Boas-Vindas (`tela_boas_vindas.dart`) em tela cheia sem sidebar na abertura do app, substituindo o redirecionamento imediato para a última pasta e oferecendo retomada direta no player ou abertura do módulo.
