import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'tutor.dart';
import 'keys.dart';
import 'conversation.dart';
import 'everyday.dart';
import 'usage.dart';
import 'usage_view.dart';
import 'study.dart';
import 'study_view.dart';
import 'permissions.dart';
import 'voices_view.dart';

const pine = Color(0xff075b50),
    ink = Color(0xff132f30),
    paper = Color(0xfff7f6f0);
const accent = Color(0xfff8b25b);
const eyebrow = TextStyle(
  fontSize: 12,
  fontWeight: FontWeight.w700,
  letterSpacing: 1.6,
);
final tutorProvider = Provider<Tutor>(
  (ref) => throw StateError('Connect first'),
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.wait([usage.load(), loadSpeech()]);
  runApp(const ProviderScope(child: TutorApp()));
}

class TutorApp extends StatelessWidget {
  const TutorApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'BG Tutor',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: pine)
          .copyWith(primary: pine, surface: paper, onSurface: ink),
      scaffoldBackgroundColor: paper,
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
    ),
    home: const Connect(),
  );
}

class Connect extends StatefulWidget {
  const Connect({super.key});
  @override
  State<Connect> createState() => _ConnectState();
}

class _ConnectState extends State<Connect> {
  final token = TextEditingController(), key = TextEditingController();
  final tokenFocus = FocusNode(), apiFocus = FocusNode();
  static const storage = FlutterSecureStorage();
  static const entry = 'bg-tutor-access';
  bool busy = false, remember = false;
  String? error;

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) _restore();
  }

  Future<void> _restore() async {
    try {
      final data = await storage.read(key: entry);
      if (data != null && mounted && token.text.isEmpty && key.text.isEmpty) {
        final values = jsonDecode(data);
        token.text = values[0];
        key.text = values[1];
        setState(() => remember = true);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Saved credentials unavailable. Enter them again.',
        );
      }
    }
  }

  @override
  void dispose() {
    tokenFocus.dispose();
    apiFocus.dispose();
    token.dispose();
    key.dispose();
    super.dispose();
  }

  Future<void> connect({bool vault = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    final client = http.Client();
    try {
      final access = vault
          ? await Access.vault()
          : Access(token.text.trim(), key.text.trim());
      if (access.token.isEmpty || access.key.isEmpty) {
        throw const Problem('Enter both keys to begin.');
      }
      final tutor = Tutor(access, client);
      final items = await tutor.chapters();
      if (!mounted) return;
      if (Platform.isAndroid) {
        if (remember) {
          await storage.write(
            key: entry,
            value: jsonEncode([access.token, access.key]),
          );
        } else {
          await storage.delete(key: entry);
        }
      }
      if (!mounted) return;
      if (!remember) {
        token.clear();
        key.clear();
      }
      usage.connect(tutor);
      await study.connect(tutor, usage.installation);
      if (tutor.hasTalk) await talkStudy.connect(tutor, usage.installation);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ProviderScope(
            overrides: [tutorProvider.overrideWithValue(tutor)],
            child: tutor.hasLessons ? Library(items) : EverydayPage(tutor),
          ),
        ),
      );
    } on Problem catch (e) {
      error = e.message;
    } on ProcessException {
      error = 'Foostore unavailable. Enter the keys below.';
    } catch (_) {
      error = 'Could not connect. Check f3s availability and your connection.';
    } finally {
      talkStudy.disconnect();
      study.disconnect();
      usage.disconnect();
      client.close();
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ViKeys(
    {
      Cmd.exit: () => SystemNavigator.pop(),
      if (!busy) ...{
        Cmd.voices: () => showVoices(context, key.text.trim()),
        Cmd.vault: () => connect(vault: Platform.isLinux),
        if (Platform.isAndroid)
          Cmd.remember: () => setState(() => remember = !remember),
        Cmd.token: tokenFocus.requestFocus,
        Cmd.api: apiFocus.requestFocus,
        Cmd.connect: connect,
      },
    },
    child: Scaffold(
      appBar: Platform.isLinux
          ? AppBar(
              title: const Text('BG Tutor'),
              actions: [
                VoiceButton(
                  busy ? null : () => showVoices(context, key.text.trim()),
                ),
                const HelpButton(),
              ],
            )
          : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const BannerArt(
                    title: 'Здравей!',
                    subtitle: 'BG TUTOR    /    BULGARIAN',
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Connect to your tutor',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  const Text(Tutor.host, style: TextStyle(color: pine)),
                  const SizedBox(height: 20),
                  ...credentials(),
                  if (!busy && !Platform.isLinux)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: VoiceButton(
                        () => showVoices(context, key.text.trim()),
                      ),
                    ),
                  if (busy) const LinearProgressIndicator(),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 18),
                  const Text(
                    'AI voice uses OpenAI credits. Lessons, tool results and your turns go to OpenAI. Study time, the last tutor prompt and usage sync automatically to f3s. You control tutor write permissions.',
                    style: TextStyle(fontSize: 13, height: 1.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  List<Widget> credentials() => [
    if (Platform.isLinux) ...[
      FilledButton.icon(
        onPressed: busy ? null : () => connect(vault: true),
        icon: const Icon(Icons.lock_outline),
        label: const Text('Connect with foostore'),
      ),
      const SizedBox(height: 16),
      const Text('OR ENTER KEYS', style: eyebrow),
      const SizedBox(height: 12),
    ],
    field('f3s bearer token', token),
    const SizedBox(height: 12),
    field('OpenAI API key', key),
    if (Platform.isAndroid)
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Remember on this device'),
        value: remember,
        onChanged: busy ? null : (v) => setState(() => remember = v!),
      ),
    const SizedBox(height: 14),
    FilledButton.tonal(
      onPressed: busy ? null : connect,
      child: const Text('Browse lessons'),
    ),
  ];

  Widget field(String label, TextEditingController controller) => TextField(
    enabled: !busy,
    controller: controller,
    focusNode: controller == token ? tokenFocus : apiFocus,
    onSubmitted: (_) =>
        controller == token ? apiFocus.requestFocus() : connect(),
    obscureText: true,
    autocorrect: false,
    enableSuggestions: false,
    decoration: InputDecoration(
      labelText: label,
      prefixIcon: const Icon(Icons.key_outlined),
    ),
  );
}

class BannerArt extends StatelessWidget {
  const BannerArt({required this.title, required this.subtitle, super.key});
  final String title, subtitle;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(24),
    child: ColoredBox(
      color: pine,
      child: CustomPaint(
        painter: _Hills(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 84, 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                subtitle,
                style: eyebrow.copyWith(color: const Color(0xffbeebd5)),
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -1,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Hills extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawCircle(Offset(w - 46, h - 50), 23, Paint()..color = accent);
    for (final (shift, color) in [(0.0, 0xff298977), (25.0, 0xff0a443f)]) {
      final path = Path()
        ..moveTo(w * .18, h)
        ..lineTo(w - 128, h - 34 + shift)
        ..lineTo(w - 96, h - 22 + shift)
        ..lineTo(w - 64, h - 45 + shift)
        ..lineTo(w - 20, h - 23 + shift)
        ..lineTo(w, h - 36 + shift)
        ..lineTo(w, h)
        ..close();
      canvas.drawPath(path, Paint()..color = Color(color));
    }
  }

  @override
  bool shouldRepaint(_Hills oldDelegate) => false;
}

class Library extends ConsumerStatefulWidget {
  const Library(this.items, {super.key});
  final List<Chapter> items;
  @override
  ConsumerState<Library> createState() => _LibraryState();
}

class _LibraryState extends ConsumerState<Library> {
  late List<Chapter> items = widget.items;
  Json? lastSeen;
  @override
  void initState() {
    super.initState();
    study.addListener(_refreshCheckpoint);
  }

  void _refreshCheckpoint() {
    if (lastSeen != study.resume) setState(() => lastSeen = study.resume);
  }

  String search = '';
  final searchFocus = FocusNode();
  final filter = TextEditingController();
  final selection = Selection();

  @override
  void dispose() {
    study.removeListener(_refreshCheckpoint);
    searchFocus.dispose();
    filter.dispose();
    super.dispose();
  }

  void searchFor(String value) => setState(() {
    search = value.toLowerCase().trim();
    selection.index = -1;
  });

  static const words = 'Start a vocabulary drill using get_vocabulary_drill.';
  static const mistakes = 'Start a mistake quiz using get_mistake_quiz.';
  void interview() => open(items.firstWhere((c) => c.id == 'study/interview'));

  Bindings shortcuts(List<Chapter> chapters, Chapter first) => {
    ...selection.bind(
      chapters.length,
      () => setState(() {}),
      (i) => open(chapters[i]),
    ),
    Cmd.filter: () {
      searchFocus.requestFocus();
      filter.selection = TextSelection(
        baseOffset: 0,
        extentOffset: filter.text.length,
      );
    },
    Cmd.reset: () {
      filter.clear();
      searchFor('');
    },
    Cmd.back: () => Navigator.pop(context),
    Cmd.resume: () => open(first),
    Cmd.words: () => open(Chapter.activity('Words', 'Words', words)),
    Cmd.mistakes: () =>
        open(Chapter.activity('Mistakes', 'Mistakes', mistakes)),
    Cmd.exams: exams,
    if (tutor.hasTalk) Cmd.everyday: everyday,
    if (tutor.tools.containsKey('list_episodes')) Cmd.podcasts: podcasts,
    if (items.any((c) => c.id == 'study/interview')) Cmd.interview: interview,
    Cmd.study: () => showStudy(context),
    Cmd.permissions: () => showPermissions(context, tutor),
    Cmd.usage: () => showUsage(context),
    Cmd.voices: () => showVoices(context, tutor.access.key),
  };
  Tutor get tutor => ref.read(tutorProvider);

  void everyday() =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => EverydayPage(tutor)));

  Future<void> podcasts() async {
    try {
      final data = await tutor.tool('list_episodes');
      if (!mounted) return;
      final entries = [
        for (final ep in data['episodes'])
          if (ep['ready'] == true)
            Chapter.activity(
              ep['title'],
              'podcast/${ep["episode_id"]}',
              'Practise episode_id ${ep["episode_id"]}. Call get_paragraph at index 1 to begin. Continue one paragraph at a time.',
            ),
      ];
      if (entries.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No prepared podcast episodes on this server.'),
          ),
        );
        return;
      }
      await chooseActivity(entries);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not load podcasts.')),
        );
      }
    }
  }

  Future<void> open(Chapter c) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Conversation(tutor, c, speech: preferredSpeech.value),
      ),
    );
    study.finish();
    if (!mounted) return;
    setState(() {});
    try {
      final fresh = await tutor.plan();
      if (mounted) setState(() => items = fresh);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not refresh progress. Reconnect to retry.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = [
      ...items,
      Chapter.activity('Words', 'Words', words),
      Chapter.activity('Mistakes', 'Mistakes', mistakes),
      ...examEntries,
    ].where(tutor.matches).firstOrNull;
    final review = items.where((c) => c.review).firstOrNull;
    final first =
        saved ??
        review ??
        items.firstWhere((c) => c.grammar, orElse: () => items.first);
    final chapters = items
        .where(
          (c) => '${c.title} ${c.label} ${c.id}'.toLowerCase().contains(search),
        )
        .toList();
    chapters.sort((a, b) {
      final group = (a.grammar ? 0 : 1).compareTo(b.grammar ? 0 : 1);
      if (group != 0) return group;
      return a.id == b.id ? a.index.compareTo(b.index) : a.id.compareTo(b.id);
    });
    return ViKeys(
      shortcuts(chapters, first),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('BG Tutor'),
          actions: [
            if (MediaQuery.sizeOf(context).width > 880)
              Padding(
                padding: const EdgeInsets.only(right: 18),
                child: Text(
                  'f3s v${tutor.version}   ·   ${tutor.tools.length} tools',
                  style: const TextStyle(fontSize: 13, color: pine),
                ),
              ),
            if (Platform.isLinux && MediaQuery.sizeOf(context).width >= 520)
              VoiceButton(() => showVoices(context, tutor.access.key)),
            const HelpButton(),
            const SizedBox(width: 8),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView.builder(
              scrollCacheExtent: const ScrollCacheExtent.pixels(50000),
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
              itemCount: chapters.length + 1,
              itemBuilder: (_, index) {
                if (index > 0) return tile(chapters[index - 1], index - 1);
                return overview(
                  first,
                  saved != null || review != null,
                  chapters.isEmpty,
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget overview(Chapter first, bool resume, bool empty) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (tutor.hasTalk)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              const ChoiceChip(
                selected: true,
                label: Text('Citizenship'),
                avatar: Icon(Icons.school_outlined),
                showCheckmark: false,
              ),
              ActionChip(
                onPressed: everyday,
                avatar: const Icon(Icons.forum_outlined),
                label: const Text('Everyday Bulgarian'),
              ),
              if (tutor.tools.containsKey('list_episodes'))
                ActionChip(
                  onPressed: podcasts,
                  avatar: const Icon(Icons.podcasts),
                  label: const Text('Podcasts'),
                ),
            ],
          ),
        ),
      Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        children: [
          if (!Platform.isLinux || MediaQuery.sizeOf(context).width < 520)
            VoiceButton(() => showVoices(context, tutor.access.key)),
          if (!Platform.isLinux)
            Text('f3s v${tutor.version} · ${tutor.tools.length} tools'),
          const UsageButton(),
          const StudyButton(),
          TextButton.icon(
            onPressed: () => showPermissions(context, tutor),
            icon: const Icon(Icons.admin_panel_settings_outlined, size: 18),
            label: const Text('MCP permissions'),
          ),
        ],
      ),
      BannerArt(
        title: first.title,
        subtitle: tutor.matches(first)
            ? 'SAVED PROGRESS'
            : !resume
            ? 'FIRST LESSON'
            : 'SAVED REVIEW',
      ),
      if (tutor.matches(first))
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            tutor.resume!['prompt'] ?? '',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        )
      else if (first.note.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(first.note, style: const TextStyle(height: 1.45)),
        ),
      const SizedBox(height: 14),
      FilledButton.icon(
        onPressed: () => open(first),
        icon: const Icon(Icons.graphic_eq),
        label: Text(!resume ? 'Start voice lesson' : 'Resume voice lesson'),
      ),
      const SizedBox(height: 10),
      activities(),
      const SizedBox(height: 16),
      TextField(
        controller: filter,
        focusNode: searchFocus,
        onChanged: searchFor,
        onSubmitted: (_) {
          searchFocus.unfocus();
          setState(() => selection.index = 0);
        },
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          hintText: 'Search ${items.length} study sections',
        ),
      ),
      const SizedBox(height: 10),
      if (empty) const Text('No matching lessons.'),
    ],
  );

  Widget activities() => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      action(Icons.menu_book, 'Words', words),
      action(Icons.history_edu, 'Mistakes', mistakes),
      ActionChip(
        avatar: const Icon(Icons.assignment_outlined),
        label: const Text('Exams'),
        onPressed: exams,
      ),
      if (items.any((c) => c.id == 'study/interview'))
        ActionChip(
          avatar: const Icon(Icons.forum_outlined),
          label: const Text('Interview'),
          onPressed: interview,
        ),
    ],
  );

  Widget action(IconData icon, String name, String prompt) => ActionChip(
    avatar: Icon(icon),
    label: Text(name),
    onPressed: () => open(Chapter.activity(name, name, prompt)),
  );

  List<Chapter> get examEntries => [
    for (final test in tutor.tests)
      Chapter.activity(
        test['title'],
        test['test_id'],
        'Use test_id ${test["test_id"]}. Ask whether to practise one question at a time with feedback or take a full timed mock. Use get_citizenship_question or get_citizenship_exam accordingly.',
      ),
  ];

  Future<void> exams() => chooseActivity(examEntries);
  Future<void> chooseActivity(List<Chapter> entries) async {
    final cursor = Selection();
    final choice = await showModalBottomSheet<Chapter>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          void choose(int i) => Navigator.pop(ctx, entries[i]);
          return ViKeys(
            {
              Cmd.back: () => Navigator.pop(ctx),
              ...cursor.bind(entries.length, () => update(() {}), choose),
            },
            child: SafeArea(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (i, entry) in entries.indexed)
                      ListTile(
                        key: cursor.key(i),
                        selected: cursor.index == i,
                        selectedTileColor: const Color(0xffdff2e8),
                        title: Text(entry.title),
                        subtitle: Text(entry.id),
                        onTap: () => choose(i),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (choice != null && mounted) await open(choice);
  }

  Widget tile(Chapter c, int index) => Card(
    key: selection.key(index),
    margin: const EdgeInsets.only(bottom: 7),
    elevation: 0,
    color: selection.index == index ? const Color(0xffbeebd5) : Colors.white,
    child: ListTile(
      onTap: () => open(c),
      minTileHeight: 68,
      leading: CircleAvatar(
        backgroundColor: const Color(0xffdff2e8),
        foregroundColor: pine,
        child: c.grammar ? Text(c.number) : const Icon(Icons.article_outlined),
      ),
      title: Text(c.title, style: const TextStyle(fontWeight: FontWeight.w600)),
      trailing: Icon(
        c.review ? Icons.bookmark : Icons.chevron_right,
        color: pine,
      ),
    ),
  );
}
