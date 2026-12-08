import 'utils/format.dart';

typedef Json = Map<String, dynamic>;

/// Another user as the current user sees them: their personal alias wins.
class Person {
  const Person({required this.id, required this.displayName, required this.name, this.alias, this.avatarUrl});

  final int id;
  final String displayName;
  final String name;
  final String? alias;
  final String? avatarUrl;

  String get initial => displayName.isEmpty ? '?' : String.fromCharCode(displayName.runes.first).toUpperCase();

  static Person? maybe(Object? json) => json == null ? null : Person.fromJson(json as Json);

  factory Person.fromJson(Json j) => Person(
        id: j['id'] as int,
        displayName: j['display_name'] as String,
        name: j['name'] as String,
        alias: j['alias'] as String?,
        avatarUrl: j['avatar_url'] as String?,
      );
}

class Me {
  const Me({
    required this.id,
    required this.phone,
    required this.name,
    required this.theme,
    required this.isPlatformAdmin,
    this.email,
    this.avatarUrl,
  });

  final int id;
  final String phone;
  final String name;
  final String? email;
  final String? avatarUrl;
  final String theme;
  final bool isPlatformAdmin;

  factory Me.fromJson(Json j) => Me(
        id: j['id'] as int,
        phone: j['phone'] as String,
        name: j['name'] as String,
        email: j['email'] as String?,
        avatarUrl: j['avatar_url'] as String?,
        theme: j['theme'] as String? ?? 'system',
        isPlatformAdmin: j['is_platform_admin'] as bool? ?? false,
      );
}

class Circle {
  const Circle({
    required this.id,
    required this.name,
    required this.currency,
    required this.role,
    required this.canViewReports,
    required this.canManageRequests,
    required this.membersCount,
  });

  final int id;
  final String name;
  final String currency;
  final String role;
  final bool canViewReports;
  final bool canManageRequests;
  final int membersCount;

  bool get isOwner => role == 'owner';

  factory Circle.fromJson(Json j) => Circle(
        id: j['id'] as int,
        name: j['name'] as String,
        currency: j['currency'] as String,
        role: j['role'] as String,
        canViewReports: j['can_view_reports'] as bool,
        canManageRequests: j['can_manage_requests'] as bool,
        membersCount: j['members_count'] as int,
      );
}

class Member {
  const Member({
    required this.user,
    required this.role,
    required this.canViewReports,
    required this.isBlocked,
    this.blockedUntil,
    this.blockedReason,
  });

  final Person user;
  final String role;
  final bool canViewReports;
  final bool isBlocked;
  final DateTime? blockedUntil;
  final String? blockedReason;

  factory Member.fromJson(Json j) => Member(
        user: Person.fromJson(j['user'] as Json),
        role: j['role'] as String,
        canViewReports: j['can_view_reports'] as bool,
        isBlocked: j['is_blocked'] as bool,
        blockedUntil: parseDate(j['blocked_until']),
        blockedReason: j['blocked_reason'] as String?,
      );
}

class Invite {
  const Invite({
    required this.id,
    required this.code,
    required this.link,
    required this.expiresAt,
    this.maxUses,
    required this.usesCount,
    required this.createdById,
  });

  final int id;
  final String code;
  final String link;
  final DateTime expiresAt;
  final int? maxUses;
  final int usesCount;
  final int createdById;

  factory Invite.fromJson(Json j) => Invite(
        id: j['id'] as int,
        code: j['code'] as String,
        link: j['link'] as String,
        expiresAt: parseDate(j['expires_at'])!,
        maxUses: j['max_uses'] as int?,
        usesCount: j['uses_count'] as int,
        createdById: (j['created_by'] as Json)['id'] as int,
      );
}

class JoinRequest {
  const JoinRequest({
    required this.id,
    required this.circleId,
    required this.circleName,
    required this.user,
    required this.status,
    required this.createdAt,
  });

  final int id;
  final int circleId;
  final String circleName;
  final Person user;
  final String status;
  final DateTime createdAt;

  factory JoinRequest.fromJson(Json j) => JoinRequest(
        id: j['id'] as int,
        circleId: j['circle_id'] as int,
        circleName: j['circle_name'] as String,
        user: Person.fromJson(j['user'] as Json),
        status: j['status'] as String,
        createdAt: parseDate(j['created_at'])!,
      );
}

class Category {
  const Category({required this.id, required this.name, required this.itemType, this.color, this.icon, required this.isGlobal});

  final int id;
  final String name;
  final String itemType;
  final String? color;
  final String? icon;
  final bool isGlobal;

  static Category? maybe(Object? json) => json == null ? null : Category.fromJson(json as Json);

  factory Category.fromJson(Json j) => Category(
        id: j['id'] as int,
        name: j['name'] as String,
        itemType: j['item_type'] as String,
        color: j['color'] as String?,
        icon: j['icon'] as String?,
        isGlobal: j['is_global'] as bool? ?? true,
      );
}

class Item {
  const Item({
    required this.id,
    required this.title,
    required this.itemType,
    required this.isUrgent,
    required this.source,
    required this.status,
    required this.carryOverCount,
    required this.canEdit,
    required this.createdAt,
    this.quantity,
    this.unit,
    this.category,
    this.note,
    this.price,
    this.unitPrice,
    this.preferredPlace,
    this.createdBy,
    this.assignee,
  });

  final int id;
  final String title;
  final String itemType;
  final String? quantity;
  final String? unit;
  final Category? category;
  final String? note;
  final bool isUrgent;
  final String? price;

  /// Set when the price was entered per unit; [price] is then quantity × unitPrice.
  final String? unitPrice;
  final String? preferredPlace;
  final String source;
  final String status;
  final Person? createdBy;
  final Person? assignee;
  final int carryOverCount;
  final bool canEdit;
  final DateTime createdAt;

  bool get isService => itemType == 'service';
  bool get isPersonal => source == 'personal';

  /// «2 × 12,50» when the price was entered per unit and there is more than one unit.
  String? get priceBreakdown {
    if (unitPrice == null) return null;
    final q = parseMoney(quantity) ?? 1;
    if (q == 1) return null;
    return '${formatQuantity(quantity)} × ${formatMoney(unitPrice, compact: true)}';
  }

  String get amountText {
    final q = formatQuantity(quantity);
    if (q.isEmpty) return unit ?? '';
    return unit == null || unit!.isEmpty ? '$q шт' : '$q $unit';
  }

  factory Item.fromJson(Json j) => Item(
        id: j['id'] as int,
        title: j['title'] as String,
        itemType: j['item_type'] as String,
        quantity: j['quantity']?.toString(),
        unit: j['unit'] as String?,
        category: Category.maybe(j['category']),
        note: j['note'] as String?,
        isUrgent: j['is_urgent'] as bool,
        price: j['price'] as String?,
        unitPrice: j['unit_price'] as String?,
        preferredPlace: j['preferred_place'] as String?,
        source: j['source'] as String,
        status: j['status'] as String,
        createdBy: Person.maybe(j['created_by']),
        assignee: Person.maybe(j['assignee']),
        carryOverCount: j['carry_over_count'] as int,
        canEdit: j['can_edit'] as bool,
        createdAt: parseDate(j['created_at'])!,
      );
}

class ExpenseLine {
  const ExpenseLine({required this.itemId, required this.title, required this.source, this.amount});

  final int itemId;
  final String title;
  final String source;
  final String? amount;

  factory ExpenseLine.fromJson(Json j) => ExpenseLine(
        itemId: j['item_id'] as int,
        title: j['title'] as String,
        source: j['source'] as String,
        amount: j['amount'] as String?,
      );
}

class Expense {
  const Expense({
    required this.id,
    required this.amount,
    required this.currency,
    required this.spentAt,
    required this.hasReceipt,
    required this.lines,
    this.title,
    this.place,
    this.category,
    this.paidBy,
    this.note,
  });

  final int id;
  final String amount;
  final String currency;
  final String? title;
  final String? place;
  final Category? category;
  final Person? paidBy;
  final DateTime spentAt;
  final String? note;
  final bool hasReceipt;
  final List<ExpenseLine> lines;

  String get label {
    if (title != null && title!.isNotEmpty) return title!;
    if (lines.isNotEmpty) return lines.map((l) => l.title).take(3).join(', ');
    return category?.name ?? 'Расход';
  }

  factory Expense.fromJson(Json j) => Expense(
        id: j['id'] as int,
        amount: j['amount'] as String,
        currency: j['currency'] as String,
        title: j['title'] as String?,
        place: j['place'] as String?,
        category: Category.maybe(j['category']),
        paidBy: Person.maybe(j['paid_by']),
        spentAt: parseDate(j['spent_at'])!,
        note: j['note'] as String?,
        hasReceipt: j['has_receipt'] as bool,
        lines: [for (final l in j['lines'] as List) ExpenseLine.fromJson(l as Json)],
      );
}

class Total {
  const Total({required this.label, required this.total, required this.count, this.color, this.person});

  final String label;
  final String total;
  final int count;
  final String? color;
  final Person? person;
}

class ReportSummary {
  const ReportSummary({
    required this.currency,
    required this.total,
    required this.count,
    required this.product,
    required this.service,
    required this.unspecified,
    required this.byCategory,
    required this.byMember,
    required this.byPlace,
  });

  final String currency;
  final String total;
  final int count;
  final String product;
  final String service;
  final String unspecified;
  final List<Total> byCategory;
  final List<Total> byMember;
  final List<Total> byPlace;

  factory ReportSummary.fromJson(Json j) {
    final type = j['by_type'] as Json;
    return ReportSummary(
      currency: j['currency'] as String,
      total: j['total'] as String,
      count: j['count'] as int,
      product: type['product'] as String,
      service: type['service'] as String,
      unspecified: type['unspecified'] as String,
      byCategory: [
        for (final c in (j['by_category'] as List).cast<Json>())
          Total(label: c['name'] as String, total: c['total'] as String, count: c['count'] as int, color: c['color'] as String?),
      ],
      byMember: [
        for (final m in (j['by_member'] as List).cast<Json>())
          Total(
            label: Person.maybe(m['user'])?.displayName ?? 'Участник',
            total: m['total'] as String,
            count: m['count'] as int,
            person: Person.maybe(m['user']),
          ),
      ],
      byPlace: [
        for (final p in (j['by_place'] as List).cast<Json>())
          Total(label: p['place'] as String, total: p['total'] as String, count: p['count'] as int),
      ],
    );
  }
}
