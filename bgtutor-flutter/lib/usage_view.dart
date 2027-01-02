import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'usage.dart';
import 'keys.dart';

void showUsage(BuildContext context) {
  usage.sync();
  showDialog<void>(context: context, builder: (_) => const _Details());
}

String money(double value) =>
    '\$${value.toStringAsFixed(value > 0 && value < .01 ? 4 : 2)}';

class UsageButton extends StatelessWidget {
  const UsageButton({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: usage,
    builder: (context, _) {
      final spent = usage.total(DateTime.now());
      return TextButton.icon(
        icon: const Icon(Icons.data_usage, size: 17),
        label: Text(
          'Monthly API · ${usage.lastSync == null ? "local" : "f3s"} · ~${money(spent.usd)}${spent.partial || !usage.saved || usage.syncFailed ? "*" : ""}',
        ),
        onPressed: () => showUsage(context),
      );
    },
  );
}

class _Details extends StatefulWidget {
  const _Details();
  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  final amount = TextEditingController(text: usage.budget?.toString() ?? '');
  final day = TextEditingController(text: usage.renewal.toString());
  String? error;
  final amountFocus = FocusNode(), dayFocus = FocusNode();

  @override
  void dispose() {
    amountFocus.dispose();
    dayFocus.dispose();
    amount.dispose();
    day.dispose();
    super.dispose();
  }

  void save() {
    final dollars = double.tryParse(amount.text.trim().replaceAll(',', '.'));
    final renewal = int.tryParse(day.text);
    if (renewal == null ||
        renewal < 1 ||
        renewal > 31 ||
        (amount.text.trim().isNotEmpty &&
            (dollars == null || !dollars.isFinite || dollars <= 0))) {
      setState(
        () => error = 'Enter a positive amount or leave it empty, and a day from 1 to 31.',
      );
      return;
    }
    usage.configure(dollars, renewal);
    Navigator.pop(context);
  }

  Future<void> billing() async {
    final link = Uri.parse(
      'https://platform.openai.com/settings/organization/billing/overview',
    );
    try {
      if (await launchUrl(link, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // A minimal Linux desktop may have no browser registered.
    }
    if (mounted) setState(() => error = link.toString());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: usage,
    builder: (context, _) {
      final now = DateTime.now();
      final period = cycle(now, usage.renewal);
      final total = usage.total(now);
      final left = (usage.budget ?? 0) - total.usd;
      return ViKeys(
        {
          Cmd.back: () => Navigator.pop(context),
          Cmd.amount: amountFocus.requestFocus,
          Cmd.day: dayFocus.requestFocus,
          Cmd.billing: billing,
          Cmd.save: save,
        },
        child: AlertDialog(
          title: Text(
            usage.lastSync == null
                ? 'API usage · this device'
                : 'API usage · shared on f3s',
          ),
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '~${money(total.usd)} used · ${total.tokens} tokens',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (usage.budget != null)
                Text(
                  '~${money(left.abs())} ${left < 0 ? "over budget" : "left in budget"}',
                ),
              Text('Resets on ${date(period.end)} (local time)'),
              const SizedBox(height: 12),
              if (usage.lastSync case final synced?)
                Text(
                  'Includes BG Tutor devices synced by ${TimeOfDay.fromDateTime(synced).format(context)}. Local tracking began ${usage.since}.',
                )
              else
                Text('Local BG Tutor estimates since ${usage.since}.'),
              if (usage.syncFailed)
                const Text(
                  'Sync unavailable. Other devices may be missing or out of date.',
                ),
              const Text(
                'Estimates exclude other apps. Your budget and reset day apply on this device.',
              ),
              if (total.partial) const Text('Some usage details were missing.'),
              if (!usage.saved)
                const Text(
                  'Local storage unavailable. Totals may be incomplete.',
                ),
              TextButton(
                onPressed: billing,
                child: const Text('OpenAI balance and credit expiry ↗'),
              ),
              TextField(
                controller: amount,
                focusNode: amountFocus,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Monthly budget in USD (optional)',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: day,
                focusNode: dayFocus,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Reset day of month (1–31)',
                ),
              ),
              if (error != null) SelectableText(error!),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            FilledButton(onPressed: save, child: const Text('Save')),
          ],
        ),
      );
    },
  );
}
