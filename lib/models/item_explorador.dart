/// Origem de um item listado no explorador do HUB App.
enum OrigemItem { local, googleDrive }

const String _prefixoDrive = 'gdrive://';
const String _prefixoPastaDrive = 'gdrive://folder/';
const String _prefixoArquivoDrive = 'gdrive://file/';
const String _prefixoSync = 'sync://';

/// Retorna `true` se a chave/caminho pertence ao Google Drive.
bool eChaveDrive(String chave) => chave.startsWith(_prefixoDrive);

/// Retorna `true` se a chave representa uma pasta do Google Drive.
bool ePastaDrive(String chave) => chave.startsWith(_prefixoPastaDrive);

/// Retorna `true` se a chave representa um arquivo do Google Drive.
bool eArquivoDrive(String chave) => chave.startsWith(_prefixoArquivoDrive);

/// Retorna `true` se a chave é uma chave canônica de sincronização (`sync://<driveFolderId>/<relativo>`).
bool eChaveSync(String chave) => chave.startsWith(_prefixoSync);

/// Retorna `true` se a chave usa esquema virtual (`gdrive://` ou `sync://`) e não deve passar por `package:path`.
bool eChaveVirtual(String chave) => eChaveDrive(chave) || eChaveSync(chave);

/// Cria chave estável para uma pasta do Google Drive (`gdrive://folder/<id>`).
String criarChavePastaDrive(String folderId) => '$_prefixoPastaDrive${folderId.trim()}';

/// Cria chave estável para um arquivo do Google Drive (`gdrive://file/<id>`).
String criarChaveArquivoDrive(String fileId) => '$_prefixoArquivoDrive${fileId.trim()}';

/// Cria chave canônica de sincronização entre pasta local (Windows) e pasta do Google Drive (Ubuntu):
/// `sync://<driveFolderId>/<caminhoRelativoComBarras>`.
/// Normaliza espaços nas pontas dos segmentos e bloqueia traversal (`..`).
String criarChaveSyncRelativa(String driveFolderIdOuChave, String caminhoRelativo) {
  final idBruto = eChaveDrive(driveFolderIdOuChave)
      ? (extrairIdDrive(driveFolderIdOuChave) ?? '')
      : driveFolderIdOuChave.trim();
  if (idBruto.isEmpty) {
    throw ArgumentError('ID de pasta do Google Drive inválido para chave sync.');
  }
  final relLimpo = caminhoRelativo
      .replaceAll('\\', '/')
      .split('/')
      .map((seg) => seg.trim())
      .where((seg) => seg.isNotEmpty && seg != '.' && seg != '..')
      .join('/');
  return '$_prefixoSync$idBruto/$relLimpo';
}

/// Extrai o nome do arquivo (último segmento) de uma chave `sync://<id>/<relativo>`.
String? nomeDaChaveSync(String chaveSync) {
  if (!eChaveSync(chaveSync)) return null;
  final partes = chaveSync.substring(_prefixoSync.length).split('/');
  if (partes.length < 2) return null;
  final ultimo = partes.last.trim();
  return ultimo.isEmpty ? null : ultimo;
}

/// Extrai o ID bruto do Google Drive a partir de `gdrive://folder/<id>` ou `gdrive://file/<id>`.
/// Retorna `null` para caminhos locais ou chaves inválidas.
String? extrairIdDrive(String chave) {
  if (chave.startsWith(_prefixoPastaDrive)) {
    final id = chave.substring(_prefixoPastaDrive.length).trim();
    return id.isEmpty ? null : id;
  }
  if (chave.startsWith(_prefixoArquivoDrive)) {
    final id = chave.substring(_prefixoArquivoDrive.length).trim();
    return id.isEmpty ? null : id;
  }
  return null;
}

/// Modelo unificado para arquivos e pastas, seja do computador local ou do Google Drive.
class ItemExplorador {
  final String chave;
  final String nome;
  final bool isPasta;
  final DateTime dataModificacao;
  final OrigemItem origem;

  /// Chave canônica opcional para sincronização (`sync://<driveFolderId>/<relativo>`).
  /// Quando presente, progresso e anotações são compartilhados entre Windows local e Ubuntu Drive.
  final String? chaveSync;

  const ItemExplorador({
    required this.chave,
    required this.nome,
    required this.isPasta,
    required this.dataModificacao,
    required this.origem,
    this.chaveSync,
  });

  bool get eDoDrive => origem == OrigemItem.googleDrive;

  /// Chave usada para ler/gravar progresso e anotações (usa `chaveSync` quando o curso está vinculado).
  String get chaveProgresso => chaveSync ?? chave;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ItemExplorador &&
          other.chave == chave &&
          other.nome == nome &&
          other.isPasta == isPasta &&
          other.origem == origem &&
          other.chaveSync == chaveSync;

  @override
  int get hashCode => Object.hash(chave, nome, isPasta, origem, chaveSync);
}
