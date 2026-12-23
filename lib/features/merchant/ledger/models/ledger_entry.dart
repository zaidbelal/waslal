import 'package:cloud_firestore/cloud_firestore.dart';
import 'ledger_item.dart';

class LedgerEntry {
  final String id;
  final String merchantId;
  final String creator;
  final String voidedBy;
  final String customerId;
  final String type; // 'debt' or 'payment'
  final double amount;
  final String notes;
  final List<LedgerItem> items;
  final double balanceAfter;
  final bool isVoided;
  final String voidReason;
  final DateTime? voidedAt;
  final DateTime? createdAt;

  const LedgerEntry({
    required this.id,
    required this.merchantId,
    this.creator = '',
    this.voidedBy = '',
    required this.customerId,
    required this.type,
    required this.amount,
    this.notes = '',
    this.items = const [],
    required this.balanceAfter,
    this.isVoided = false,
    this.voidedAt,
    this.voidReason = '',
    this.createdAt,
  });

  bool get isDebt => type == 'debt';
  bool get isPayment => type == 'payment';

  String get typeLabel => isDebt ? 'دين مشتريات' : 'سداد نقدي (كاش)';

  factory LedgerEntry.fromMap(String id, Map<String, dynamic> map) {
    DateTime? parseDate(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is String) return DateTime.tryParse(val);
      return null;
    }

    final rawItems = map['items'];
    List<LedgerItem> parsedItems = [];
    if (rawItems is List) {
      parsedItems = rawItems
          .whereType<Map>()
          .map((m) => LedgerItem.fromMap(Map<String, dynamic>.from(m)))
          .toList();
    }

    return LedgerEntry(
      id: id,
      merchantId: (map['merchant_id'] ?? '').toString(),
      creator: map['actor_id'] == null
          ? ''
          : map['actor_id'] == map['merchant_id']
              ? 'صاحب المتجر'
              : (map['actor_name'] ?? 'عامل').toString(),
      voidedBy: map['voided_by'] == null
          ? ''
          : map['voided_by'] == map['merchant_id']
              ? 'صاحب المتجر'
              : 'عامل',
      customerId: (map['customer_id'] ?? '').toString(),
      type: (map['type'] ?? 'debt').toString().toLowerCase(),
      amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      notes: (map['notes'] ?? '').toString(),
      items: parsedItems,
      balanceAfter: (map['balance_after'] as num?)?.toDouble() ?? 0.0,
      isVoided: map['is_voided'] == true,
      voidReason: (map['void_reason'] ?? '').toString(),
      voidedAt: parseDate(map['voided_at']),
      createdAt: parseDate(map['created_at']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'merchant_id': merchantId,
      'customer_id': customerId,
      'type': type,
      'amount': amount,
      'notes': notes,
      'items': items.map((i) => i.toMap()).toList(),
      'balance_after': balanceAfter,
      'is_voided': isVoided,
      if (voidReason.isNotEmpty) 'void_reason': voidReason,
      'voided_at': voidedAt != null ? Timestamp.fromDate(voidedAt!) : null,
      'created_at': createdAt != null ? Timestamp.fromDate(createdAt!) : null,
    };
  }
}
