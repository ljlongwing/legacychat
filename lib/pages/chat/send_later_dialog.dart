import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// LJ fork: Beeper-style "Send later" time picker. Returns the chosen time.
Future<DateTime?> showSendLaterDialog(BuildContext context) =>
    showDialog<DateTime>(
      context: context,
      builder: (context) => const _SendLaterDialog(),
    );

/// Preset times, computed from [now] (exposed for the self-check test).
List<(String, DateTime)> sendLaterPresets(DateTime now) {
  DateTime at(DateTime d, int hour) => DateTime(d.year, d.month, d.day, hour);
  final today = DateTime(now.year, now.month, now.day);
  final evening = at(today, 20);
  // Next occurrence of [weekday], never today.
  DateTime next(int weekday) {
    final days = (weekday - now.weekday) % 7;
    return today.add(Duration(days: days == 0 ? 7 : days));
  }

  final saturday = next(DateTime.saturday);
  final monday = next(DateTime.monday);
  return [
    ('in an hour', now.add(const Duration(hours: 1))),
    ('in two hours', now.add(const Duration(hours: 2))),
    if (now.isBefore(evening.subtract(const Duration(minutes: 30))))
      ('this evening', evening),
    ('tomorrow morning', at(today.add(const Duration(days: 1)), 9)),
    ('tomorrow', now.add(const Duration(days: 1))),
    ('this weekend', at(saturday, 9)),
    ('next monday', at(monday, 9)),
    ('next week', now.add(const Duration(days: 7))),
    (
      'next month',
      DateTime(now.year, now.month + 1, now.day, now.hour, now.minute),
    ),
  ];
}

class _SendLaterDialog extends StatelessWidget {
  const _SendLaterDialog();

  Future<void> _pickCustom(BuildContext context) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))),
    );
    if (time == null || !context.mounted) return;
    Navigator.of(
      context,
    ).pop(DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fmt = DateFormat('EEE M/d/yyyy h:mm a');
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.schedule_send_outlined),
          SizedBox(width: 8),
          Text('Send later'),
        ],
      ),
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
      content: SizedBox(
        width: 420,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final (label, at) in sendLaterPresets(DateTime.now()))
              ListTile(
                dense: true,
                title: Text(label),
                trailing: Text(
                  fmt.format(at),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                onTap: () => Navigator.of(context).pop(at),
              ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.edit_calendar_outlined),
              title: const Text('Pick date & time…'),
              onTap: () => _pickCustom(context),
            ),
          ],
        ),
      ),
      actions: [
        Text(
          'Sent by your server, even if FluffyChat is closed.',
          style: TextStyle(fontSize: 12, color: theme.hintColor),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
