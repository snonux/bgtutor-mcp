import 'dart:async';
import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'conversation.dart';
import 'keys.dart';
import 'speech.dart';
import 'tutor.dart';

final preferredSpeech = ValueNotifier(const Speech());
const _preference = 'bgTutor.speech';

Future<void> loadSpeech() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final names = prefs.getStringList(_preference);
    if (names != null) {
      preferredSpeech.value = Speech(
        speaker: Speaker.values.byName(names.first),
        model: SpeechModel.values.byName(names.last),
      );
    }
  } catch (_) {
    // Older preferences or an unavailable store should not block startup.
  }
}

Future<Speech?> showVoices(
  BuildContext context,
  String key, {
  Speech? current,
}) => Navigator.push<Speech>(
  context,
  MaterialPageRoute(builder: (_) => Voices(key, current: current)),
);

class VoiceButton extends StatelessWidget {
  const VoiceButton(this.open, {this.current, super.key});
  final VoidCallback? open;
  final Speech? current;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: preferredSpeech,
    builder: (_, selected, _) {
      final name = (current ?? selected).speaker.label;
      return Tooltip(
        message: 'Change voice and model (v)',
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 236),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 42),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              backgroundColor: const Color(0xff075b50),
              foregroundColor: Colors.white,
            ),
            onPressed: open,
            icon: const Icon(Icons.record_voice_over_outlined, size: 20),
            label: Text(
              'Change voice · $name',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
          ),
        ),
      );
    },
  );
}

class Voices extends StatefulWidget {
  const Voices(this.apiKey, {this.current, super.key});
  final Speech? current;
  final String apiKey;
  @override
  State<Voices> createState() => _VoicesState();
}

class _VoicesState extends State<Voices> {
  late final initial = widget.current ?? preferredSpeech.value;
  late final cursor = Selection()..index = initial.speaker.index;
  late SpeechModel model = initial.model;
  Speaker get speaker => Speaker.values[cursor.index];
  Speech get choice => Speech(speaker: speaker, model: model);
  AudioPlayer? player;
  String? playing, availability;
  bool checking = false;
  int revision = 0;
  Future<void> queue = Future.value();

  @override
  void dispose() {
    revision++;
    player?.dispose();
    super.dispose();
  }

  void select(int i) => setState(() => cursor.index = i);

  void stop() {
    revision++;
    setState(() => playing = null);
    queue = queue.then((_) => player?.stop());
  }

  void sample(Speaker who, String language) {
    final id = '${who.name}-$language';
    select(who.index);
    if (playing == id) return stop();
    final current = ++revision;
    setState(() => playing = id);
    queue = queue.then((_) async {
      if (!mounted || current != revision) return;
      try {
        final audio = player ??= AudioPlayer();
        await audio.stop();
        final bytes = await rootBundle.load(
          'packages/bg_tutor/assets/voices/$id.wav',
        );
        if (!mounted || current != revision) return;
        audio.onPlayerComplete.first.then((_) {
          if (mounted && revision == current) setState(() => playing = null);
        }, onError: (Object _) {});
        await audio.play(
          BytesSource(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
            mimeType: 'audio/wav',
          ),
        );
      } catch (_) {
        if (mounted && revision == current) {
          setState(() => playing = null);
          notice('Could not play this sample.');
        }
      }
    });
  }

  void notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> apply() async {
    final selected = choice;
    preferredSpeech.value = selected;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setStringList(_preference, [
        selected.speaker.name,
        selected.model.name,
      ])) {
        throw StateError('Storage unavailable');
      }
    } catch (_) {
      if (mounted) notice('Voice selected for this session only.');
    }
    if (mounted) Navigator.pop(context, selected);
  }

  Future<void> chat() async {
    if (widget.apiKey.isEmpty) {
      return notice('Enter an OpenAI API key or connect first.');
    }
    stop();
    // Trial chats have their own socket, no server token and no MCP tools.
    final tutor = Tutor(Access('', widget.apiKey), http.Client());
    try {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => Conversation(
            tutor,
            Chapter.activity(speaker.label, 'trial', ''),
            speech: choice,
            practice: true,
          ),
        ),
      );
    } finally {
      tutor.client.close();
    }
  }

  Future<void> checkModels() async {
    if (checking) return;
    if (widget.apiKey.isEmpty) {
      return notice('Enter an OpenAI API key or connect first.');
    }
    setState(() => checking = true);
    final client = http.Client();
    try {
      final req = http.Request('GET', Uri.https('api.openai.com', '/v1/models'))
        ..followRedirects = false
        ..headers['Authorization'] = 'Bearer ${widget.apiKey}';
      final response = await client
          .send(req)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) throw const FormatException();
      final data =
          jsonDecode(await response.stream.bytesToString())['data'] as List;
      final names =
          data
              .map((e) => e['id'] as String)
              .where(
                (id) =>
                    id.startsWith('gpt-realtime') &&
                    !RegExp(r'-\d{4}-').hasMatch(id),
              )
              .toList()
            ..sort();
      availability =
          'Listed for this key · ${names.isEmpty ? "none" : names.join(", ")}. Only the two tested conversation models are selectable.';
    } catch (_) {
      availability = 'Model list unavailable. Check your API key and network.';
    } finally {
      client.close();
      if (mounted) setState(() => checking = false);
    }
  }

  Bindings get shortcuts => {
    ...(cursor.bind(
      Speaker.values.length,
      () => setState(() {}),
      (_) => apply(),
    )..remove(Cmd.open)),
    Cmd.choose: apply,
    Cmd.back: () => Navigator.pop(context),
    Cmd.bg: () => sample(speaker, 'bg'),
    Cmd.en: () => sample(speaker, 'en'),
    if (widget.current == null) Cmd.chat: chat,
    Cmd.switchModel: () => setState(
      () => model = model == SpeechModel.mini
          ? SpeechModel.full
          : SpeechModel.mini,
    ),
    Cmd.checkModels: checkModels,
    Cmd.stopSample: stop,
  };

  @override
  Widget build(BuildContext context) => ViKeys(
    shortcuts,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Change voice'),
        actions: const [HelpButton()],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...settings(),
                        const Text(
                          'AI voice samples · offline',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const Text(
                          'Здравей! Как мина денят ти?\nHello! How was your day?',
                        ),
                        const SizedBox(height: 10),
                        for (final who in Speaker.values) row(who),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Column(
                    children: [
                      Text(
                        widget.current == null
                            ? 'Live chat uses API credits. No lesson data is shared.'
                            : 'The new voice will answer your next turn. Recent dialogue carries over.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          if (widget.current == null)
                            Expanded(
                              child: OutlinedButton(
                                onPressed: chat,
                                child: const Text('Test chat'),
                              ),
                            ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton(
                              onPressed: apply,
                              child: Text('Use ${speaker.label}'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> settings() => [
    SegmentedButton<SpeechModel>(
      segments: [
        for (final m in SpeechModel.values)
          ButtonSegment(value: m, label: Text(m.label)),
      ],
      selected: {model},
      onSelectionChanged: (v) => setState(() => model = v.single),
    ),
    const SizedBox(height: 8),
    Text(
      model == SpeechModel.mini
          ? 'Realtime 2.1 mini · Lower cost. Used for the offline clips.'
          : 'Realtime 2.1 · Higher cost. Audio costs 3.2× as much. Try it in a test chat.',
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: checking ? null : checkModels,
        icon: const Icon(Icons.sync, size: 18),
        label: Text(checking ? 'Checking…' : 'Check API models'),
      ),
    ),
    if (availability != null)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(availability!),
      ),
  ];

  Widget row(Speaker who) => Card(
    key: cursor.key(who.index),
    elevation: 0,
    color: who == speaker ? const Color(0xffbeebd5) : Colors.white,
    margin: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: () => select(who.index),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
              child: Text(
                who.label,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
        for (final lang in ['bg', 'en'])
          TextButton.icon(
            onPressed: () => sample(who, lang),
            icon: Icon(
              playing == '${who.name}-$lang'
                  ? Icons.stop_circle
                  : Icons.play_circle_outline,
              size: 19,
            ),
            label: Text(lang.toUpperCase()),
          ),
      ],
    ),
  );
}
