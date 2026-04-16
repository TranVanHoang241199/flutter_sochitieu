import 'package:hive/hive.dart';

@HiveType(typeId: 0)
enum IncomeExpenseType {
  @HiveField(0)
  expense,
  @HiveField(1)
  income,
}

@HiveType(typeId: 1)
class IncomeExpense {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final double amount;

  @HiveField(2)
  final String? currency;

  @HiveField(3)
  final DateTime date;

  @HiveField(4)
  final String? description;

  @HiveField(5)
  final IncomeExpenseType type;

  @HiveField(6)
  final String? categoryId;

  @HiveField(7)
  final DateTime createdAt;

  @HiveField(8)
  final DateTime updatedAt;

  @HiveField(9)
  final bool isSynced;

  @HiveField(10)
  final String? userId;

  IncomeExpense({
    required this.id,
    required this.amount,
    this.currency = 'VND',
    required this.date,
    this.description,
    required this.type,
    this.categoryId,
    required this.createdAt,
    required this.updatedAt,
    this.isSynced = false,
    this.userId,
  });

  IncomeExpense copyWith({
    String? id,
    double? amount,
    String? currency,
    DateTime? date,
    String? description,
    IncomeExpenseType? type,
    String? categoryId,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isSynced,
    String? userId,
  }) {
    return IncomeExpense(
      id: id ?? this.id,
      amount: amount ?? this.amount,
      currency: currency ?? this.currency,
      date: date ?? this.date,
      description: description ?? this.description,
      type: type ?? this.type,
      categoryId: categoryId ?? this.categoryId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isSynced: isSynced ?? this.isSynced,
      userId: userId ?? this.userId,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'amount': amount,
      'currency': currency,
      'date': date.toIso8601String(),
      'description': description,
      'type': type.index,
      'categoryId': categoryId,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'isSynced': isSynced,
      'userId': userId,
    };
  }

  static IncomeExpenseType _parseType(dynamic value) {
    if (value is int) {
      // Backend format: 0=expense(chi), 1=income(thu), 2=expense(chi)
      if (value == 0) return IncomeExpenseType.expense;
      if (value == 1) return IncomeExpenseType.income;
      if (value == 2) return IncomeExpenseType.expense;
      // Fallback: treat as enum index (0=income, 1=expense)
      if (value >= 0 && value < IncomeExpenseType.values.length) {
        return IncomeExpenseType.values[value];
      }
    }
    if (value is String) {
      final lower = value.toLowerCase();
      if (lower.contains('income')) return IncomeExpenseType.income;
      if (lower.contains('expense')) return IncomeExpenseType.expense;
      final parsed = int.tryParse(value);
      if (parsed != null) {
        return _parseType(parsed);
      }
    }
    return IncomeExpenseType.expense;
  }

  factory IncomeExpense.fromJson(Map<String, dynamic> json) {
    final createdAtValue = json['createdAt'] ?? json['createdDate'];
    final updatedAtValue =
        json['updatedAt'] ?? json['modifiedDate'] ?? createdAtValue;

    DateTime parseDate(dynamic raw) {
      if (raw == null) return DateTime.now();
      if (raw is DateTime) return raw;
      try {
        return DateTime.parse(raw.toString());
      } catch (_) {
        return DateTime.now();
      }
    }

    return IncomeExpense(
      id: json['id']?.toString() ?? '',
      amount: (json['amount'] is num)
          ? (json['amount'] as num).toDouble()
          : double.tryParse(json['amount']?.toString() ?? '0') ?? 0.0,
      currency: json['currency'] ?? json['currencyCode'] ?? 'VND',
      date: parseDate(json['date'] ?? json['transactionDate']),
      description: json['description'] ?? json['note'],
      type: _parseType(json['type']),
      categoryId: json['categoryId'] ?? json['categoryID'] ?? '',
      createdAt: parseDate(createdAtValue),
      updatedAt: parseDate(updatedAtValue),
      isSynced: json['isSynced'] ?? json['is_synced'] ?? false,
      userId: json['userId'] ?? json['createdBy'] ?? '',
    );
  }

  @override
  String toString() {
    return 'IncomeExpense(id: $id, amount: $amount, type: $type, date: $date)';
  }
}

class IncomeExpenseHistoryGroup {
  final DateTime date;
  final List<IncomeExpense> items;

  IncomeExpenseHistoryGroup({required this.date, required this.items});

  factory IncomeExpenseHistoryGroup.fromJson(Map<String, dynamic> json) {
    final dateString = json['date'] ?? json['Date'];
    DateTime parsedDate;
    if (dateString is String) {
      parsedDate = DateTime.tryParse(dateString) ?? DateTime.now();
    } else if (dateString is DateTime) {
      parsedDate = dateString;
    } else {
      parsedDate = DateTime.now();
    }

    final dataItems = <IncomeExpense>[];
    if (json['items'] is List) {
      for (var item in json['items']) {
        if (item is Map<String, dynamic>) {
          dataItems.add(IncomeExpense.fromJson(item));
        } else if (item is Map) {
          dataItems.add(
            IncomeExpense.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    return IncomeExpenseHistoryGroup(date: parsedDate, items: dataItems);
  }

  @override
  String toString() =>
      'IncomeExpenseHistoryGroup(date: $date, items: ${items.length})';

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is IncomeExpenseHistoryGroup && other.date == date;
  }

  @override
  int get hashCode => date.hashCode ^ items.hashCode;
}

// Hive Adapters
class IncomeExpenseTypeAdapter extends TypeAdapter<IncomeExpenseType> {
  @override
  final int typeId = 0;

  @override
  IncomeExpenseType read(BinaryReader reader) {
    return IncomeExpenseType.values[reader.readByte()];
  }

  @override
  void write(BinaryWriter writer, IncomeExpenseType obj) {
    writer.writeByte(obj.index);
  }
}

class IncomeExpenseAdapter extends TypeAdapter<IncomeExpense> {
  @override
  final int typeId = 1;

  @override
  IncomeExpense read(BinaryReader reader) {
    return IncomeExpense(
      id: reader.readString(),
      amount: reader.readDouble(),
      currency: reader.readString(),
      date: DateTime.parse(reader.readString()),
      description: reader.readString(),
      type: IncomeExpenseType.values[reader.readByte()],
      categoryId: reader.readString(),
      createdAt: DateTime.parse(reader.readString()),
      updatedAt: DateTime.parse(reader.readString()),
      isSynced: reader.readBool(),
      userId: reader.readString(),
    );
  }

  @override
  void write(BinaryWriter writer, IncomeExpense obj) {
    writer.writeString(obj.id);
    writer.writeDouble(obj.amount);
    writer.writeString(obj.currency ?? '');
    writer.writeString(obj.date.toIso8601String());
    writer.writeString(obj.description ?? '');
    writer.writeByte(obj.type.index);
    writer.writeString(obj.categoryId ?? '');
    writer.writeString(obj.createdAt.toIso8601String());
    writer.writeString(obj.updatedAt.toIso8601String());
    writer.writeBool(obj.isSynced);
    writer.writeString(obj.userId ?? '');
  }
}
