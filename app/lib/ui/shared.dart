import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/app_controller.dart';

const green = Color(0xff28694d);
const amber = Color(0xffa56512);
const red = Color(0xffb94741);
typedef RowData = Map<String, dynamic>;
String day(DateTime date) => DateFormat('yyyy-MM-dd').format(date);
bool _timezoneDataReady = false;
DateTime userNow(AppController app) {
  if (!_timezoneDataReady) {
    tzdata.initializeTimeZones();
    _timezoneDataReady = true;
  }
  try {
    return tz.TZDateTime.now(
      tz.getLocation('${app.preferences['timezone'] ?? 'Asia/Kolkata'}'),
    );
  } catch (_) {
    return DateTime.now();
  }
}

int amount(dynamic n) => n is num ? n.toInt() : int.tryParse('$n') ?? 0;
int sum(Iterable<RowData> rows, [String key = 'amountMinor']) =>
    rows.fold(0, (total, r) => total + amount(r[key]));
int moneyInput(String text) {
  final clean = text.trim().replaceAll(',', '');
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(clean)) {
    throw const FormatException(
      'Enter an amount with up to two decimal places.',
    );
  }
  final parts = clean.split('.');
  final value =
      int.parse(parts[0]) * 100 +
      (parts.length > 1 ? int.parse(parts[1].padRight(2, '0')) : 0);
  if (value > 9007199254740991)
    throw const FormatException('This amount is too large.');
  return value;
}

String moneyEdit(dynamic n) => (amount(n) / 100).toStringAsFixed(2);
String money(AppController app, num value) {
  final currency = app.preferences['currency']?.toString() ?? 'INR';
  final symbol =
      {'INR': '₹', 'USD': '\$', 'EUR': '€', 'GBP': '£', 'JPY': '¥'}[currency] ??
      '$currency ';
  return NumberFormat.currency(
    locale: currency == 'INR' ? 'en_IN' : 'en_US',
    symbol: symbol,
    decimalDigits: value % 100 == 0 ? 0 : 2,
  ).format(value / 100);
}

String category(AppController app, dynamic id) =>
    app
        .records('categories')
        .where((r) => r['id'] == id)
        .map((r) => '${r['name']}')
        .firstOrNull ??
    'Other';
int actual(AppController app, RowData task) =>
    sum(app.records('expenses').where((r) => r['taskId'] == task['id']));
int savings(AppController app, [String? goalId]) => app
    .records('savingsContributions')
    .where((r) => goalId == null || r['goalId'] == goalId)
    .fold(
      0,
      (s, r) =>
          s + (r['kind'] == 'withdrawal' ? -1 : 1) * amount(r['amountMinor']),
    );
int available(AppController app) =>
    amount(app.preferences['openingBalanceMinor']) +
    sum(app.records('income')) -
    sum(app.records('expenses')) -
    savings(app);
ThemeData daybookTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: green,
    brightness: brightness,
  ).copyWith(
    primary: dark ? const Color(0xff8bcdab) : green,
    surface: dark ? const Color(0xff18201c) : Colors.white,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
    scaffoldBackgroundColor:
        dark ? const Color(0xff111713) : const Color(0xfff6f7f3),
    dividerColor: dark ? const Color(0xff303a33) : const Color(0xffe5e9e2),
    textTheme: TextTheme(
      headlineLarge: const TextStyle(
        fontSize: 32,
        fontWeight: FontWeight.w600,
        letterSpacing: -1.1,
      ),
      headlineMedium: const TextStyle(
        fontSize: 25,
        fontWeight: FontWeight.w600,
        letterSpacing: -.6,
      ),
      titleLarge: const TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -.4,
      ),
      titleMedium: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      bodyMedium: TextStyle(
        fontSize: 14,
        height: 1.45,
        color: dark ? const Color(0xffd5ddd6) : const Color(0xff3d4940),
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        height: 1.4,
        color: dark ? const Color(0xffa2afa5) : const Color(0xff748078),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xff202a23) : const Color(0xfff8f9f6),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
          color: dark ? const Color(0xff344037) : const Color(0xffe2e7de),
        ),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    chipTheme: ChipThemeData(
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      height: 72,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(22),
    this.color,
  });
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(
      color: color ?? Theme.of(context).colorScheme.surface,
      border: Border.all(color: Theme.of(context).dividerColor),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

class SectionHeading extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? action;
  const SectionHeading(this.title, {super.key, this.subtitle, this.action});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
        if (action != null) action!,
      ],
    ),
  );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  const EmptyState({
    super.key,
    this.icon = Icons.inbox_outlined,
    required this.title,
    required this.message,
    this.action,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
    child: Column(
      children: [
        Icon(icon, size: 32, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 14),
        Text(
          title,
          style: Theme.of(context).textTheme.titleMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Text(
          message,
          style: Theme.of(context).textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
        if (action != null)
          Padding(padding: const EdgeInsets.only(top: 18), child: action!),
      ],
    ),
  );
}

class Metric extends StatelessWidget {
  final String label;
  final String value;
  final String? detail;
  final Color? color;
  const Metric(this.label, this.value, {super.key, this.detail, this.color});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 8),
      Text(
        value,
        style: Theme.of(
          context,
        ).textTheme.headlineMedium?.copyWith(color: color),
      ),
      if (detail != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(detail!, style: Theme.of(context).textTheme.bodySmall),
        ),
    ],
  );
}

class ResponsiveMetrics extends StatelessWidget {
  final List<Widget> children;
  const ResponsiveMetrics({super.key, required this.children});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final count = c.maxWidth < 600 ? 2 : children.length;
      final width = (c.maxWidth - (count - 1) * 20) / count;
      return Wrap(
        spacing: 20,
        runSpacing: 22,
        children:
            children.map((w) => SizedBox(width: width, child: w)).toList(),
      );
    },
  );
}

class StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  const StatusPill(this.label, {super.key, this.color = green});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 11),
    ),
  );
}

Future<void> runAction(
  BuildContext context,
  Future<void> Function() action, {
  String? success,
}) async {
  try {
    await action();
    if (context.mounted && success != null)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(success)));
  } catch (e) {
    if (context.mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: red,
        ),
      );
  }
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String message, {
  String action = 'Delete',
}) async =>
    await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(action),
              ),
            ],
          ),
    ) ??
    false;
Future<void> showForm(BuildContext context, Widget child) => showDialog(
  context: context,
  builder:
      (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: child,
        ),
      ),
);

class FormFrame extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final Widget action;
  final String? error;
  const FormFrame({
    super.key,
    required this.title,
    required this.children,
    required this.action,
    this.error,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 20),
          ...children.expand((w) => [w, const SizedBox(height: 16)]),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(error!, style: const TextStyle(color: red)),
            ),
          action,
        ],
      ),
    ),
  );
}

class DateField extends StatelessWidget {
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft),
    onPressed: () async {
      final parsed = DateTime.tryParse(value) ?? DateTime.now();
      final selected = await showDatePicker(
        context: context,
        initialDate: parsed,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
      );
      if (selected != null) onChanged(day(selected));
    },
    icon: const Icon(Icons.calendar_today_outlined, size: 17),
    label: Text(
      '$label: ${DateFormat('d MMM yyyy').format(DateTime.tryParse(value) ?? DateTime.now())}',
    ),
  );
}

Widget selectField({
  required String label,
  required String value,
  required Map<String, String> values,
  required ValueChanged<String> onChanged,
}) => DropdownButtonFormField<String>(
  initialValue: values.containsKey(value) ? value : values.keys.first,
  decoration: InputDecoration(labelText: label),
  isExpanded: true,
  items:
      values.entries
          .map(
            (e) => DropdownMenuItem(
              value: e.key,
              child: Text(e.value, overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
  onChanged: (v) {
    if (v != null) onChanged(v);
  },
);
Map<String, String> categoryOptions(AppController app) => {
  for (final r in app.records('categories')) '${r['id']}': '${r['name']}',
};
