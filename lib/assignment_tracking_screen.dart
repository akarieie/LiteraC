import 'package:flutter/material.dart';

import 'domain.dart';

class AssignmentTrackingScreen extends StatefulWidget {
  const AssignmentTrackingScreen({
    super.key,
    required this.room,
    required this.repository,
  });

  final ClassRoom room;
  final ReadingRepository repository;

  @override
  State<AssignmentTrackingScreen> createState() =>
      _AssignmentTrackingScreenState();
}

class _AssignmentTrackingScreenState extends State<AssignmentTrackingScreen> {
  late Future<_ClassAssignments> _assignments = _load();
  String? _selectedMaterialId;

  Future<_ClassAssignments> _load() async {
    final repository = widget.repository;
    final originalRoom = widget.room;
    final tasks = await repository.tasks();
    final results = await repository.results(gradePending: false);
    final room =
        (await repository.classes())
            .where((room) => room.id == originalRoom.id)
            .firstOrNull ??
        originalRoom;
    final groups = <String, List<ReadingTask>>{};
    for (final task in tasks) {
      if (task.classId == room.id) {
        (groups[task.material.id] ??= []).add(task);
      }
    }
    final assignments = groups.values.toList()
      ..sort((a, b) {
        final first = a.first.material;
        final second = b.first.material;
        final byTitle = first.title.toLowerCase().compareTo(
          second.title.toLowerCase(),
        );
        return byTitle != 0 ? byTitle : first.id.compareTo(second.id);
      });
    for (final group in assignments) {
      group.sort((a, b) {
        final byName = room
            .studentName(a.studentId)
            .toLowerCase()
            .compareTo(room.studentName(b.studentId).toLowerCase());
        return byName != 0 ? byName : a.studentId.compareTo(b.studentId);
      });
    }
    return _ClassAssignments(room, assignments, {
      for (final result in results) (result.assignmentId, result.studentId),
    });
  }

  void _refresh() {
    final assignments = _load();
    setState(() {
      _assignments = assignments;
    });
  }

  List<DropdownMenuItem<String>> _assignmentOptions(
    List<List<ReadingTask>> assignments,
  ) {
    final counts = <String, int>{};
    final seen = <String, int>{};
    for (final group in assignments) {
      final title = group.first.material.title;
      counts[title] = (counts[title] ?? 0) + 1;
    }
    return assignments.map((group) {
      final material = group.first.material;
      final title = material.title;
      final number = seen.update(title, (n) => n + 1, ifAbsent: () => 1);
      return DropdownMenuItem(
        value: material.id,
        child: Text(
          counts[title] == 1 ? title : '$number. $title',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }).toList();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_ClassAssignments>(
    future: _assignments,
    builder: (context, snapshot) {
      final loading = snapshot.connectionState != ConnectionState.done;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Assignment tracking'),
          actions: [
            IconButton(
              tooltip: 'Refresh assignments',
              onPressed: loading ? null : _refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : _content(snapshot.data),
        ),
      );
    },
  );

  Widget _content(_ClassAssignments? data) {
    final text = Theme.of(context).textTheme;
    final room = data?.room ?? widget.room;
    final assignments = data?.assignments ?? const <List<ReadingTask>>[];
    final selected =
        assignments
            .where((group) => group.first.material.id == _selectedMaterialId)
            .firstOrNull ??
        assignments.firstOrNull;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        Text(room.name, style: text.headlineSmall),
        const SizedBox(height: 16),
        if (data == null) ...[
          const Text('Could not load assignments. Check your connection.'),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _refresh,
              child: const Text('Try again'),
            ),
          ),
        ] else if (selected == null)
          const Text('No reading has been assigned to this class yet.')
        else ...[
          Text('Assignment', style: text.titleMedium),
          DropdownButton<String>(
            value: selected.first.material.id,
            isExpanded: true,
            items: _assignmentOptions(assignments),
            onChanged: (id) => setState(() => _selectedMaterialId = id),
          ),
          const SizedBox(height: 16),
          Text('Assigned students', style: text.titleMedium),
          for (final task in selected)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(room.studentName(task.studentId)),
              subtitle: Text(
                data.graded.contains((task.id, task.studentId))
                    ? 'Graded'
                    : task.submitted
                    ? 'Awaiting grading'
                    : 'Not submitted',
              ),
            ),
        ],
      ],
    );
  }
}

class _ClassAssignments {
  const _ClassAssignments(this.room, this.assignments, this.graded);

  final ClassRoom room;
  final List<List<ReadingTask>> assignments;
  final Set<(String, String)> graded;
}
