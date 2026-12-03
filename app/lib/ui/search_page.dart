// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';
import 'calendar_colors.dart';
import 'calendar_label.dart';
import 'long_wait.dart';

/// Finds events by title a year either side of now, and resolves to the
/// one chosen.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _query = TextEditingController();

  /// The query searched last, while its results show.
  String? _searched;
  var _searching = false;
  var _events = <CalendarEvent>[];
  var _failed = <String>[];

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _query.text.trim();
    if (query.isEmpty) return;
    final scope = AppScope.of(context);
    setState(() => _searching = true);
    final found = await scope.store.search(query, around: scope.nowUtc());
    if (!mounted) return;
    setState(() {
      _searching = false;
      _searched = query;
      _events = [
        for (final e in found.events)
          if (scope.settings.shows(e.accountId, e.calendarId)) e,
      ];
      _failed = found.failed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final store = AppScope.of(context).store;
    final searched = _searched;

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _query,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: l.searchHint,
            border: InputBorder.none,
          ),
          onSubmitted: (_) => _search(),
        ),
        actions: [
          IconButton(
            tooltip: l.search,
            icon: const Icon(Icons.search),
            onPressed: _search,
          ),
        ],
      ),
      body: ListView(
        children: [
          LongWait(
            waiting: _searching,
            notice: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(l.searching),
            ),
            child: const SizedBox.shrink(),
          ),
          if (_failed.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                l.searchFailed(_failed.map(accountLabel).join(', ')),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (searched != null && _events.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l.searchNone(searched)),
            ),
          for (final e in _events)
            ListTile(
              leading: CircleAvatar(
                radius: 6,
                backgroundColor: calendarColors(
                  context,
                  e.accountId,
                  e.calendarId,
                ).$1,
              ),
              title: Text(e.title),
              subtitle: Text(
                [
                  e.allDay
                      ? formatDate(e.startUtc, locale: context.timeLocale)
                      : formatCompact(e.startUtc, locale: context.timeLocale),
                  ?store.calendar(e.calendarId)?.name,
                ].join(' · '),
              ),
              onTap: () => Navigator.of(context).pop(e),
            ),
        ],
      ),
    );
  }
}
