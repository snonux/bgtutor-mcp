import 'dart:io';

import 'package:flutter/material.dart';

import 'main.dart' show pine, ink, eyebrow;
import 'session.dart';
import 'speech.dart';
import 'usage_view.dart';
import 'study.dart';
import 'study_view.dart';
import 'permissions.dart';
import 'voices_view.dart';
import 'keys.dart';
import 'tutor.dart';

class Conversation extends StatefulWidget {
  const Conversation(
    this.tutor,
    this.chapter, {
    required this.speech,
    this.practice = false,
    this.walking = false,
    super.key,
  });
  final Speech speech;
  final bool practice, walking;
  final Tutor tutor;
  final Chapter chapter;
  @override
  State<Conversation> createState() => _ConversationState();
}

class _ConversationState extends State<Conversation>
    with WidgetsBindingObserver {
  final session = Session();
  late bool walking = widget.walking;
  Everyday? get talk => widget.chapter.everyday;
  Iterable<StudyLog> get timers =>
      widget.practice ? const [] : [study, if (talk != null) talkStudy];
  bool get canFinish =>
      talk != null &&
      !talk!.finished &&
      session.phase == Phase.ready &&
      (talk!.turns > 0 ||
          session.transcript.lines
              .skip(talk!.startLine)
              .any((line) => !line.tutor && !line.tool));
  void typing(String _) {
    for (final timer in timers) {
      timer.typing();
    }
  }

  final scroll = ScrollController();
  final input = TextEditingController();
  final editor = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    for (final timer in timers) {
      timer.begin(widget.chapter, session.transcript);
    }
    session.addListener(_changed);
    session.start(
      widget.tutor,
      widget.chapter,
      _approve,
      speech: widget.speech,
      practice: widget.practice,
      beforeFinish: talk == null ? null : talkStudy.sync,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      for (final timer in timers) {
        timer.background(true);
      }
      session.background(true);
    } else if (state == AppLifecycleState.resumed) {
      for (final timer in timers) {
        timer.background(false);
      }
      session.background(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final timer in timers) {
      timer.finish();
    }
    session.dispose();
    scroll.dispose();
    input.dispose();
    editor.dispose();
    super.dispose();
  }

  void _changed() {
    if (walking && session.phase == Phase.ready && session.error == null) {
      walking = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            session.phase == Phase.ready &&
            ModalRoute.isCurrentOf(context) == true) {
          _handsFree();
        }
      });
    }
    for (final timer in timers) {
      timer.observe(
        session.phase,
        handsFree: session.handsFree,
        detected: session.speechDetected,
      );
    }
    final follow = !scroll.hasClients || scroll.position.extentAfter < 90;
    setState(() {});
    if (follow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
      });
    }
  }

  Future<bool> _approve(String name, Json args) async =>
      mounted &&
      !widget.practice &&
      await approveChange(context, widget.tutor, name, args);

  bool get canChange =>
      session.phase == Phase.ready ||
      session.phase == Phase.speaking ||
      (session.phase == Phase.listening && session.handsFree);

  Future<void> chooseVoice() async {
    if (session.handsFree) await session.stopHandsFree();
    if (session.phase == Phase.speaking) await session.silence();
    if (!mounted || session.phase != Phase.ready) return;
    final selected = await showVoices(
      context,
      widget.tutor.access.key,
      current: session.speech,
    );
    if (mounted && selected != null) await session.changeVoice(selected);
  }

  Widget voiceButton() =>
      VoiceButton(canChange ? chooseVoice : null, current: session.speech);

  void _send() {
    if (session.phase != Phase.ready) return;
    editor.unfocus();
    session.send(input.text);
    input.clear();
  }

  @override
  Widget build(BuildContext context) => ViKeys(
    {
      ...scrollKeys(scroll),
      Cmd.back: () => Navigator.pop(context),
      if (!widget.practice) Cmd.study: () => showStudy(context),
      Cmd.usage: () => showUsage(context),
      if (canFinish) Cmd.review: session.requestFeedback,
      if (canChange) Cmd.voices: chooseVoice,
      if (session.phase == Phase.ready) ...{
        Cmd.insert: editor.requestFocus,
        Cmd.send: _send,
        Cmd.language: session.toggleLanguage,
        Cmd.mic: session.listen,
        Cmd.hold: () => session.listen(held: true),
        Cmd.hands: _handsFree,
      },
      if (session.canReplay) Cmd.replay: session.play,
      if (session.handsFree) Cmd.hands: session.stopHandsFree,
      if (session.phase == Phase.listening && !session.handsFree) ...{
        Cmd.mic: session.finish,
        Cmd.cancel: () => session.finish(cancel: true),
      },
      if (session.phase == Phase.speaking) ...{
        Cmd.stop: session.silence,
        if (session.handsFree)
          Cmd.skip: session.silence
        else ...{
          Cmd.mic: session.listen,
          Cmd.hold: () => session.listen(held: true),
        },
      },
    },
    releaseSpace: session.releaseSpace,
    child: Scaffold(appBar: header(), body: conversation()),
  );

  PreferredSizeWidget header() => AppBar(
    title: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.practice
              ? 'SAMPLE  /  ${session.speech.model.label}'
              : 'F3S   /   ${widget.chapter.label.toUpperCase()}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: eyebrow.copyWith(color: pine),
        ),
        Text(
          widget.practice
              ? session.speech.speaker.label
              : talk?.title ?? widget.chapter.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
      ],
    ),
    actions: [
      if (Platform.isLinux && MediaQuery.sizeOf(context).width >= 630)
        voiceButton(),
      Tooltip(
        message: 'Speech recognition language',
        child: TextButton.icon(
          onPressed: session.phase == Phase.ready
              ? session.toggleLanguage
              : null,
          icon: const Icon(Icons.translate, size: 18),
          label: Text(session.language.toUpperCase()),
        ),
      ),
      IconButton(
        tooltip: 'Replay last reply',
        onPressed: session.canReplay ? session.play : null,
        icon: const Icon(Icons.replay),
      ),
      if (Platform.isLinux) const HelpButton(),
      const SizedBox(width: 8),
    ],
  );

  Widget conversation() => SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 740),
        child: Column(
          children: [
            if (MediaQuery.viewInsetsOf(context).bottom == 0)
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  if (!Platform.isLinux ||
                      MediaQuery.sizeOf(context).width < 630)
                    voiceButton(),
                  const UsageButton(),
                  if (!widget.practice) const StudyButton(),
                  if (talk != null)
                    IconButton(
                      tooltip: talk!.finished
                          ? 'Feedback saved'
                          : 'Finish & review',
                      onPressed: canFinish ? session.requestFeedback : null,
                      icon: Icon(
                        talk!.finished ? Icons.task_alt : Icons.flag_outlined,
                      ),
                    ),
                ],
              ),
            Expanded(
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
                children: [
                  for (final line in session.transcript.lines) Bubble(line),
                ],
              ),
            ),
            if (session.error != null)
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  session.error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (session.phase == Phase.ended)
              Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    widget.practice ? 'Back to voices' : 'Back to lessons',
                  ),
                ),
              )
            else
              _controls(),
          ],
        ),
      ),
    ),
  );
  Widget _controls() {
    final phase = session.phase;
    final ready = phase == Phase.ready, recording = phase == Phase.listening;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      child: Column(
        children: [
          if (recording)
            LinearProgressIndicator(
              value: session.level,
              minHeight: 6,
              borderRadius: BorderRadius.circular(4),
            )
          else if (phase == Phase.thinking || phase == Phase.connecting)
            const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Text(
            switch (phase) {
              Phase.connecting =>
                widget.practice
                    ? 'Opening sample chat…'
                    : 'Opening the f3s lesson…',
              Phase.thinking => session.activeTool ?? 'Preparing a reply…',
              Phase.listening when session.handsFree =>
                session.speechDetected
                    ? 'Hearing you • pause to send'
                    : 'Listening • speak when ready',
              Phase.listening when session.holdingSpace =>
                'Recording • release Space to send',
              Phase.listening =>
                'Listening in ${session.language == 'bg' ? 'Bulgarian' : 'English'} • 45s limit',
              Phase.speaking
                  when session.handsFree && session.allowInterruptions =>
                'Speaking • talk to interrupt',
              Phase.speaking => 'AI tutor speaking',
              Phase.ready when Platform.isLinux =>
                'Your turn • hold Space to talk or type',
              Phase.ready => 'Your turn • tap to speak or type',
              _ => 'One moment…',
            },
            style: const TextStyle(
              fontSize: 14,
              color: pine,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          if (session.handsFree)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (phase == Phase.speaking)
                  IconButton(
                    onPressed: session.silence,
                    tooltip: 'Stop audio',
                    icon: const Icon(Icons.skip_next),
                  ),
                FilledButton.icon(
                  onPressed: session.stopHandsFree,
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: const Text('Stop hands-free'),
                ),
              ],
            )
          else if (recording)
            recordButtons()
          else if (phase == Phase.speaking)
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                IconButton.outlined(
                  onPressed: session.silence,
                  tooltip: 'Stop audio',
                  icon: const Icon(Icons.stop),
                ),
                FilledButton.icon(
                  onPressed: session.listen,
                  icon: const Icon(Icons.mic),
                  label: const Text('Interrupt & talk'),
                ),
              ],
            )
          else
            compose(ready),
          if (ready)
            TextButton.icon(
              onPressed: _handsFree,
              icon: const Icon(Icons.headphones),
              label: const Text('Hands-free conversation'),
            ),
        ],
      ),
    );
  }

  Future<void> _handsFree() async {
    var overlap = session.allowInterruptions;
    final agreed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          void toggle() => update(() => overlap = !overlap);
          return ViKeys(
            {
              Cmd.allow: () => Navigator.pop(ctx, true),
              Cmd.decline: () => Navigator.pop(ctx, false),
              Cmd.back: () => Navigator.pop(ctx, false),
              Cmd.overlap: toggle,
            },
            child: AlertDialog(
              scrollable: true,
              title: const Text('Hands-free conversation'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Your microphone streams to OpenAI, even with the screen locked on Android. Pause to send. API charges apply. Listening stops after five quiet minutes or when you leave.',
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Speak to interrupt'),
                    subtitle: const Text(
                      'Turn off to mute the mic during playback on speakers.',
                    ),
                    value: overlap,
                    onChanged: (_) => toggle(),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Start listening'),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (agreed == true) session.allowInterruptions = overlap;
    if (agreed == true && mounted) await session.startHandsFree();
  }

  Widget recordButtons() => Row(
    children: [
      IconButton(
        tooltip: 'Discard turn',
        onPressed: () => session.finish(cancel: true),
        icon: const Icon(Icons.close),
      ),
      Expanded(
        child: FilledButton.icon(
          onPressed: session.finish,
          icon: const Icon(Icons.send),
          label: const Text('Send recording'),
        ),
      ),
    ],
  );
  Widget compose(bool ready) => Row(
    children: [
      Expanded(
        child: TextField(
          controller: input,
          onChanged: typing,
          focusNode: editor,
          onSubmitted: (_) => _send(),
          enabled: ready,
          decoration: InputDecoration(
            hintText: 'Type a reply',
            suffixIcon: IconButton(
              tooltip: 'Send',
              onPressed: ready ? _send : null,
              icon: const Icon(Icons.arrow_upward),
            ),
          ),
        ),
      ),
      const SizedBox(width: 10),
      IconButton.filled(
        onPressed: ready ? session.listen : null,
        tooltip: 'Speak',
        iconSize: 28,
        padding: const EdgeInsets.all(15),
        icon: const Icon(Icons.mic_none),
      ),
    ],
  );
}

class Bubble extends StatelessWidget {
  const Bubble(this.line, {super.key});
  final Line line;
  @override
  Widget build(BuildContext context) {
    if (line.tool) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(
          line.text,
          style: const TextStyle(color: pine, fontSize: 13),
        ),
      );
    }
    final tutor = line.tutor;
    final visible = line.visible;
    if (tutor && visible.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: tutor ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        margin: EdgeInsets.only(
          bottom: 16,
          left: tutor ? 0 : 32,
          right: tutor ? 32 : 0,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          color: tutor ? Colors.white : pine,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tutor ? 'AI TUTOR' : 'YOU',
              style: eyebrow.copyWith(
                color: tutor ? pine : const Color(0xffbeebd5),
              ),
            ),
            const SizedBox(height: 5),
            SelectableText(
              visible.isEmpty ? 'Transcribing…' : visible,
              style: TextStyle(
                fontSize: 19,
                height: 1.45,
                color: tutor ? ink : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
