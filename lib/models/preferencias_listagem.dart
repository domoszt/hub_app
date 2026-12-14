enum CriterioOrdenacao { nome, data }

enum FiltroTipo { todos, videos, textos }

enum FiltroStatus { todos, naoAssistidas, emAndamento, concluidas }

/// Nó da trilha de navegação exibida na seção EXPLORADOR da sidebar.
class NoArvore {
  final String nome;
  final String caminho;
  final int nivel;

  const NoArvore({
    required this.nome,
    required this.caminho,
    required this.nivel,
  });
}
