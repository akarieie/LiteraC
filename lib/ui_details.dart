import 'package:flutter/material.dart';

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
  Widget build(BuildContext context) => Row(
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
  );
}
