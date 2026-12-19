import 'dart:io';

import 'package:path/path.dart' as p;

/// Utilitário multiplataforma (Windows e Linux/Ubuntu) para abrir URLs no navegador
/// padrão e arquivos de estudo no aplicativo nativo, com validações de segurança.
class PlataformaService {
  static const Set<String> _extensoesBloqueadas = {
    '.exe', '.bat', '.cmd', '.com', '.msi', '.msp', '.pif', '.scr',
    '.vbs', '.vbe', '.js', '.jse', '.wsf', '.wsh', '.ps1', '.psm1',
    '.hta', '.lnk', '.reg', '.inf', '.cpl', '.dll', '.sys', '.sh',
    '.bash', '.zsh', '.run', '.appimage', '.desktop',
  };

  /// Retorna `true` se a extensão do arquivo for considerada executável/perigosa.
  static bool eExtensaoPerigosa(String caminhoOuNome) {
    final ext = p.extension(caminhoOuNome.trim()).toLowerCase();
    return _extensoesBloqueadas.contains(ext);
  }

  /// Valida se [url] é uma URI HTTP/HTTPS legítima (bloqueando `file://`, `ms-msdt:`, UNC, etc.).
  static bool eUrlHttpSegura(String url) {
    final limpa = url.trim();
    if (limpa.isEmpty ||
        limpa.contains('\r') ||
        limpa.contains('\n') ||
        limpa.contains('\x00')) {
      return false;
    }
    final uri = Uri.tryParse(limpa);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  /// Abre uma URL HTTP/HTTPS no navegador padrão sem passar por interpretador de shell.
  /// No Linux, usa `ProcessStartMode.detached` para não bloquear a Future esperando o navegador fechar.
  static Future<bool> abrirUrl(String url) async {
    final limpa = url.trim();
    if (!eUrlHttpSegura(limpa)) {
      throw ArgumentError('URL inválida ou esquema não permitido: $limpa');
    }

    if (Platform.isWindows) {
      await Process.start(
        'rundll32',
        ['url.dll,FileProtocolHandler', limpa],
        mode: ProcessStartMode.detached,
      );
      return true;
    }
    if (Platform.isLinux) {
      try {
        await Process.start(
          'xdg-open',
          [limpa],
          mode: ProcessStartMode.detached,
        );
        return true;
      } on ProcessException {
        await Process.start(
          'gio',
          ['open', limpa],
          mode: ProcessStartMode.detached,
        );
        return true;
      }
    }
    if (Platform.isMacOS) {
      await Process.start('open', [limpa], mode: ProcessStartMode.detached);
      return true;
    }
    return false;
  }

  /// Abre um arquivo local de estudo no aplicativo padrão do SO.
  /// Bloqueia extensões executáveis/perigosas e verifica se o arquivo existe antes de abrir.
  static Future<bool> abrirArquivoLocal(String caminho) async {
    if (caminho.isEmpty ||
        caminho.contains('\r') ||
        caminho.contains('\n') ||
        caminho.contains('\x00')) {
      return false;
    }
    if (eExtensaoPerigosa(caminho)) {
      throw StateError(
        'Por segurança, o HUB App bloqueia a execução direta de arquivos do tipo "${p.extension(caminho)}".',
      );
    }

    final absoluto = p.absolute(caminho);
    if (!await File(absoluto).exists()) {
      throw PathNotFoundException(absoluto, const OSError('Arquivo não encontrado'));
    }

    if (Platform.isWindows) {
      // Usa FileProtocolHandler com URI file:// para evitar bugs de vírgula/flags do explorer.exe
      final uriFile = Uri.file(absoluto, windows: true).toString();
      await Process.start(
        'rundll32',
        ['url.dll,FileProtocolHandler', uriFile],
        mode: ProcessStartMode.detached,
      );
      return true;
    }
    if (Platform.isLinux) {
      final uriFile = Uri.file(absoluto).toString();
      try {
        await Process.start(
          'xdg-open',
          [uriFile],
          mode: ProcessStartMode.detached,
        );
        return true;
      } on ProcessException {
        await Process.start(
          'gio',
          ['open', uriFile],
          mode: ProcessStartMode.detached,
        );
        return true;
      }
    }
    if (Platform.isMacOS) {
      await Process.start('open', [absoluto], mode: ProcessStartMode.detached);
      return true;
    }
    return false;
  }
}
