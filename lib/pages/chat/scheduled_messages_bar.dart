import 'package:fluffychat/utils/scheduled_messages.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: slim bar above the composer while this chat has scheduled
/// ("Send later") messages; tap to see or cancel them.
class ScheduledMessagesBar extends StatelessWidget {
  final Room room;
  const ScheduledMessagesBar(this.room, {super.key});

  static final _fmt = DateFormat('EEE M/d h:mm a');

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: room.client.onSync.stream.where(
      (s) =>
          s.rooms?.join?[room.id]?.accountData?.any(
            (e) => e.type == ScheduledMessages.accountDataType,
          ) ??
          false,
    ),
    builder: (context, _) {
      final items = room.scheduledMessages;
      if (items.isEmpty) return const SizedBox.shrink();
      final theme = Theme.of(context);
      return InkWell(
        onTap: () => _showList(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Icon(
                Icons.schedule_send_outlined,
                size: 16,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  items.length == 1
                      ? '1 scheduled message · ${_fmt.format(items.first.at)}'
                      : '${items.length} scheduled messages · next ${_fmt.format(items.first.at)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  void _showList(BuildContext context) => showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final items = room.scheduledMessages;
        return AlertDialog(
          title: const Text('Scheduled messages'),
          content: SizedBox(
            width: 460,
            child: items.isEmpty
                ? const Text('Nothing scheduled.')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final m in items)
                        ListTile(
                          title: Text(
                            m.body,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(_fmt.format(m.at)),
                          trailing: IconButton(
                            tooltip: 'Cancel',
                            icon: const Icon(
                              Icons.cancel_schedule_send_outlined,
                            ),
                            onPressed: () async {
                              await showFutureLoadingDialog(
                                context: context,
                                future: () => room.cancelScheduled(m),
                              );
                              setState(() {});
                            },
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    ),
  );
}
