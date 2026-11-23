import 'package:flutter/material.dart';
import 'domain.dart';
import 'downloads_screen.dart';
import 'outbox_scope.dart';
import 'outbox_screen.dart';

class SavedWorkScreen extends StatelessWidget {
  const SavedWorkScreen({
    super.key,
    required this.repository,
    required this.user,
  });
  final ReadingRepository repository;
  final ReaderUser user;
  @override
  Widget build(BuildContext context) {
    final scrollTabs = MediaQuery.textScalerOf(context).scale(14) > 20;
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Saved work',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Your reading, kept on this device',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          TabBar(
            isScrollable: scrollTabs,
            tabAlignment: scrollTabs ? TabAlignment.start : TabAlignment.fill,
            tabs: const [
              Tab(text: 'Downloads'),
              Tab(text: 'Submissions'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                DownloadsScreen(
                  repository: repository,
                  user: user,
                  embedded: true,
                ),
                if (outboxFor(repository) != null)
                  OutboxScreen(
                    repository: repository,
                    outbox: outboxFor(repository)!,
                    embedded: true,
                  )
                else
                  const Center(
                    child: Text('Sign in again to open submissions.'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
