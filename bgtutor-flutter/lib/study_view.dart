import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'keys.dart';
import 'main.dart' show pine, eyebrow;
import 'study.dart';

String durationLabel(int seconds) =>
    '${seconds ~/ 60} min ${(seconds % 60).toString().padLeft(2, '0')} s';

class StudyButton extends StatelessWidget {
  const StudyButton({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: study,
    builder: (_, _) => TextButton.icon(
      onPressed: () => showStudy(context),
      icon: const Icon(Icons.timer_outlined, size: 18),
      label: Text('Study · ${durationLabel(study.stats.on(0))}'),
    ),
  );
}

Future<void> showStudy(BuildContext context) async {
  unawaited(study.sync());
  await showDialog<void>(
    context: context,
    builder: (ctx) => ViKeys(
      {Cmd.back: () => Navigator.pop(ctx)},
      child: AlertDialog(
        title: const Text('Study time'),
        scrollable: true,
        content: SizedBox(
          width: 360,
          child: ListenableBuilder(
            listenable: study,
            builder: (_, _) {
              final stats = study.stats;
              final peak = List.generate(7, stats.on).fold(1, max);
              final saved = study.resume;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (label, total) in [
                    ('Today', stats.on(0)),
                    ('Since Monday', stats.week),
                    ('This month', stats.month),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(child: Text(label)),
                          Text(
                            durationLabel(total),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: pine,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Text('${stats.activeDays} active days this month'),
                  const Divider(height: 28),
                  const Text('LAST SEVEN DAYS', style: eyebrow),
                  for (var ago = 6; ago >= 0; ago--)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 38,
                            child: Text(
                              const [
                                'Mon',
                                'Tue',
                                'Wed',
                                'Thu',
                                'Fri',
                                'Sat',
                                'Sun',
                              ][stats.day(ago).weekday - 1],
                            ),
                          ),
                          Expanded(
                            child: LinearProgressIndicator(
                              value: stats.on(ago) / peak,
                              minHeight: 7,
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                          SizedBox(
                            width: 78,
                            child: Text(
                              '${(stats.on(ago) / 60).toStringAsFixed(1)} min',
                              textAlign: TextAlign.right,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const Divider(height: 28),
                  Text(
                    study.state,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  if (saved != null)
                    Text(
                      '${saved["turns"]} replies · ${saved["status"].replaceAll("_", " ")}',
                    ),
                  const SizedBox(height: 8),
                  const Text(
                    'Lessons save every minute and after turns. The timer pauses after a minute of inactivity.',
                    style: TextStyle(fontSize: 13),
                  ),
                ],
              );
            },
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
