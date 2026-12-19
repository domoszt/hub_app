# HUB App — Plataforma Desktop de Estudos (Windows & Ubuntu Linux)

![Version](https://img.shields.io/badge/Version-2.0.0-3B82F6?style=flat-square)
![Flutter](https://img.shields.io/badge/Flutter-3.44-02569B?style=flat-square&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.12-0175C2?style=flat-square&logo=dart&logoColor=white)
![Windows](https://img.shields.io/badge/Windows-Desktop-0078D6?style=flat-square&logo=windows&logoColor=white)
![Ubuntu](https://img.shields.io/badge/Ubuntu-Linux%20x64-E95420?style=flat-square&logo=ubuntu&logoColor=white)
![Tests](https://img.shields.io/badge/Tests-29%20passing-22C55E?style=flat-square)

O **HUB App** transforma pastas locais de cursos e pastas do **Google Drive** em uma **plataforma completa de estudos multiplataforma** — com player embutido estilo YouTube (offline ou streaming), retomada no segundo exato, anotações com minutagens clicáveis `[mm:ss]` e **sincronização automática entre Windows e Ubuntu Linux** usando sua própria conta Google, **sem criar nem poluir nenhum arquivo dentro das suas pastas**.

---

## Prévia da Interface

### Tela Inicial ("Ambiente de Estudo" + Conta Google & Sync)
![Landing Page do HUB App v2](docs/screenshots/landing_page.png)

### Explorador de Curso e Progresso por Módulo
![Explorador de Curso do HUB App](docs/screenshots/explorador_curso.png)

---

## Principais Recursos (v2.0)

### ☁️ Google Drive + Sincronização Automática (Windows ↔ Ubuntu)
- **Conta Google Única**: conecte sua conta Google (OAuth 2.0 Desktop) para acessar cursos direto do **Google Drive** (*Meu Drive* e *Compartilhados comigo*) em modo **somente leitura**.
- **Streaming no Player Embutido**: assista videoaulas do Google Drive diretamente no player do HUB sem precisar baixar o curso inteiro para o HD — ideal para notebooks com pouco espaço.
- **PDFs e Apostilas no Navegador**: materiais em texto/PDF do Google Drive abrem direto no navegador padrão do sistema.
- **Sync Automático na Nuvem (`appDataFolder`)**: progresso, anotações, cursos do Drive e velocidade de reprodução sincronizam automaticamente na pasta oculta do app na sua própria conta Google — **100% gratuito e sem servidor externo**, com resolução de conflitos por última alteração (*last-write-wins*).
- **Vínculo Bidirecional Local ↔ Google Drive**: no Windows, você pode vincular uma pasta local do PC à pasta equivalente no Google Drive. Assim você estuda **offline e instantâneo no Windows** e continua **do segundo exato no Ubuntu via Google Drive** (e vice-versa).

### 🎬 Player Embutido Híbrido (`media_kit` / `libmpv`)
- Vídeo de ponta a ponta estilo YouTube com controles flutuantes, auto-ocultação do mouse e tela cheia real (sem controles de janela atrapalhando a aula).
- **Progresso automático por segundo** e conclusão automática ao atingir `>= 90%`.
- Velocidade de reprodução (`0.5x` a `2.0x`) memorizada, navegação Próxima/Anterior aula e modo híbrido (**"Abrir no player externo"** para locais / **"Abrir no navegador"** para Drive).

### 📝 Anotações Inteligentes e Organização
- **Minutagens clicáveis `[mm:ss]`**: insira o tempo atual do vídeo com 1 clique (`+ Marcar [mm:ss]`) e clique nos chips gerados para pular direto para aquele momento da aula.
- **Reapontar pasta movida**: mudou um curso local de pasta ou HD? Reaponte em 1 clique preservando 100% do progresso e das anotações.
- **Ordenação natural** (`Aula 2` antes de `Aula 10`), busca instantânea na pasta, filtros combinados por tipo (*Vídeos / Textos*) e status (*Não assistidas / Em andamento / Concluídas*) e conclusão de módulo inteiro com **Desfazer**.
- **Persistência 100% Interna**: zero arquivos ocultos ou `.progresso.json` dentro das pastas de estudo.

---

## Atalhos de Teclado no Player

| Tecla | Ação |
| :--- | :--- |
| `Espaço` | Play / Pause |
| `←` / `→` | Voltar / Avançar 10 segundos |
| `F` ou duplo clique | Alternar Tela Cheia real |
| `M` | Mudo / Ativar som |
| `Esc` | Sair da tela cheia ou voltar para a lista |

---

## Arquitetura do Projeto

```text
lib/
├── main.dart                           # Entrypoint, MediaKit/WindowManager e HubApp
├── models/
│   ├── item_explorador.dart            # Modelo unificado (Local / Drive) e chaves gdrive:// e sync://
│   ├── progresso_arquivo.dart          # ProgressoArquivo, EstatisticasProgresso, EstadoApp e extrairMinutagens
│   └── preferencias_listagem.dart      # Enums de ordenação, filtros e árvore de pastas
├── services/
│   ├── armazenamento_service.dart      # Persistência JSON 100% interna
│   ├── explorador_service.dart         # Listagem assíncrona, ordenação natural, filtros e cache recursivo
│   ├── google_auth_service.dart        # OAuth 2.0 Desktop loopback + credenciais embutidas opcionais
│   ├── google_drive_service.dart       # Google Drive API v3 (listagem paginada, cache e streaming)
│   ├── sync_service.dart               # Sincronização em nuvem via appDataFolder (last-write-wins)
│   └── plataforma_service.dart         # Abertura nativa multiplataforma (Windows e Linux)
└── ui/
    ├── screens/
    │   ├── layout_principal.dart       # Orquestração Home ↔ Explorador (Local + Drive + Sync)
    │   └── player_video_screen.dart    # Player embutido estilo YouTube (offline + streaming)
    └── widgets/
        ├── tela_boas_vindas.dart       # Landing Page com status de conta/sync e grade de cursos
        ├── barra_janela_hub.dart       # Barra de janela frameless
        ├── sidebar_hub.dart            # Meus Cursos (Local/Drive/Vinculado), Explorador e Anotações
        ├── card_progresso_pasta.dart   # Card de resumo de progresso da pasta
        ├── item_arquivo.dart           # Card de módulo, vídeo ou texto
        ├── dialogos_hub.dart           # Modais de curso, progresso e anotações com minutagens
        └── dialogo_google_drive.dart   # Modais de fonte do curso, Conta Google & Sync e seletor Drive
```

---

## Como Executar e Compilar

### Windows Desktop
**Pré-requisitos**: Flutter SDK `3.44+` + Visual Studio (carga de trabalho *Desenvolvimento para desktop com C++*).

```powershell
flutter pub get
flutter analyze
flutter test
flutter build windows --release
```
*(Executável gerado em `build\windows\x64\runner\Release\hub_app.exe`.)*

### Ubuntu Linux Desktop (x64)
**Pré-requisitos**: Flutter SDK `3.44+` e bibliotecas GTK3 / `libmpv`:

```bash
sudo apt update && sudo apt install -y \
  clang cmake ninja-build pkg-config \
  libgtk-3-dev liblzma-dev libglu1-mesa \
  libmpv-dev mpv

flutter pub get
flutter analyze
flutter test
flutter build linux --release
```
*(Executável gerado em `build/linux/x64/release/bundle/hub_app`.)*

### Opcional: Build com Login Google em 1 Clique (`--dart-define-from-file`)
Para não precisar informar `Client ID` e `Client Secret` na tela do app, crie um arquivo `gdrive_config.json` na raiz do projeto (ignorado pelo `.gitignore`):

```json
{
  "GDRIVE_CLIENT_ID": "seu-id.apps.googleusercontent.com",
  "GDRIVE_CLIENT_SECRET": "GOCSPX-sua-chave"
}
```

E passe `--dart-define-from-file=gdrive_config.json` ao comando de build (`windows` ou `linux`).
