enum SpeechModel {
  mini('gpt-realtime-2.1-mini', '2.1 mini'),
  full('gpt-realtime-2.1', '2.1');

  const SpeechModel(this.id, this.label);
  final String id, label;
}

enum Speaker {
  marin,
  cedar,
  alloy,
  ash,
  ballad,
  coral,
  echo,
  sage,
  shimmer,
  verse;

  String get label => name[0].toUpperCase() + name.substring(1);
}

class Speech {
  static const defaultModel = SpeechModel.full;
  const Speech({this.speaker = Speaker.marin, this.model = defaultModel});
  final Speaker speaker;
  final SpeechModel model;
}
