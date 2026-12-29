import 'utils/format.dart';
import 'utils/grammar.dart';

typedef Json = Map<String, dynamic>;

/// Another user as the current user sees them: their personal alias wins.
class Person {
  const Person({required this.id, required this.displayName, required this.name, this.alias, this.avatarUrl, this.gender});

  final int id;
  final String displayName;
  final String name;
  final String? alias;
  final String? avatarUrl;

  /// 'male', 'female' or null (not set, or an older server).
  final String? gender;

  /// The server names the viewer «Вы».
  bool get isMe => displayName == 'Вы';

  /// [verb] in the masculine past («взял») agreeing with this person:
  /// «взял» / «взяла» / «взял(а)», and «взяли» for «Вы».
  String past(String verb) => isMe ? '${verb}и' : pastVerb(verb, gender);

  String get initial => displayName.isEmpty ? '?' : String.fromCharCode(displayName.runes.first).toUpperCase();

  static Person? maybe(Object? json) => json == null ? null : Person.fromJson(json as Json);

  factory Person.fromJson(Json j) => Person(
        id: j['id'] as int,
        displayName: j['display_name'] as String,
        name: j['name'] as String,
        alias: j['alias'] as String?,
        avatarUrl: j['avatar_url'] as String?,
        gender: j['gender'] as String?,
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
    this.createdAt,
    this.gender,
  });

  final int id;
  final String phone;
  final String name;

  /// 'male', 'female' or null («Не указан»).
  final String? gender;
  final String? email;
  final String? avatarUrl;
  final String theme;
  final bool isPlatformAdmin;

  /// When the account was made (for banners meant for new users).
  final DateTime? createdAt;

  factory Me.fromJson(Json j) => Me(
        id: j['id'] as int,
        phone: j['phone'] as String,
        name: j['name'] as String,
        email: j['email'] as String?,
        avatarUrl: j['avatar_url'] as String?,
        theme: j['theme'] as String? ?? 'system',
        isPlatformAdmin: j['is_platform_admin'] as bool? ?? false,
        createdAt: parseDate(j['created_at']),
        gender: j['gender'] as String?,
      );

  /// [verb] in the masculine past («купил») agreeing with my gender: «купил» / «купила» / «купил(а)».
  String past(String verb) => pastVerb(verb, gender);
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
    this.monthlyBudget,
    this.trackBalances = false,
    this.kind = 'family',
    this.newCount = 0,
  });

  /// Items others added to «Нужно купить» since I last looked at the list.
  final int newCount;

  /// 'personal' — «Моё»: только свои расходы, без участников и списков.
  final String kind;
  bool get isPersonal => kind == 'personal';

  final int id;
  final String name;
  final String currency;
  final String role;
  final bool canViewReports;
  final bool canManageRequests;
  final int membersCount;
  final String? monthlyBudget;

  /// «Кто кому должен» is turned on for this circle.
  final bool trackBalances;

  bool get isOwner => role == 'owner';

  factory Circle.fromJson(Json j) => Circle(
        id: j['id'] as int,
        name: j['name'] as String,
        currency: j['currency'] as String,
        role: j['role'] as String,
        canViewReports: j['can_view_reports'] as bool,
        canManageRequests: j['can_manage_requests'] as bool,
        membersCount: j['members_count'] as int,
        monthlyBudget: j['monthly_budget'] as String?,
        trackBalances: j['track_balances'] as bool? ?? false,
        kind: j['kind'] as String? ?? 'family',
        newCount: j['new_count'] as int? ?? 0,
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
  const Category({
    required this.id,
    required this.name,
    required this.itemType,
    this.color,
    this.icon,
    required this.isGlobal,
    this.monthlyLimit,
  });

  final String? monthlyLimit;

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
        monthlyLimit: j['monthly_limit'] as String?,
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
    this.isNew = false,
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

  /// Someone else added it after I last looked at the shared list («новая для вас»).
  final bool isNew;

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
        isNew: j['is_new'] as bool? ?? false,
      );
}

/// Totals of a circle's shared list (the list itself loads page by page).
class ItemsSummary {
  const ItemsSummary({required this.open, required this.urgent, required this.openSum, required this.taken, required this.addedToday});

  final int open;
  final int urgent;
  final String openSum;
  final int taken;
  final int addedToday;

  factory ItemsSummary.fromJson(Json j) => ItemsSummary(
        open: j['open'] as int,
        urgent: j['urgent'] as int,
        openSum: j['open_sum'] as String,
        taken: j['taken'] as int,
        addedToday: j['added_today'] as int,
      );
}

class ExpenseLine {
  const ExpenseLine({
    required this.itemId,
    required this.title,
    required this.source,
    this.amount,
    this.itemType = 'product',
    this.quantity,
    this.unit,
    this.unitPrice,
    this.category,
    this.shared = true,
  });

  final int itemId;
  final String title;
  final String source;
  final String? amount;
  final String itemType;
  final String? quantity;
  final String? unit;
  final String? unitPrice;
  final Category? category;
  final bool shared;

  /// «1,5 кг × 90» / «1,5 кг» / null.
  String? get amountText => quantityText(quantity, unit, unitPrice);

  factory ExpenseLine.fromJson(Json j) => ExpenseLine(
        itemId: j['item_id'] as int,
        title: j['title'] as String,
        source: j['source'] as String,
        amount: j['amount'] as String?,
        itemType: j['item_type'] as String? ?? 'product',
        quantity: j['quantity']?.toString(),
        unit: j['unit'] as String?,
        unitPrice: j['unit_price'] as String?,
        category: Category.maybe(j['category']),
        shared: j['shared'] as bool? ?? true,
      );
}

/// «1,5 кг × 90» when a price per unit is known, «1,5 кг» when only the quantity, null when neither.
String? quantityText(String? quantity, String? unit, String? unitPrice) {
  final q = formatQuantity(quantity);
  final u = unit == null || unit.trim().isEmpty ? 'шт' : unit.trim();
  if (q.isEmpty) return unitPrice == null ? null : '${formatMoney(unitPrice, compact: true)} за 1 $u';
  return unitPrice == null ? '$q $u' : '$q $u × ${formatMoney(unitPrice, compact: true)}';
}

/// One line of «Что купили»: a bought item, an expense without items or the rest of a receipt.
class PurchaseRow {
  const PurchaseRow({
    required this.kind,
    required this.expenseId,
    required this.title,
    required this.spentAt,
    required this.shared,
    this.itemId,
    this.itemType,
    this.source,
    this.quantity,
    this.unit,
    this.unitPrice,
    this.amount,
    this.category,
    this.paidBy,
    this.place,
  });

  /// item / expense / rest
  final String kind;
  final int expenseId;
  final int? itemId;
  final String title;
  final String? itemType;
  final String? source;
  final String? quantity;
  final String? unit;
  final String? unitPrice;

  /// null: no price on this item (it is inside the receipt's rest).
  final String? amount;
  final Category? category;
  final Person? paidBy;
  final DateTime spentAt;
  final String? place;
  final bool shared;

  bool get isRest => kind == 'rest';
  String? get amountText => quantityText(quantity, unit, unitPrice);

  factory PurchaseRow.fromJson(Json j) => PurchaseRow(
        kind: j['kind'] as String,
        expenseId: j['expense_id'] as int,
        itemId: j['item_id'] as int?,
        title: j['title'] as String,
        itemType: j['item_type'] as String?,
        source: j['source'] as String?,
        quantity: j['quantity']?.toString(),
        unit: j['unit'] as String?,
        unitPrice: j['unit_price'] as String?,
        amount: j['amount'] as String?,
        category: Category.maybe(j['category']),
        paidBy: Person.maybe(j['paid_by']),
        spentAt: parseDate(j['spent_at'])!,
        place: j['place'] as String?,
        shared: j['shared'] as bool? ?? true,
      );
}

class Purchases {
  const Purchases({
    required this.currency,
    required this.total,
    required this.count,
    required this.unpriced,
    required this.truncated,
    required this.items,
    this.nextOffset,
  });

  /// Where the next page starts; null — this is the last one.
  final int? nextOffset;
  final String currency;
  final String total;
  final int count;
  final int unpriced;
  final bool truncated;
  final List<PurchaseRow> items;

  factory Purchases.fromJson(Json j) => Purchases(
        currency: j['currency'] as String,
        total: j['total'] as String,
        count: j['count'] as int,
        unpriced: j['unpriced'] as int,
        truncated: j['truncated'] as bool? ?? false,
        items: [for (final r in (j['items'] as List).cast<Json>()) PurchaseRow.fromJson(r)],
        nextOffset: j['next_offset'] as int?,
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
    this.circleId,
  });

  final int id;

  /// The circle the expense is in (older servers don't send it).
  final int? circleId;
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
        circleId: j['circle_id'] as int?,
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
  const Total({required this.label, required this.total, required this.count, this.color, this.person, this.id});

  /// The category's id (null — «Без категории») in «По категориям».
  final int? id;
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
          Total(
            id: c['category_id'] as int?,
            label: c['name'] as String,
            total: c['total'] as String,
            count: c['count'] as int,
            color: c['color'] as String?,
          ),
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

/// «Часто покупаете».
class Suggestion {
  const Suggestion({
    required this.title,
    required this.itemType,
    required this.times,
    required this.inList,
    this.quantity,
    this.unit,
    this.categoryId,
    this.price,
    this.unitPrice,
    this.preferredPlace,
  });

  final String title;
  final String itemType;
  final String? quantity;
  final String? unit;
  final int? categoryId;
  final String? price;
  final String? unitPrice;
  final String? preferredPlace;
  final int times;
  final bool inList;

  factory Suggestion.fromJson(Json j) => Suggestion(
        title: j['title'] as String,
        itemType: j['item_type'] as String,
        quantity: j['quantity']?.toString(),
        unit: j['unit'] as String?,
        categoryId: j['category_id'] as int?,
        price: j['price'] as String?,
        unitPrice: j['unit_price'] as String?,
        preferredPlace: j['preferred_place'] as String?,
        times: j['times'] as int,
        inList: j['in_list'] as bool,
      );
}

class RecurringRule {
  const RecurringRule({
    required this.id,
    required this.title,
    required this.itemType,
    required this.personal,
    required this.period,
    required this.everyN,
    required this.nextRunOn,
    required this.isActive,
    required this.canEdit,
    this.quantity,
    this.unit,
    this.category,
    this.price,
    this.unitPrice,
    this.createdBy,
  });

  final int id;
  final String title;
  final String itemType;
  final String? quantity;
  final String? unit;
  final Category? category;
  final String? price;
  final String? unitPrice;
  final bool personal;
  final String period;
  final int everyN;
  final DateTime nextRunOn;
  final bool isActive;
  final Person? createdBy;
  final bool canEdit;

  String get periodText => periodLabel(period, everyN);

  factory RecurringRule.fromJson(Json j) => RecurringRule(
        id: j['id'] as int,
        title: j['title'] as String,
        itemType: j['item_type'] as String,
        quantity: j['quantity']?.toString(),
        unit: j['unit'] as String?,
        category: Category.maybe(j['category']),
        price: j['price'] as String?,
        unitPrice: j['unit_price'] as String?,
        personal: j['personal'] as bool,
        period: j['period'] as String,
        everyN: j['every_n'] as int,
        nextRunOn: DateTime.parse(j['next_run_on'] as String),
        isActive: j['is_active'] as bool,
        createdBy: Person.maybe(j['created_by']),
        canEdit: j['can_edit'] as bool,
      );
}

/// «каждый день», «каждые 2 недели», «каждый месяц».
String periodLabel(String period, int n) {
  if (n == 1) {
    return switch (period) { 'day' => 'каждый день', 'week' => 'каждую неделю', _ => 'каждый месяц' };
  }
  final word = switch (period) {
    'day' => plural(n, 'день', 'дня', 'дней'),
    'week' => plural(n, 'неделю', 'недели', 'недель'),
    _ => plural(n, 'месяц', 'месяца', 'месяцев'),
  };
  return '${plural(n, 'каждый', 'каждые', 'каждые')} $n $word';
}

class Budget {
  const Budget({required this.spent, required this.currency, this.budget});

  final String? budget;
  final String spent;
  final String currency;

  double get spentValue => parseMoney(spent) ?? 0;
  double? get budgetValue => parseMoney(budget);

  factory Budget.fromJson(Json j) =>
      Budget(budget: j['budget'] as String?, spent: j['spent'] as String, currency: j['currency'] as String);
}

class Transfer {
  const Transfer(this.from, this.to, this.amount);

  final Person? from;
  final Person? to;
  final String amount;
}

class Settlement {
  const Settlement({required this.id, required this.amount, required this.createdAt, required this.canDelete, this.from, this.to, this.note});

  final int id;
  final Person? from;
  final Person? to;
  final String amount;
  final String? note;
  final DateTime createdAt;
  final bool canDelete;

  factory Settlement.fromJson(Json j) => Settlement(
        id: j['id'] as int,
        from: Person.maybe(j['from_user']),
        to: Person.maybe(j['to_user']),
        amount: j['amount'] as String,
        note: j['note'] as String?,
        createdAt: parseDate(j['created_at'])!,
        canDelete: j['can_delete'] as bool,
      );
}

class Balances {
  const Balances({required this.enabled, required this.currency, required this.balances, required this.transfers, required this.settlements});

  final bool enabled;
  final String currency;
  final List<(Person?, String)> balances;
  final List<Transfer> transfers;
  final List<Settlement> settlements;

  factory Balances.fromJson(Json j) => Balances(
        enabled: j['enabled'] as bool,
        currency: j['currency'] as String,
        balances: [for (final b in j['balances'] as List) (Person.maybe((b as Json)['user']), b['amount'] as String)],
        transfers: [
          for (final t in j['transfers'] as List)
            Transfer(Person.maybe((t as Json)['from_user']), Person.maybe(t['to_user']), t['amount'] as String),
        ],
        settlements: [for (final s in j['settlements'] as List) Settlement.fromJson(s as Json)],
      );
}

/// One-tap expense: «Обед · 25».
class QuickButton {
  const QuickButton({required this.id, required this.title, required this.amount, this.categoryId});

  final int id;
  final String title;
  final String amount;
  final int? categoryId;

  factory QuickButton.fromJson(Json j) => QuickButton(
        id: j['id'] as int,
        title: j['title'] as String,
        amount: j['amount'] as String,
        categoryId: j['category_id'] as int?,
      );
}

class SpendingCategory {
  const SpendingCategory({required this.name, required this.spent, this.categoryId, this.icon, this.color, this.limit});

  final int? categoryId;
  final String name;
  final String? icon;
  final String? color;
  final String spent;
  final String? limit;

  factory SpendingCategory.fromJson(Json j) => SpendingCategory(
        categoryId: j['category_id'] as int?,
        name: j['name'] as String,
        icon: j['icon'] as String?,
        color: j['color'] as String?,
        spent: j['spent'] as String,
        limit: j['limit'] as String?,
      );
}

/// «Всё моё» за месяц: личное + моя часть в семейных кругах.
class Spending {
  const Spending({
    required this.currency,
    required this.month,
    required this.total,
    required this.own,
    required this.familyShare,
    required this.prevTotal,
    required this.categories,
    required this.family,
    required this.days,
  });

  final String currency;
  final String month;
  final String total;
  final String own;
  final String familyShare;
  final String prevTotal;
  final List<SpendingCategory> categories;
  /// circle id, name, my part, mode: 'share' (split on) or 'paid' (what I paid).
  final List<(int, String, String, String)> family;
  final Map<DateTime, double> days;

  factory Spending.fromJson(Json j) => Spending(
        currency: j['currency'] as String,
        month: j['month'] as String,
        total: j['total'] as String,
        own: j['own'] as String,
        familyShare: j['family_share'] as String,
        prevTotal: j['prev_total'] as String,
        categories: [for (final c in j['categories'] as List) SpendingCategory.fromJson(c as Json)],
        family: [
          for (final f in j['family'] as List)
            ((f as Json)['circle_id'] as int, f['name'] as String, f['share'] as String, f['mode'] as String? ?? 'share'),
        ],
        days: {
          for (final d in j['days'] as List)
            DateTime.parse((d as Json)['day'] as String): parseMoney(d['amount']) ?? 0,
        },
      );
}

/// «Моё»: where money came from — Зарплата, Подарок, Долг, Другое or the user's own.
class IncomeSource {
  const IncomeSource({required this.id, required this.name, this.icon});

  final int id;
  final String name;
  final String? icon;

  static IncomeSource? maybe(Object? json) => json == null ? null : IncomeSource.fromJson(json as Json);

  factory IncomeSource.fromJson(Json j) => IncomeSource(id: j['id'] as int, name: j['name'] as String, icon: j['icon'] as String?);
}

/// «Моё»: money that came in.
class Income {
  const Income({required this.id, required this.amount, required this.currency, required this.receivedAt, this.title, this.source, this.note});

  final int id;
  final String amount;
  final String currency;
  final String? title;
  final IncomeSource? source;
  final DateTime receivedAt;
  final String? note;

  String get label => (title != null && title!.isNotEmpty) ? title! : (source?.name ?? 'Приход');

  factory Income.fromJson(Json j) => Income(
        id: j['id'] as int,
        amount: j['amount'] as String,
        currency: j['currency'] as String,
        title: j['title'] as String?,
        source: IncomeSource.maybe(j['source']),
        receivedAt: parseDate(j['received_at'])!,
        note: j['note'] as String?,
      );
}

/// «Моё»: what is left (all incomes minus expenses since the first income) and the month's in and out.
class IncomeBalance {
  const IncomeBalance({
    required this.currency,
    required this.balance,
    required this.month,
    required this.monthIncome,
    required this.monthSpent,
    required this.monthSources,
    this.since,
  });

  final String currency;
  final String balance;
  /// null — no income recorded yet, so there is nothing to count from.
  final DateTime? since;
  final String month;
  final String monthIncome;
  final String monthSpent;
  /// source id (null — without a source), name, icon, amount.
  final List<(int?, String, String?, String)> monthSources;

  bool get hasIncome => since != null;

  factory IncomeBalance.fromJson(Json j) => IncomeBalance(
        currency: j['currency'] as String,
        balance: j['balance'] as String,
        since: parseDate(j['since']),
        month: j['month'] as String,
        monthIncome: j['month_income'] as String,
        monthSpent: j['month_spent'] as String,
        monthSources: [
          for (final s in j['month_sources'] as List)
            ((s as Json)['source_id'] as int?, s['name'] as String, s['icon'] as String?, s['amount'] as String),
        ],
      );
}
