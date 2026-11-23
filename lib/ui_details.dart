import 'package:flutter/material.dart';
import 'design.dart';

void message(BuildContext context, Object text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$text')));
}

Future<void> showUiDetails(
  BuildContext context,
  String title,
  String content,
) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    scrollable: true,
    content: Text(content),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Done'),
      ),
    ],
  ),
);

class DetailNotice extends StatelessWidget {
  const DetailNotice({super.key, required this.label, required this.details});
  final String label, details;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.only(left: 16, right: 4),
    decoration: BoxDecoration(
      color: ReadingColors.raised,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        IconButton(
          tooltip: 'Details',
          onPressed: () => showUiDetails(context, 'Details', details),
          icon: const Icon(Icons.info_outline, size: 20),
        ),
      ],
    ),
  );
}
