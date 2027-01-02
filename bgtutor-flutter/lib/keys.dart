import 'dart:io';
import 'dart:ui' show ViewFocusEvent, ViewFocusState;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The keyboard handler and help list share these bindings. Commands are
/// scoped to the top route so a dialog cannot trigger the lesson behind it.
enum Cmd {
  help('?', 'General', 'Keyboard help and fuzzy search'),
  back('h q Esc', 'General', 'Back or close dialog'),
  exit('q', 'Connect', 'Quit BG Tutor'),
  vault('f', 'Connect', 'Connect with foostore or saved Android keys'),
  remember('r', 'Connect', 'Remember credentials on Android'),
  token('i', 'Connect', 'Edit f3s bearer token'),
  api('a', 'Connect', 'Edit OpenAI API key'),
  connect('Enter l', 'Connect', 'Browse lessons with entered keys'),
  next('j Down', 'Library, exams and voices', 'Select next entry'),
  previous('k Up', 'Library, exams and voices', 'Select previous entry'),
  first('gg Home', 'Library, exams and voices', 'First entry'),
  last('G End', 'Library, exams and voices', 'Last entry'),
  open('l Enter', 'Library and exams', 'Open selected entry'),
  filter('/', 'Library', 'Search lessons'),
  reset('x', 'Library', 'Clear search'),
  resume('r', 'Library', 'Start or resume featured lesson'),
  words('w', 'Library', 'Vocabulary and words'),
  mistakes('m', 'Library', 'Review mistakes'),
  exams('e', 'Library', 'Choose an exam'),
  interview('i', 'Library', 'Practise interview'),
  study('t', 'Library and lesson', 'Study time and last checkpoint'),
  permissions('p', 'Library', 'Manage automatic MCP approvals'),
  always('a', 'Confirmation', 'Always approve this MCP action'),
  revoke('x', 'Permissions', 'Revoke all automatic approvals'),
  everyday('c', 'Library', 'Open Everyday Bulgarian'),
  podcasts('o', 'Library', 'Browse podcast episodes'),
  justTalk('f', 'Everyday', 'Just talk about any topic'),
  surprise('s', 'Everyday', 'Surprise me with a scenario'),
  weak('w', 'Everyday', 'Practise weak points'),
  level('d', 'Everyday', 'Cycle difficulty from Auto through A1–C2'),
  style('m', 'Everyday', 'Cycle conversation style'),
  correction('a', 'Everyday', 'Cycle correction style'),
  walking('b', 'Everyday', 'Toggle walking mode setup'),
  history('i', 'Everyday', 'Conversation stats and feedback'),
  review('z', 'Conversation', 'Finish and ask for feedback'),
  refresh('u', 'Everyday', 'Refresh scenarios and progress'),
  usage('u', 'Library and lesson', 'Monthly API usage and budget'),
  voices('v', 'General', 'Change voice or model'),
  bg('b', 'Voices', 'Play Bulgarian phrase'),
  en('e', 'Voices', 'Play English phrase'),
  chat('c', 'Voices', 'Try a live sample chat'),
  switchModel('m', 'Voices', 'Toggle Realtime model'),
  checkModels('a', 'Voices', 'Check available API models'),
  choose('Enter l', 'Voices', 'Use selected voice and model'),
  stopSample('Space s', 'Voices', 'Stop sample playback'),
  insert('i', 'Lesson', 'Type a reply, Enter to send'),
  send('Enter', 'Lesson', 'Send typed reply'),
  mic('m', 'Lesson', 'Interrupt and record, or send recording'),
  hold('Space', 'Lesson', 'Hold to talk, release to send'),
  cancel('x', 'Lesson', 'Discard manual recording'),
  hands('f', 'Lesson', 'Start or stop hands-free conversation'),
  language('b', 'Lesson', 'Switch BG / EN recognition'),
  replay('r', 'Lesson', 'Replay last answer'),
  stop('s', 'Lesson', 'Stop audio'),
  skip('Space', 'Hands-free', 'Interrupt playback'),
  overlap('t', 'Hands-free setup', 'Toggle voice interruptions'),
  down('j Down', 'Lesson and help', 'Scroll down'),
  up('k Up', 'Lesson and help', 'Scroll up'),
  top('gg Home', 'Lesson and help', 'Scroll to top'),
  bottom('G End', 'Lesson and help', 'Scroll to bottom'),
  allow('y', 'Confirmation', 'Allow once or start listening'),
  decline('n', 'Confirmation', 'Skip or cancel'),
  amount('i', 'API usage', 'Edit monthly budget'),
  day('d', 'API usage', 'Edit reset day'),
  billing('o', 'API usage', 'Open OpenAI billing'),
  save('s', 'API usage', 'Save budget settings'),
  find('/', 'Help', 'Fuzzy search shortcuts and descriptions'),
  clear('Esc', 'Help', 'Clear search, then close'),
  normal('Esc', 'Text fields', 'Leave insert mode');

  const Cmd(this.keys, this.group, this.description);
  final String keys, group, description;
}

typedef Bindings = Map<Cmd, VoidCallback>;

Bindings scrollKeys(ScrollController controller) {
  void move(double? delta) {
    if (!controller.hasClients) return;
    final max = controller.position.maxScrollExtent;
    controller.jumpTo(
      delta == null ? max : (controller.offset + delta).clamp(0, max),
    );
  }

  return {
    Cmd.down: () => move(80),
    Cmd.up: () => move(-80),
    Cmd.top: () => move(-double.infinity),
    Cmd.bottom: () => move(null),
  };
}

class ViKeys extends StatefulWidget {
  const ViKeys(
    this.bindings, {
    required this.child,
    this.releaseSpace,
    super.key,
  });
  final void Function(bool cancel)? releaseSpace;
  final Bindings bindings;
  final Widget child;
  @override
  State<ViKeys> createState() => _ViKeysState();
}

class _ViKeysState extends State<ViKeys> with WidgetsBindingObserver {
  Duration? prefix;
  void Function(bool)? _held;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addEarlyKeyEventHandler(handle);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FocusManager.instance.removeEarlyKeyEventHandler(handle);
    super.dispose();
  }

  // A window switch may deliver the key up to a different application.
  // Discard now so the 45 second limit cannot submit an abandoned turn.
  void _cancelHold() {
    final release = _held;
    _held = null;
    release?.call(true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cancelHold();
  }

  @override
  void didChangeViewFocus(ViewFocusEvent event) {
    if (event.state == ViewFocusState.unfocused &&
        event.viewId == View.of(context).viewId) {
      _cancelHold();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false && _held != null) {
      // Changing the recording state rebuilds the parent conversation.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _cancelHold();
      });
    }
  }

  KeyEventResult handle(KeyEvent e) {
    const skip = KeyEventResult.ignored;
    const done = KeyEventResult.handled;
    // Pair release with the original key down even after the controls
    // rebuild for the listening phase. Never treat auto-repeat as a send.
    if (e.logicalKey == LogicalKeyboardKey.space && _held != null) {
      if (e is KeyUpEvent) {
        final release = _held!;
        _held = null;
        release(e.synthesized || ModalRoute.of(context)?.isCurrent != true);
      }
      return done;
    }
    if (e.synthesized ||
        e is KeyUpEvent ||
        ModalRoute.of(context)?.isCurrent != true) {
      return skip;
    }
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed) return skip;
    final key = keyName(e);
    final node = FocusManager.instance.primaryFocus;
    final field = node?.context?.findAncestorWidgetOfExactType<EditableText>();
    if (field != null && !field.readOnly) {
      if (key != 'Esc') return skip;
      if (widget.bindings.containsKey(Cmd.clear)) {
        widget.bindings[Cmd.clear]!();
      } else {
        node?.unfocus();
      }
      return done;
    }
    if (key == '?' && e is KeyDownEvent) {
      if (!widget.bindings.containsKey(Cmd.find)) showKeys(context);
      return done;
    }
    if (key == 'Space' &&
        e is KeyDownEvent &&
        widget.bindings.containsKey(Cmd.hold)) {
      _held = widget.releaseSpace;
    }
    return dispatch(key, e);
  }

  KeyEventResult dispatch(String key, KeyEvent event) {
    if (key == 'g') {
      final last = prefix;
      if (last == null || event.timeStamp - last > const Duration(seconds: 1)) {
        prefix = event.timeStamp;
        return KeyEventResult.handled;
      }
      key = 'gg';
    }
    prefix = null;
    for (final entry in widget.bindings.entries) {
      if (!entry.key.keys.split(' ').contains(key)) continue;
      if (event is KeyDownEvent ||
          const ['j', 'k', 'Up', 'Down'].contains(key)) {
        entry.value();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  String keyName(KeyEvent e) {
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.escape) return 'Esc';
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      return 'Enter';
    }
    if (key == LogicalKeyboardKey.arrowDown) return 'Down';
    if (key == LogicalKeyboardKey.arrowUp) return 'Up';
    if (key == LogicalKeyboardKey.space) return 'Space';
    if (key == LogicalKeyboardKey.slash &&
        HardwareKeyboard.instance.isShiftPressed) {
      return '?';
    }
    if (key == LogicalKeyboardKey.keyG &&
        HardwareKeyboard.instance.isShiftPressed) {
      return 'G';
    }
    return e.character ??
        (key.keyLabel.length == 1 ? key.keyLabel.toLowerCase() : key.keyLabel);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class HelpButton extends StatelessWidget {
  const HelpButton({super.key});
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Keyboard help (?)',
    icon: const Icon(Icons.keyboard_outlined),
    onPressed: () => showKeys(context),
  );
}

void showKeys(BuildContext context) {
  showDialog<void>(context: context, builder: (_) => const _Help());
}

bool matches(Cmd command, String query) {
  final text = '${command.group} ${command.keys} ${command.description}'
      .toLowerCase();
  return query.toLowerCase().trim().split(RegExp(r'\s+')).every((word) {
    var position = -1;
    for (final letter in word.split('')) {
      position = text.indexOf(letter, position + 1);
      if (position == -1) return false;
    }
    return true;
  });
}

class _Help extends StatefulWidget {
  const _Help();
  @override
  State<_Help> createState() => _HelpState();
}

class _HelpState extends State<_Help> {
  final query = TextEditingController();
  final field = FocusNode();
  final scroll = ScrollController();

  @override
  void dispose() {
    query.dispose();
    field.dispose();
    scroll.dispose();
    super.dispose();
  }

  void clear() {
    field.unfocus();
    if (query.text.isEmpty) {
      Navigator.pop(context);
    } else {
      setState(query.clear);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = Cmd.values
        .where(
          (c) =>
              (c != Cmd.remember || Platform.isAndroid) &&
              matches(c, query.text),
        )
        .toList();
    return ViKeys(
      {
        Cmd.clear: clear,
        Cmd.back: () => Navigator.pop(context),
        Cmd.find: field.requestFocus,
        ...scrollKeys(scroll),
      },
      child: AlertDialog(
        title: Row(
          children: [
            const Expanded(child: Text('Keyboard shortcuts')),
            CloseButton(onPressed: () => Navigator.pop(context)),
          ],
        ),
        content: SizedBox(
          width: 640,
          height: 560,
          child: Column(
            children: [
              TextField(
                controller: query,
                focusNode: field,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: '/  Search shortcuts, e.g. hndfr',
                ),
                onChanged: (_) {
                  if (scroll.hasClients) scroll.jumpTo(0);
                  setState(() {});
                },
                onSubmitted: (_) => field.unfocus(),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: entries.isEmpty
                    ? const Center(child: Text('No matching shortcuts'))
                    : ListView(
                        controller: scroll,
                        children: [
                          for (var i = 0; i < entries.length; i++) ...[
                            if (i == 0 ||
                                entries[i - 1].group != entries[i].group)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                child: Text(
                                  entries[i].group,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 105,
                                    child: Text(
                                      entries[i].keys,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontWeight: FontWeight.bold,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                      ),
                                    ),
                                  ),
                                  Expanded(child: Text(entries[i].description)),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
              ),
              const Text('Enter keeps the filter  ·  Esc clears or closes'),
            ],
          ),
        ),
      ),
    );
  }
}

/// Direct navigation to variable-height rows. The desktop library keeps
/// its short study list mounted so even a jump to the last row is exact.
class Selection {
  final keys = <int, GlobalKey>{};
  int index = -1;
  GlobalKey key(int i) => keys.putIfAbsent(i, () => GlobalKey());

  Bindings bind(int count, VoidCallback refresh, ValueChanged<int> open) {
    void go(int target) {
      if (count == 0) return;
      index = target.clamp(0, count - 1);
      refresh();
      final ctx = key(index).currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, alignment: .5);
    }

    return {
      Cmd.next: () => go(index + 1),
      Cmd.previous: () => go(index - 1),
      Cmd.first: () => go(0),
      Cmd.last: () => go(count - 1),
      if (count > 0) Cmd.open: () => open(index.clamp(0, count - 1)),
    };
  }
}
