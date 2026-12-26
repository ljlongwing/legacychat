import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_list/search_title.dart';
import 'package:material_ui/material_ui.dart';

/// LJ fork: the last searches, newest first. Kept on this device only: account
/// data would put them on the server unencrypted.
abstract class RecentSearches {
  static List<String> get all => AppSettings.recentSearches.value;

  static Future<void> add(String search) async {
    search = search.trim();
    if (search.isEmpty) return;
    await AppSettings.recentSearches.setItem(
      [search, ..._without(search)].take(8).toList(),
    );
  }

  static Future<void> remove(String search) =>
      AppSettings.recentSearches.setItem(_without(search));

  static Future<void> clear() => AppSettings.recentSearches.setItem([]);

  static List<String> _without(String search) =>
      all.where((s) => s.toLowerCase() != search.toLowerCase()).toList();
}

class RecentSearchesList extends StatefulWidget {
  final void Function(String search) onPick;

  const RecentSearchesList({required this.onPick, super.key});

  @override
  State<RecentSearchesList> createState() => _RecentSearchesListState();
}

class _RecentSearchesListState extends State<RecentSearchesList> {
  Future<void> _change(Future<void> change) async {
    await change;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final searches = RecentSearches.all;
    if (searches.isEmpty) return const SizedBox.shrink();
    // Part of the search box, or a click here unfocuses it and hides the list
    // before the click lands.
    return TextFieldTapRegion(
      child: Column(
        children: [
          SearchTitle(
            title: 'Recent searches',
            icon: const Icon(Icons.history),
            trailing: TextButton(
              onPressed: () => _change(RecentSearches.clear()),
              child: const Text('Clear all'),
            ),
          ),
          for (final search in searches)
            ListTile(
              dense: true,
              title: Text(search, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => widget.onPick(search),
              trailing: IconButton(
                tooltip: L10n.of(context).remove,
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => _change(RecentSearches.remove(search)),
              ),
            ),
        ],
      ),
    );
  }
}
