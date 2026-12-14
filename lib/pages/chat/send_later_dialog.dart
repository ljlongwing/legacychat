import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// LJ fork: Beeper-style "Send later" time picker. Returns the chosen time.
/// Also used for chat reminders and snooze, with their own title and note.
Future<DateTime?> showSendLaterDialog(
  BuildContext context, {
  String title = 'Send later',
  IconData icon = Icons.schedule_send_outlined,
  String note = 'Sent by your server, even if LegacyChat is closed.',
}) => showDialog<DateTime>(
  context: context,
  builder: (context) => _SendLaterDialog(title, icon, note),
);

/// Preset times, computed from [now] (exposed for the self-check test).
List<(String, DateTime)> sendLaterPresets(DateTime now) {
  // Calendar arithmetic (not n×24h), so a DST change can't shift the day.
  DateTime day(int plus, int hour, [int minute = 0]) =>
      DateTime(now.year, now.month, now.day + plus, hour, minute);
  final evening = day(0, 20);
  // Days until the next [weekday], never today.
  int next(int weekday) {
    final days = (weekday - now.weekday) % 7;
    return days == 0 ? 7 : days;
  }

  return [
    ('in an hour', now.add(const Duration(hours: 1))),
    ('in two hours', now.add(const Duration(hours: 2))),
    if (now.isBefore(evening.subtract(const Duration(minutes: 30))))
      ('this evening', evening),
    ('tomorrow morning', day(1, 9)),
    ('tomorrow', day(1, now.hour, now.minute)),
    ('this weekend', day(next(DateTime.saturday), 9)),
    ('next monday', day(next(DateTime.monday), 9)),
    ('next week', day(7, now.hour, now.minute)),
    (
      'next month',
      DateTime(now.year, now.month + 1, now.day, now.hour, now.minute),
    ),
  ];
}

class _SendLaterDialog extends StatelessWidget {
  final String title, note;
  final IconData icon;
  const _SendLaterDialog(this.title, this.icon, this.note);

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
    final at = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (!at.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pick a time in the future')),
      );
      return;
    }
    Navigator.of(context).pop(at);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fmt = DateFormat('EEE M/d/yyyy h:mm a');
    return AlertDialog(
      title: Row(children: [Icon(icon), const SizedBox(width: 8), Text(title)]),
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
        Text(note, style: TextStyle(fontSize: 12, color: theme.hintColor)),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
