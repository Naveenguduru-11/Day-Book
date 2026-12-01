import 'dart:typed_data';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';

import '../data/app_controller.dart';
import 'shared.dart';

class ProfileScreen extends StatelessWidget {
  final AppController app;
  const ProfileScreen({super.key, required this.app});
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeading(
          'Your account',
          subtitle: 'Preferences for your day and your money.',
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeading(
                '${app.user?['name'] ?? 'Your account'}',
                subtitle: '${app.user?['email'] ?? ''}',
                action: TextButton(
                  onPressed: () => showForm(context, _NameForm(app: app)),
                  child: const Text('Edit name'),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => showForm(context, _PreferencesForm(app: app)),
                icon: const Icon(Icons.tune, size: 18),
                label: const Text('Financial & app preferences'),
              ),
              if (app.notificationWarning != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    app.notificationWarning!,
                    style: const TextStyle(color: amber),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeading(
                'Your data',
                subtitle: 'Download recorded data or a financial report.',
              ),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => showForm(context, _ExportForm(app: app)),
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: const Text('Export report'),
                  ),
                  OutlinedButton.icon(
                    onPressed:
                        () => _save(
                          context,
                          app,
                          '/export',
                          'daybook-data',
                          'json',
                          MimeType.json,
                        ),
                    icon: const Icon(Icons.folder_outlined, size: 18),
                    label: const Text('Export all data'),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (app.conflictCount > 0) ...[
          const SizedBox(height: 20),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeading(
                  'Changes needing review',
                  subtitle: 'These edits are still saved on this device.',
                  action: TextButton(
                    onPressed: () => runAction(context, app.retryConflicts),
                    child: const Text('Retry'),
                  ),
                ),
                ...app.conflicts.map(
                  (c) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${c['type']}'),
                    subtitle: Text(
                      '${c['message'] ?? 'Could not synchronize this change.'}',
                    ),
                    trailing: TextButton(
                      onPressed: () async {
                        if (await confirm(
                              context,
                              'Discard this change?',
                              'The saved server version will be shown. This local change cannot be recovered.',
                              action: 'Discard',
                            ) &&
                            context.mounted)
                          await runAction(
                            context,
                            () => app.discardConflict('${c['id']}'),
                          );
                      },
                      child: const Text('Discard'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),
        Panel(
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              OutlinedButton(
                onPressed: () async {
                  if (await confirm(
                        context,
                        'Sign out?',
                        'Unsynced changes stay encrypted on this device and return when you sign back in.',
                        action: 'Sign out',
                      ) &&
                      context.mounted)
                    await runAction(context, app.logout);
                },
                child: const Text('Sign out'),
              ),
              TextButton(
                onPressed:
                    () => showForm(context, _DeleteAccountForm(app: app)),
                child: const Text(
                  'Delete account',
                  style: TextStyle(color: red),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

Future<void> _save(
  BuildContext context,
  AppController app,
  String path,
  String name,
  String ext,
  MimeType mime,
) async {
  try {
    final bytes = await app.download(path);
    await FileSaver.instance.saveFile(
      name: name,
      bytes: Uint8List.fromList(bytes),
      fileExtension: ext,
      mimeType: mime,
    );
    if (context.mounted)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Export saved.')));
  } catch (e) {
    if (context.mounted)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Export could not be saved: $e')));
  }
}

class _NameForm extends StatefulWidget {
  final AppController app;
  const _NameForm({required this.app});
  @override
  State<_NameForm> createState() => _NameFormState();
}

class _NameFormState extends State<_NameForm> {
  late final TextEditingController name;
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    name = TextEditingController(text: '${widget.app.user?['name'] ?? ''}');
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (name.text.trim().isEmpty) {
      setState(() => error = 'Enter your name.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.app.updateProfile(name.text);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FormFrame(
    title: 'Edit name',
    error: error,
    children: [
      TextField(
        controller: name,
        decoration: const InputDecoration(labelText: 'Name'),
      ),
    ],
    action: FilledButton(
      onPressed: busy ? null : save,
      child: const Text('Save'),
    ),
  );
}

class _PreferencesForm extends StatefulWidget {
  final AppController app;
  const _PreferencesForm({required this.app});
  @override
  State<_PreferencesForm> createState() => _PreferencesFormState();
}

class _PreferencesFormState extends State<_PreferencesForm> {
  late final TextEditingController opening,
      income,
      savingsTarget,
      timezone,
      reminder;
  late String currency, theme;
  late bool notifications;
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    final p = widget.app.preferences;
    opening = TextEditingController(text: moneyEdit(p['openingBalanceMinor']));
    income = TextEditingController(
      text: moneyEdit(p['expectedMonthlyIncomeMinor']),
    );
    savingsTarget = TextEditingController(
      text: moneyEdit(p['monthlySavingsTargetMinor']),
    );
    timezone = TextEditingController(
      text: '${p['timezone'] ?? 'Asia/Kolkata'}',
    );
    reminder = TextEditingController(text: '${p['reminderTime'] ?? '20:00'}');
    currency = '${p['currency'] ?? 'INR'}';
    theme = '${p['theme'] ?? 'system'}';
    notifications = p['notificationsEnabled'] != false;
  }

  @override
  void dispose() {
    for (final c in [opening, income, savingsTarget, timezone, reminder]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(reminder.text.trim()))
        throw const FormatException(
          'Use a 24-hour reminder time, for example 20:00.',
        );
      final payload = {
        'currency': currency,
        'theme': theme,
        'timezone': timezone.text.trim(),
        'openingBalanceMinor':
            opening.text.trim().startsWith('-')
                ? -moneyInput(opening.text.trim().substring(1))
                : moneyInput(opening.text),
        'expectedMonthlyIncomeMinor': moneyInput(income.text),
        'monthlySavingsTargetMinor': moneyInput(savingsTarget.text),
        'reminderTime': reminder.text.trim(),
        'notificationsEnabled': notifications,
      };
      await widget.app.submit(
        'preferences.update',
        recordId: widget.app.preferences['id'],
        baseVersion: amount(widget.app.preferences['version']),
        payload: payload,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FormFrame(
    title: 'Preferences',
    error: error,
    children: [
      Text(
        'These amounts are manually entered. Available money is a calculation, not a bank balance.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      TextField(
        controller: opening,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Opening available money'),
      ),
      TextField(
        controller: income,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          labelText: 'Expected monthly income (estimate)',
        ),
      ),
      TextField(
        controller: savingsTarget,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Monthly savings target'),
      ),
      selectField(
        label: 'Currency',
        value: currency,
        values: const {
          'INR': 'INR · Indian rupee',
          'USD': 'USD · US dollar',
          'EUR': 'EUR · Euro',
          'GBP': 'GBP · Pound',
        },
        onChanged: (v) => setState(() => currency = v),
      ),
      Text(
        'Currency cannot be changed once monetary records exist; values are never converted automatically.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      TextField(
        controller: timezone,
        decoration: const InputDecoration(
          labelText: 'Time zone',
          helperText: 'For example Asia/Kolkata',
        ),
      ),
      TextField(
        controller: reminder,
        decoration: const InputDecoration(
          labelText: 'Daily review time',
          helperText: '24-hour time, for example 20:00',
        ),
      ),
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        value: notifications,
        title: const Text('Device reminders'),
        onChanged: (v) => setState(() => notifications = v),
      ),
      selectField(
        label: 'Appearance',
        value: theme,
        values: const {
          'system': 'Use device setting',
          'light': 'Light',
          'dark': 'Dark',
        },
        onChanged: (v) => setState(() => theme = v),
      ),
    ],
    action: FilledButton(
      onPressed: busy ? null : save,
      child: Text(busy ? 'Saving…' : 'Save preferences'),
    ),
  );
}

class _ExportForm extends StatefulWidget {
  final AppController app;
  const _ExportForm({required this.app});
  @override
  State<_ExportForm> createState() => _ExportFormState();
}

class _ExportFormState extends State<_ExportForm> {
  late String from, to;
  String format = 'csv';
  final Map<String, Map<String, bool>> selections = {
    'csv': {for (final key in sectionLabels.keys) key: true},
    'pdf': {for (final key in sectionLabels.keys) key: ['summary', 'categories', 'budgets'].contains(key)},
  };
  Map<String, bool> get sections => selections[format]!;
  static const sectionLabels = {
    'summary': 'Financial summary',
    'expenses': 'Expense timeline',
    'income': 'Income',
    'categories': 'Category spending',
    'budgets': 'Budget utilization',
    'planned': 'Planned vs actual',
    'tasks': 'Task-related spending',
    'savings': 'Savings',
  };
  @override
  void initState() {
    super.initState();
    final now = userNow(widget.app);
    from = day(DateTime(now.year, now.month));
    to = day(now);
  }

  @override
  Widget build(BuildContext context) => FormFrame(
    title: 'Export report',
    children: [
      DateField(
        label: 'From',
        value: from,
        onChanged: (v) => setState(() => from = v),
      ),
      DateField(
        label: 'To',
        value: to,
        onChanged: (v) => setState(() => to = v),
      ),
      selectField(
        label: 'Format',
        value: format,
        values: const {'csv': 'CSV spreadsheet', 'pdf': 'PDF document'},
        onChanged: (v) => setState(() => format = v),
      ),
      const Text(
        'Include in report',
        style: TextStyle(fontWeight: FontWeight.w600),
      ),
      ...sections.keys.map(
        (key) => CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(sectionLabels[key]!),
          value: sections[key],
          onChanged: (value) => setState(() => sections[key] = value ?? false),
        ),
      ),
      if (!sections.values.any((selected) => selected))
        const Text(
          'Choose at least one report section.',
          style: TextStyle(color: red),
        ),
      if (from.compareTo(to) > 0)
        const Text(
          'Choose an end date after the start date.',
          style: TextStyle(color: red),
        ),
    ],
    action: FilledButton(
      onPressed:
          from.compareTo(to) > 0 || !sections.values.any((selected) => selected)
              ? null
              : () => _save(
                context,
                widget.app,
                '/reports?format=$format&from=$from&to=$to&sections=${sections.entries.where((entry) => entry.value).map((entry) => entry.key).join(',')}',
                'daybook-$from-$to',
                format,
                format == 'pdf' ? MimeType.pdf : MimeType.csv,
              ),
      child: const Text('Download report'),
    ),
  );
}

class _DeleteAccountForm extends StatefulWidget {
  final AppController app;
  const _DeleteAccountForm({required this.app});
  @override
  State<_DeleteAccountForm> createState() => _DeleteAccountFormState();
}

class _DeleteAccountFormState extends State<_DeleteAccountForm> {
  final password = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  Future<void> remove() async {
    if (!await confirm(
      context,
      'Permanently delete your account?',
      'Your account and recorded data will be deleted. This cannot be undone.',
      action: 'Delete account',
    ))
      return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.app.deleteAccount(password.text);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FormFrame(
    title: 'Delete account',
    error: error,
    children: [
      const Text(
        'Enter your password to permanently delete your account and its records.',
      ),
      TextField(
        controller: password,
        obscureText: true,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(labelText: 'Password'),
      ),
    ],
    action: FilledButton(
      onPressed: busy || password.text.isEmpty ? null : remove,
      child: const Text('Delete account'),
    ),
  );
}
