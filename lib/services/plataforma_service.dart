import 'dart:io';

/// Utilitário multiplataforma (Windows e Linux/Ubuntu) para abrir URLs no navegador
/// padrão e arquivos/pastas no aplicativo nativo do sistema operacional.
class PlataformaService {
  /// Abre uma URL HTTP/HTTPS no navegador padrão sem passar por interpretador de shell
  /// (evitando truncamento de `&` no `cmd.exe` do Windows).
  static Future<ProcessResult?> abrirUrl(String url) async {
    final limpa = url.trim();
    if (limpa.isEmpty) return null;

    if (Platform.isWindows) {
      return Process.run('rundll32', ['url.dll,FileProtocolHandler', limpa]);
    }
    if (Platform.isLinux) {
      return Process.run('xdg-open', [limpa]);
    }
    if (Platform.isMacOS) {
      return Process.run('open', [limpa]);
    }
    return null;
  }

  /// Abre um arquivo local (PDF, vídeo no player externo, etc.) no aplicativo padrão do SO.
  static Future<ProcessResult?> abrirArquivoLocal(String caminho) async {
    final limpo = caminho.trim();
    if (limpo.isEmpty) return null;

    if (Platform.isWindows) {
      return Process.run('explorer', [limpo]);
    }
    if (Platform.isLinux) {
      return Process.run('xdg-open', [limpo]);
    }
    if (Platform.isMacOS) {
      return Process.run('open', [limpo]);
    }
    return null;
  }
}
