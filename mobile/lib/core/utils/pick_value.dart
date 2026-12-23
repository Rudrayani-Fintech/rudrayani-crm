import 'package:flutter/material.dart';

/// Returns the only value outright; with several, asks which one. Null if the
/// sheet is dismissed or there is nothing to pick.
Future<String?> pickValue(BuildContext context, String title, List<String> values) async {
  if (values.length < 2) return values.isEmpty ? null : values.first;
  return showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(title: Text(title, style: Theme.of(ctx).textTheme.titleMedium)),
          for (final value in values)
            ListTile(title: Text(value), onTap: () => Navigator.pop(ctx, value)),
        ],
      ),
    ),
  );
}
