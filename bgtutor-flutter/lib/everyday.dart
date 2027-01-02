import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:shared_preferences/shared_preferences.dart';

import 'conversation.dart';
import 'keys.dart';
import 'main.dart' show pine, eyebrow;
import 'permissions.dart';
import 'study.dart';
import 'study_view.dart';
import 'tutor.dart';
import 'voices_view.dart';

const styles = {
  'roleplay': 'Role-play',
  'guided': 'Guided',
  'free': 'Free chat',
};
const levels = ['auto', 'A1', 'A2', 'B1', 'B2', 'C1', 'C2'];
const corrections = {
  'natural': 'Recast important mistakes as we talk.',
  'immersion': 'Stay in character. Review at the end.',
  'intensive': 'Explain clear mistakes and let me retry.',
  'silent':
      'Log clear mistakes without correcting aloud. Write permissions apply.',
};

class EverydayPage extends StatefulWidget {
  const EverydayPage(this.tutor, {super.key});
  final Tutor tutor;
  @override
  State<EverydayPage> createState() => _EverydayPageState();
}

class _EverydayPageState extends State<EverydayPage> {
  final cursor = Selection(), field = FocusNode();
  final search = TextEditingController();
  String query = '', level = 'auto', style = 'roleplay', correction = 'natural';
  bool busy = true, walking = false;
  String? error;
  List<Json> scenes = [];
  Json stats = {};
  Tutor get tutor => widget.tutor;
  String get pref => 'bgTutor.everyday.v1.${tutor.scope}';

  @override
  void initState() {
    super.initState();
    unawaited(load(initial: true));
  }

  @override
  void dispose() {
    field.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> load({bool initial = false}) async {
    if (!initial) {
      setState(() {
        busy = true;
        error = null;
      });
    }
    try {
      if (initial) await restore();
      if (talkStudy.resume != null) await talkStudy.sync();
      final data = await Future.wait([
        tutor.tool('list_scenarios'),
        tutor.tool('get_conversation_stats'),
      ]);
      if (!mounted) return;
      scenes = (data.first['scenarios'] as List).cast<Json>();
      stats = data.last;
      cursor.index = -1;
    } catch (_) {
      error = 'Could not load conversations. Check f3s and retry.';
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> restore() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getStringList(pref);
      if (saved == null || saved.length != 3) return;
      if (levels.contains(saved[0])) level = saved[0];
      if (styles.containsKey(saved[1])) style = saved[1];
      if (corrections.containsKey(saved[2])) correction = saved[2];
    } catch (_) {
      /* Defaults work without preferences. */
    }
  }

  Future<void> start(String id) async {
    if (busy) return;
    field.unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = id == 'resume'
          ? await tutor.tool('resume_conversation')
          : await tutor.tool('start_conversation', {
              'scenario': id,
              'style': id == 'free' ? 'free' : style,
              'level': level,
              'corrections': correction,
            });
      if (data['talk'] == null) {
        throw const Problem('There is no active conversation.');
      }
      try {
        await (await SharedPreferences.getInstance()).setStringList(pref, [
          level,
          style,
          correction,
        ]);
      } catch (_) {
        /* Keep settings in memory for this visit. */
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => Conversation(
            tutor,
            Chapter.talk(data),
            speech: preferredSpeech.value,
            walking: walking,
          ),
        ),
      );
      study.finish();
      talkStudy.finish();
      await talkStudy.sync();
      if (mounted) await load();
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Could not open this conversation. Refresh and retry.';
        });
      }
    }
  }

  String next(Iterable<String> values, String current) =>
      values.elementAt((values.toList().indexOf(current) + 1) % values.length);
  void filter(String value) => setState(() {
    query = value.toLowerCase().trim();
    cursor.index = -1;
  });
  Bindings keys(List<Json> entries) => {
    Cmd.back: () => Navigator.pop(context),
    if (!busy) ...{
      Cmd.refresh: load,
      Cmd.justTalk: () => start('free'),
      Cmd.surprise: () => start('surprise'),
      Cmd.weak: () => start('weak'),
      Cmd.walking: () => setState(() => walking = !walking),
      Cmd.history: history,
      Cmd.permissions: () => showPermissions(context, tutor),
      Cmd.voices: () => showVoices(context, tutor.access.key),
      Cmd.study: () => showStudy(context),
      if (stats['resume'] != null) Cmd.resume: () => start('resume'),
      Cmd.style: () => setState(() => style = next(styles.keys, style)),
      Cmd.level: () => setState(() => level = next(levels, level)),
      Cmd.correction: () =>
          setState(() => correction = next(corrections.keys, correction)),
      Cmd.filter: () {
        field.requestFocus();
        final ctx = field.context;
        if (ctx != null) {
          Scrollable.ensureVisible(ctx, alignment: .3);
        }
      },
      Cmd.reset: () {
        search.clear();
        filter('');
      },
      ...cursor.bind(
        entries.length,
        () => setState(() {}),
        (i) => start(entries[i]['id']),
      ),
    },
  };

  @override
  Widget build(BuildContext context) {
    final entries = scenes
        .where(
          (s) => '${s["category"]} ${s["title"]} ${s["goal"]} ${s["id"]}'
              .toLowerCase()
              .contains(query),
        )
        .toList();
    return ViKeys(
      keys(entries),
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Everyday Bulgarian',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          actions: [
            IconButton(
              tooltip: 'Conversation stats',
              onPressed: busy ? null : history,
              icon: const Icon(Icons.insights),
            ),
            const HelpButton(),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                // Keep all 30 scene keys mounted so Home and End can scroll to them.
                scrollCacheExtent: const ScrollCacheExtent.pixels(50000),
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  if (busy) const LinearProgressIndicator(),
                  if (error != null)
                    ListTile(
                      title: Text(error!),
                      trailing: TextButton(
                        onPressed: load,
                        child: const Text('Retry'),
                      ),
                    ),
                  if (scenes.isNotEmpty) ...[
                    intro(),
                    if (stats['resume'] != null) resumeTile(stats['resume']),
                    settings(),
                    const SizedBox(height: 12),
                    TextField(
                      controller: search,
                      focusNode: field,
                      onChanged: filter,
                      onSubmitted: (_) {
                        field.unfocus();
                        setState(() => cursor.index = 0);
                      },
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: 'Search ${scenes.length} scenarios',
                        suffixIcon: query.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  search.clear();
                                  filter('');
                                },
                              ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (entries.isEmpty) const Text('No matching scenarios.'),
                    for (final (i, scene) in entries.indexed)
                      sceneTile(i, scene),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget intro() => Container(
    decoration: BoxDecoration(
      color: pine,
      borderRadius: BorderRadius.circular(22),
    ),
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Хайде да поговорим!',
          style: TextStyle(
            fontSize: 23,
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Choose a scene below or talk about anything.',
          style: TextStyle(color: Colors.white),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xfff8b25b),
            foregroundColor: const Color(0xff132f30),
          ),
          onPressed: busy ? null : () => start('free'),
          icon: const Icon(Icons.mic),
          label: const Text('Just talk'),
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 4,
          children: [
            for (final (id, title, icon) in [
              ('surprise', 'Surprise me', Icons.shuffle),
              ('weak', 'Weak points', Icons.psychology_outlined),
            ])
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: busy ? null : () => start(id),
                icon: Icon(icon, size: 18),
                label: Text(title),
              ),
          ],
        ),
      ],
    ),
  );

  Widget resumeTile(Json saved) => Card(
    color: const Color(0xffdff2e8),
    elevation: 0,
    child: ListTile(
      leading: const Icon(Icons.bookmark_outline),
      title: Text(
        'Resume · ${scenes.where((s) => s["id"] == saved["talk"]["options"]["scenario"]).firstOrNull?["title"] ?? "Just talk"}',
      ),
      subtitle: Text(
        saved['prompt'] ?? '',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.play_arrow),
      onTap: busy ? null : () => start('resume'),
    ),
  );

  Widget menu(
    String title,
    String value,
    Map<String, String> labels,
    ValueChanged<String> change,
  ) => PopupMenuButton<String>(
    tooltip: title,
    enabled: !busy,
    initialValue: value,
    onSelected: (v) => setState(() => change(v)),
    itemBuilder: (_) => [
      for (final e in labels.entries)
        PopupMenuItem(value: e.key, child: Text(e.value)),
    ],
    child: Chip(
      label: Text(labels[value]!),
      avatar: const Icon(Icons.expand_more, size: 17),
    ),
  );

  Widget settings() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 10),
      Wrap(
        spacing: 6,
        children: [
          menu('Scenario style', style, styles, (v) => style = v),
          menu('Difficulty', level, {
            for (final l in levels)
              l: l == 'auto' ? 'Auto · ${stats["suggested_level"]}' : l,
          }, (v) => level = v),
          menu('Corrections', correction, {
            for (final c in corrections.keys)
              c: c[0].toUpperCase() + c.substring(1),
          }, (v) => correction = v),
        ],
      ),
      Text(corrections[correction]!, style: const TextStyle(fontSize: 13)),
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: const Text('Walking mode'),
        secondary: const Icon(Icons.headphones),
        value: walking,
        onChanged: (v) => setState(() => walking = v),
        subtitle: walking
            ? const Text('Confirm hands-free listening after the greeting.')
            : null,
      ),
      Wrap(
        spacing: 6,
        children: [
          TextButton.icon(
            onPressed: history,
            icon: const Icon(Icons.insights, size: 18),
            label: Text('${stats["sessions"]} reviews'),
          ),
          TextButton.icon(
            onPressed: () => showPermissions(context, tutor),
            icon: const Icon(Icons.admin_panel_settings_outlined, size: 18),
            label: const Text('MCP permissions'),
          ),
          TextButton.icon(
            onPressed: () => showVoices(context, tutor.access.key),
            icon: const Icon(Icons.record_voice_over, size: 18),
            label: const Text('Voice'),
          ),
          const StudyButton(),
          IconButton(
            onPressed: busy ? null : load,
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
    ],
  );

  Widget sceneTile(int i, Json scene) => Card(
    key: cursor.key(i),
    elevation: 0,
    margin: const EdgeInsets.only(bottom: 7),
    color: cursor.index == i ? const Color(0xffbeebd5) : Colors.white,
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            scene['category'].toString().toUpperCase(),
            style: eyebrow.copyWith(color: pine),
          ),
          Text(
            scene['title'],
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
        ],
      ),
      subtitle: Text(scene['goal']),
      trailing: Icon(
        stats['completed'][scene['id']] != null
            ? Icons.check_circle_outline
            : Icons.play_circle_outline,
        color: pine,
      ),
      onTap: busy ? null : () => start(scene['id']),
    ),
  );

  void history() {
    final time = StudyStats(
      DateTime.now(),
      Map<String, int>.from(stats['seconds']),
    );
    showDialog<void>(
      context: context,
      builder: (ctx) => ViKeys(
        {Cmd.back: () => Navigator.pop(ctx)},
        child: AlertDialog(
          title: const Text('Conversation stats'),
          scrollable: true,
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (name, n) in [
                  ('Today', time.on(0)),
                  ('Since Monday', time.week),
                  ('This month', time.month),
                ])
                  Text('$name · ${durationLabel(n)}'),
                const Divider(height: 24),
                Text(
                  '${stats["sessions"]} reviewed · Suggested level ${stats["suggested_level"]}',
                ),
                const Text(
                  'Use the flag or ask to finish for feedback. Ratings are tutor estimates.',
                ),
                for (final result in stats['recent']) ...[
                  const Divider(),
                  Text(
                    '${result["options"]["scenario"]} · ${result["options"]["level"]} · ${result["turns"]} replies',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'Confidence · ${result["assessment"]["confidence"]}\nComprehension · ${result["assessment"]["comprehension"]}',
                  ),
                  Text(result['assessment']['feedback']),
                ],
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}
