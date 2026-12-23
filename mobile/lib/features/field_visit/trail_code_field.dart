import 'package:flutter/material.dart';

import '../../core/models/disposition_code.dart';
import '../../core/theme/app_theme.dart';

typedef TrailCodeGroups = List<MapEntry<String, List<DispositionCode>>>;

/// Dropdown of trail codes: tap to open a searchable list grouped by category.
class TrailCodeField extends StatelessWidget {
  final TrailCodeGroups groups;
  final DispositionCode? selected;
  final ValueChanged<String> onSelected;

  const TrailCodeField({super.key, required this.groups, required this.selected, required this.onSelected});

  Future<void> _open(BuildContext context) async {
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _TrailCodeSheet(groups: groups, selectedId: selected?.id),
    );
    if (id != null) onSelected(id);
  }

  @override
  Widget build(BuildContext context) {
    final code = selected;
    return InkWell(
      onTap: () => _open(context),
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Trail code',
          suffixIcon: const Icon(Icons.arrow_drop_down),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
        ),
        isEmpty: code == null,
        child: code == null
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${code.resultCode} — ${code.description}', style: AppType.labelLg),
                  if (code.remarkTemplate.isNotEmpty)
                    Text(code.remarkTemplate, style: AppType.labelSm.copyWith(letterSpacing: 0)),
                ],
              ),
      ),
    );
  }
}

/// Codes matching every word of [query] against code, description, category and
/// remark wording; empty groups are dropped.
TrailCodeGroups filterTrailCodes(TrailCodeGroups groups, String query) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  bool matches(String category, DispositionCode c) {
    final text = '$category ${c.resultCode} ${c.description} ${c.remarkTemplate}'.toLowerCase();
    return words.every(text.contains);
  }

  return [
    for (final g in groups)
      if (g.value.any((c) => matches(g.key, c)))
        MapEntry(g.key, g.value.where((c) => matches(g.key, c)).toList()),
  ];
}

class _TrailCodeSheet extends StatefulWidget {
  final TrailCodeGroups groups;
  final String? selectedId;
  const _TrailCodeSheet({required this.groups, required this.selectedId});

  @override
  State<_TrailCodeSheet> createState() => _TrailCodeSheetState();
}

class _TrailCodeSheetState extends State<_TrailCodeSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[
      for (final group in filterTrailCodes(widget.groups, _query)) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xs),
          child: Text(group.key, style: AppType.labelMd.copyWith(color: AppColors.textTertiary)),
        ),
        for (final c in group.value)
          ListTile(
            selected: c.id == widget.selectedId,
            title: Text('${c.resultCode} — ${c.description}'),
            subtitle: c.remarkTemplate.isEmpty ? null : Text(c.remarkTemplate),
            onTap: () => Navigator.pop(context, c.id),
          ),
      ],
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: TextField(
              decoration: const InputDecoration(hintText: 'Search trail codes', prefixIcon: Icon(Icons.search)),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? const Center(child: Text('No matching trail code'))
                : ListView(children: rows),
          ),
        ],
      ),
    );
  }
}
