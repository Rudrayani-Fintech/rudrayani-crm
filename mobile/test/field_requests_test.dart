import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rudrayani_mobile/core/data/account_repository.dart';
import 'package:rudrayani_mobile/core/models/account.dart';
import 'package:rudrayani_mobile/core/models/customer_contact.dart';
import 'package:rudrayani_mobile/core/models/disposition_code.dart';
import 'package:rudrayani_mobile/core/offline/worklist_filter_store.dart';
import 'package:rudrayani_mobile/core/ui/amounts_strip.dart';
import 'package:rudrayani_mobile/features/field_visit/trail_code_field.dart';
import 'package:rudrayani_mobile/features/today/today_screen.dart';

const _base = <String, dynamic>{
  'id': '1',
  'loan_number': 'L1',
  'customer_name': 'A',
  'mobile_number': '9000000001',
  'company_name': 'TVS',
};

DispositionCode _code(String id, String result, String template) => DispositionCode.fromJson({
      'id': id,
      'action_code': 'FV',
      'result_code': result,
      'description': 'd',
      'remark_template': template,
    });

void main() {
  test('account reads tos and lists the newest added number first', () {
    final account = Account.fromJson({
      ..._base,
      'tos': '192396',
      'contacts': [
        {'id': 'c1', 'kind': 'mobile', 'value': '9876543210'},
        {'id': 'c2', 'kind': 'address', 'value': '12 MG Road'},
      ],
    });
    expect(account.tos, 192396);
    expect(account.phones, ['9876543210', '9000000001']);
    expect(account.addresses, ['12 MG Road']);
    expect(account.copyWith(workedToday: true).contacts, account.contacts);
  });

  test('data cached before this release still parses', () {
    final account = Account.fromJson(_base);
    expect(account.tos, isNull);
    expect(account.contacts, isEmpty);
    expect(account.phones, ['9000000001']);
  });

  test('normalizeContact matches the server', () {
    expect(normalizeContact('mobile', '+91 98765 43210'), '9876543210');
    expect(normalizeContact('mobile', '12345'), isNull);
    expect(normalizeContact('address', '  x '), isNull);
  });

  test('a company selection gets its own offline cache key', () {
    expect(
      accountWorklistCacheKey('personal', const WorklistFilterSelection(companies: ['a'])),
      isNot(accountWorklistCacheKey('personal', const WorklistFilterSelection())),
    );
  });

  test('trail code search matches remark wording', () {
    final groups = [MapEntry('CALL BACK', [_code('1', 'CB', 'busy in office'), _code('2', 'CB', 'driving')])];
    expect(filterTrailCodes(groups, 'driving').single.value.single.id, '2');
    expect(filterTrailCodes(groups, 'zzz'), isEmpty);
  });

  testWidgets('amounts strip shows all three, dash when missing, without overflow', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SizedBox(width: 280, child: AmountsStrip(emi: 4727, pos: 96198000, tos: null))),
    ));
    expect(find.text('EMI'), findsOneWidget);
    expect(find.text('POS'), findsOneWidget);
    expect(find.text('TOS'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('company and branch dropdowns each apply their own selection', (tester) async {
    var filters = const WorklistFilterSelection();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => WorklistFilterPills(
            companies: const [(id: 'c1', name: 'TVS'), (id: 'c2', name: 'Bajaj')],
            branches: const ['Pune'],
            buckets: const [],
            filters: filters,
            total: 2,
            onChanged: (next) => setState(() => filters = next),
          ),
        ),
      ),
    ));

    Future<void> pick(String menu, String option) async {
      await tester.tap(find.text(menu));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option));
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
    }

    await pick('Company', 'TVS');
    await pick('Branch', 'Pune');
    expect(filters.companies, ['c1']);
    expect(filters.branches, ['Pune']);
    expect(find.text('Company (1)'), findsOneWidget);
  });
}
