/// A number or address an agent learned in the field, stored beside (never
/// over) the lender's own.
class CustomerContact {
  final String id;
  final String kind; // 'mobile' | 'address'
  final String value;
  final String addedBy;
  final String addedByName;

  const CustomerContact({
    required this.id,
    required this.kind,
    required this.value,
    required this.addedBy,
    required this.addedByName,
  });

  factory CustomerContact.fromJson(Map<String, dynamic> j) => CustomerContact(
        id: j['id'] as String,
        kind: j['kind'] as String,
        value: j['value'] as String,
        addedBy: (j['added_by'] as String?) ?? '',
        addedByName: (j['added_by_name'] as String?) ?? '',
      );
}

/// Mirrors the server's `normalizeContact`, so an offline entry that would be
/// rejected later is caught while the agent can still fix it. Null = invalid.
String? normalizeContact(String kind, String raw) {
  if (kind == 'address') {
    final address = raw.trim();
    return address.length < 5 || address.length > 500 ? null : address;
  }
  final digits = raw
      .replaceAll(RegExp(r'[\s\-()]'), '')
      .replaceFirst(RegExp(r'^(\+91|91(?=\d{10}$)|0(?=\d{10}$))'), '');
  return RegExp(r'^[6-9]\d{9}$').hasMatch(digits) ? digits : null;
}
