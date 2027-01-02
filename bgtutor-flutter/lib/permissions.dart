import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'keys.dart';
import 'tutor.dart';

class Permissions {
  Permissions(Tutor tutor) : key = 'bgTutor.approvals.v1.${tutor.scope}';
  final String key;

  Future<List<String>> grants() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return [...?prefs.getStringList(key)]..sort();
    } catch (_) {
      return [];
    }
  }

  Future<bool> store(List<String> names) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (await prefs.setStringList(key, names)) return true;
      // The preferences cache can change even when persistent storage fails.
      await prefs.reload();
    } catch (_) {
      return false;
    }
    return false;
  }
}

Future<bool> approveChange(
  BuildContext context,
  Tutor tutor,
  String name,
  Json args,
) async {
  if (!tutor.modelTool(name)) return false;
  final permissions = Permissions(tutor);
  final granted = await permissions.grants();
  if (!context.mounted) return false;
  if (granted.contains(name)) return true;
  final choice = await showDialog<Cmd>(
    context: context,
    builder: (ctx) {
      void choose(Cmd cmd) => Navigator.pop(ctx, cmd);
      return ViKeys(
        {
          Cmd.allow: () => choose(Cmd.allow),
          Cmd.always: () => choose(Cmd.always),
          Cmd.decline: () => choose(Cmd.decline),
          Cmd.back: () => choose(Cmd.decline),
        },
        child: AlertDialog(
          title: const Text('Update your f3s data?'),
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                '$name\n\n${const JsonEncoder.withIndent("  ").convert(args)}',
              ),
              const SizedBox(height: 16),
              const Text(
                'Always approve allows this action with any arguments for this login on this device. Revoke it under MCP permissions in the library.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => choose(Cmd.decline),
              child: const Text('Skip'),
            ),
            TextButton(
              onPressed: () => choose(Cmd.always),
              child: const Text('Always approve'),
            ),
            FilledButton(
              onPressed: () => choose(Cmd.allow),
              child: const Text('Allow once'),
            ),
          ],
        ),
      );
    },
  );
  if (!context.mounted) return false;
  if (choice != Cmd.always) return choice == Cmd.allow;
  if (!await permissions.store([...granted, name]) && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Allowed once. Could not save permission.')),
    );
  }
  return context.mounted;
}

Future<void> showPermissions(BuildContext context, Tutor tutor) async {
  final permissions = Permissions(tutor);
  final names = await permissions.grants();
  if (!context.mounted) return;
  final cursor = Selection();
  var busy = false, failed = false;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        Future<void> revoke([int? index]) async {
          if (busy) return;
          update(() => busy = true);
          final remaining = index == null
              ? <String>[]
              : ([...names]..removeAt(index));
          final ok = await permissions.store(remaining);
          if (!ctx.mounted) return;
          update(() {
            busy = false;
            failed = !ok;
            if (ok) {
              names
                ..clear()
                ..addAll(remaining);
              cursor.index = -1;
            }
          });
        }

        return ViKeys(
          {
            Cmd.back: () => Navigator.pop(ctx),
            if (names.isNotEmpty) ...{
              ...cursor.bind(
                names.length,
                () => update(() {}),
                (i) => revoke(i),
              ),
              Cmd.revoke: revoke,
            },
          },
          child: AlertDialog(
            title: const Text('MCP permissions'),
            scrollable: true,
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    names.isEmpty
                        ? 'No automatic approvals. The tutor will ask before making changes.'
                        : 'Always approved for this login on this device. Select an action to revoke it.',
                  ),
                  for (final (i, name) in names.indexed)
                    ListTile(
                      key: cursor.key(i),
                      selected: cursor.index == i,
                      contentPadding: EdgeInsets.zero,
                      title: Text(name),
                      trailing: const Icon(Icons.remove_circle_outline),
                      onTap: () => revoke(i),
                    ),
                  if (failed)
                    const Text('Could not revoke permission. Try again.'),
                  const SizedBox(height: 12),
                  const Text(
                    'The app automatically syncs study time, resume points and usage totals separately.',
                  ),
                ],
              ),
            ),
            actions: [
              if (names.isNotEmpty)
                TextButton(
                  onPressed: busy ? null : revoke,
                  child: const Text('Revoke all'),
                ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done'),
              ),
            ],
          ),
        );
      },
    ),
  );
}
