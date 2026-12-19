/// Modelo imutável que representa o progresso de um único arquivo.
class ProgressoArquivo {
  final double progresso;
  final bool concluido;
  final int posicaoSegundos;
  final int duracaoSegundos;
  final int atualizadoEmMs;

  const ProgressoArquivo({
    required this.progresso,
    required this.concluido,
    this.posicaoSegundos = 0,
    this.duracaoSegundos = 0,
    this.atualizadoEmMs = 0,
  });

  static const ProgressoArquivo zerado = ProgressoArquivo(
    progresso: 0.0,
    concluido: false,
    posicaoSegundos: 0,
    duracaoSegundos: 0,
    atualizadoEmMs: 0,
  );

  ProgressoArquivo comTimestamp([int? ms]) => ProgressoArquivo(
        progresso: progresso,
        concluido: concluido,
        posicaoSegundos: posicaoSegundos,
        duracaoSegundos: duracaoSegundos,
        atualizadoEmMs: ms ?? DateTime.now().toUtc().millisecondsSinceEpoch,
      );

  /// Calcula o progresso a partir da posição e duração do player.
  /// Ao atingir `>= 90%` (`limiarConclusao`), marca automaticamente como concluído (`100%`).
  factory ProgressoArquivo.aPartirDaReproducao({
    required int posicaoSegundos,
    required int duracaoSegundos,
    double limiarConclusao = 0.90,
  }) {
    if (duracaoSegundos <= 0) return zerado;
    final posSegura = posicaoSegundos.clamp(0, duracaoSegundos);
    final ratio = (posSegura / duracaoSegundos).clamp(0.0, 1.0);
    final concluido = ratio >= limiarConclusao;
    return ProgressoArquivo(
      progresso: concluido ? 1.0 : ratio,
      concluido: concluido,
      posicaoSegundos: posSegura,
      duracaoSegundos: duracaoSegundos,
    );
  }

  /// Faz parse seguro garantindo `progresso` sempre entre `0.0` e `1.0`.
  factory ProgressoArquivo.fromDynamic(dynamic raw) {
    if (raw is! Map) return zerado;

    final valorBruto = raw['progresso'];
    double progresso = 0.0;
    if (valorBruto is num) {
      progresso = valorBruto.toDouble();
    } else if (valorBruto is String) {
      progresso = double.tryParse(valorBruto) ?? 0.0;
    }
    if (progresso.isNaN || progresso.isInfinite) {
      progresso = 0.0;
    }
    progresso = progresso.clamp(0.0, 1.0);
    final concluido = raw['concluido'] == true;

    int parseIntSeguro(dynamic v) {
      if (v is int) return v < 0 ? 0 : v;
      if (v is num) {
        if (!v.isFinite || v < 0) return 0;
        return v.round();
      }
      if (v is String) {
        final parsed = int.tryParse(v) ?? 0;
        return parsed < 0 ? 0 : parsed;
      }
      return 0;
    }

    final durSeg = parseIntSeguro(raw['duracaoSegundos']);
    var posSeg = parseIntSeguro(raw['posicaoSegundos']);
    if (durSeg > 0 && posSeg > durSeg) {
      posSeg = durSeg;
    }
    if (concluido && progresso < 1.0) {
      progresso = 1.0;
    }

    return ProgressoArquivo(
      progresso: progresso,
      concluido: concluido,
      posicaoSegundos: posSeg,
      duracaoSegundos: durSeg,
      atualizadoEmMs: parseIntSeguro(raw['atualizadoEmMs']),
    );
  }

  Map<String, dynamic> toJson() {
    final progSeguro = progresso.isFinite ? progresso.clamp(0.0, 1.0) : 0.0;
    return {
      'progresso': progSeguro,
      'concluido': concluido,
      if (posicaoSegundos > 0) 'posicaoSegundos': posicaoSegundos,
      if (duracaoSegundos > 0) 'duracaoSegundos': duracaoSegundos,
      if (atualizadoEmMs > 0) 'atualizadoEmMs': atualizadoEmMs,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProgressoArquivo &&
          other.progresso == progresso &&
          other.concluido == concluido &&
          other.posicaoSegundos == posicaoSegundos &&
          other.duracaoSegundos == duracaoSegundos;

  @override
  int get hashCode =>
      Object.hash(progresso, concluido, posicaoSegundos, duracaoSegundos);
}

/// Formata uma duração como `mm:ss` ou `hh:mm:ss`.
String formatarDuracao(Duration duracao) {
  final totalSegundos = duracao.inSeconds < 0 ? 0 : duracao.inSeconds;
  final horas = totalSegundos ~/ 3600;
  final minutos = (totalSegundos % 3600) ~/ 60;
  final segundos = totalSegundos % 60;
  final mm = minutos.toString().padLeft(2, '0');
  final ss = segundos.toString().padLeft(2, '0');
  if (horas > 0) {
    final hh = horas.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }
  return '$mm:$ss';
}

final RegExp _regexMinutagem = RegExp(r'\[(\d{1,2}):(\d{2})(?::(\d{2}))?\]');

/// Extrai minutagens válidas no formato `[mm:ss]` ou `[hh:mm:ss]` de um texto,
/// sem duplicatas e ordenadas cronologicamente.
List<({String rotulo, Duration tempo})> extrairMinutagens(String texto) {
  final encontrados = <int, ({String rotulo, Duration tempo})>{};

  for (final match in _regexMinutagem.allMatches(texto)) {
    final p1 = int.tryParse(match.group(1) ?? '');
    final p2 = int.tryParse(match.group(2) ?? '');
    final p3Str = match.group(3);
    if (p1 == null || p2 == null) continue;

    Duration? dur;
    if (p3Str != null) {
      final p3 = int.tryParse(p3Str);
      if (p3 == null || p2 >= 60 || p3 >= 60) continue;
      dur = Duration(hours: p1, minutes: p2, seconds: p3);
    } else {
      if (p2 >= 60) continue;
      dur = Duration(minutes: p1, seconds: p2);
    }

    encontrados.putIfAbsent(
      dur.inSeconds,
      () => (rotulo: formatarDuracao(dur!), tempo: dur),
    );
  }

  final lista = encontrados.values.toList()
    ..sort((a, b) => a.tempo.compareTo(b.tempo));
  return lista;
}

/// Estatísticas agregadas de progresso de uma pasta (somente arquivos de estudo).
class EstatisticasProgresso {
  final double somaProgresso;
  final int totalArquivos;
  final int arquivosConcluidos;

  const EstatisticasProgresso(
    this.somaProgresso,
    this.totalArquivos, [
    this.arquivosConcluidos = 0,
  ]);

  static const EstatisticasProgresso vazia = EstatisticasProgresso(0.0, 0, 0);

  double get progressoMedio =>
      totalArquivos > 0 ? (somaProgresso / totalArquivos).clamp(0.0, 1.0) : 0.0;

  int get porcentagem => (progressoMedio * 100).round();

  bool get temArquivos => totalArquivos > 0;

  bool get concluido => temArquivos && progressoMedio >= 1.0;

  String get textoContagem {
    final rotulo = totalArquivos == 1 ? 'aula' : 'aulas';
    return '$arquivosConcluidos de $totalArquivos $rotulo';
  }
}

/// Estado persistido de navegação e preferências do player.
class EstadoApp {
  final String? ultimaPastaAberta;
  final String? ultimoCursoRaiz;
  final String? ultimaAulaAberta;
  final double velocidadeReproducao;
  final int velocidadeAtualizadaEmMs;

  const EstadoApp({
    this.ultimaPastaAberta,
    this.ultimoCursoRaiz,
    this.ultimaAulaAberta,
    this.velocidadeReproducao = 1.0,
    this.velocidadeAtualizadaEmMs = 0,
  });

  static const EstadoApp vazio = EstadoApp();

  factory EstadoApp.fromDynamic(dynamic raw) {
    if (raw is! Map) return vazio;
    double vel = 1.0;
    final velRaw = raw['velocidadeReproducao'];
    if (velRaw is num && velRaw.isFinite) {
      vel = velRaw.toDouble().clamp(0.5, 2.0);
    }
    int velTs = 0;
    final velTsRaw = raw['velocidadeAtualizadaEmMs'];
    if (velTsRaw is num && velTsRaw.isFinite && velTsRaw >= 0) {
      velTs = velTsRaw.toInt();
    }
    return EstadoApp(
      ultimaPastaAberta: raw['ultimaPastaAberta'] is String ? raw['ultimaPastaAberta'] as String : null,
      ultimoCursoRaiz: raw['ultimoCursoRaiz'] is String ? raw['ultimoCursoRaiz'] as String : null,
      ultimaAulaAberta: raw['ultimaAulaAberta'] is String ? raw['ultimaAulaAberta'] as String : null,
      velocidadeReproducao: vel,
      velocidadeAtualizadaEmMs: velTs,
    );
  }

  Map<String, dynamic> toJson() => {
        if (ultimaPastaAberta != null) 'ultimaPastaAberta': ultimaPastaAberta,
        if (ultimoCursoRaiz != null) 'ultimoCursoRaiz': ultimoCursoRaiz,
        if (ultimaAulaAberta != null) 'ultimaAulaAberta': ultimaAulaAberta,
        'velocidadeReproducao': velocidadeReproducao.isFinite
            ? velocidadeReproducao.clamp(0.5, 2.0)
            : 1.0,
        if (velocidadeAtualizadaEmMs > 0)
          'velocidadeAtualizadaEmMs': velocidadeAtualizadaEmMs,
      };
}
