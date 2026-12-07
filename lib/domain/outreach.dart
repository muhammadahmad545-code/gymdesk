import 'dart:convert';

import 'dates.dart';
import 'member_view.dart';

// =============================================================================================
// Reminder schedule: when a member should get a WhatsApp reminder, and whether they already did.
// =============================================================================================

/// The kinds of message Gymdesk prepares. [before], [dueDay] and [overdue] are fee reminders.
enum MessageKind { before, dueDay, overdue, winBack, birthday }

extension MessageKindLabel on MessageKind {
  String get label => switch (this) {
        MessageKind.before => 'Fee due soon',
        MessageKind.dueDay => 'Fee due today',
        MessageKind.overdue => 'Fee overdue',
        MessageKind.winBack => 'We miss you',
        MessageKind.birthday => 'Birthday wish',
      };

  String get key => name;
}

/// The owner's reminder schedule (stored with the gym data, so it travels with backups).
class ReminderSchedule {
  const ReminderSchedule({this.daysBefore = 3, this.overdueEvery = 3});

  /// Remind this many days before the due date (0 = no early reminder).
  final int daysBefore;

  /// While overdue, remind again after this many days.
  final int overdueEvery;

  static const daysBeforeOptions = [0, 1, 2, 3, 5, 7];
  static const overdueEveryOptions = [2, 3, 5, 7, 14];

  Map<String, Object> toJson() => {'daysBefore': daysBefore, 'overdueEvery': overdueEvery};

  factory ReminderSchedule.fromJson(String? raw) {
    try {
      final j = jsonDecode(raw ?? '{}') as Map<String, dynamic>;
      final b = j['daysBefore'];
      final o = j['overdueEvery'];
      return ReminderSchedule(
        daysBefore: b is int && daysBeforeOptions.contains(b) ? b : 3,
        overdueEvery: o is int && overdueEveryOptions.contains(o) ? o : 3,
      );
    } catch (_) {
      return const ReminderSchedule();
    }
  }
}

/// One message the owner sent (or marked as sent) from Gymdesk.
class SentMessage {
  const SentMessage({required this.kind, required this.dueRef, required this.at});

  final MessageKind kind;

  /// The due date the reminder was about (`yyyy-MM-dd`), so a new fee period starts afresh.
  final String dueRef;
  final DateTime at;

  Map<String, Object> toJson() => {'k': kind.name, 'd': dueRef, 'at': at.millisecondsSinceEpoch};

  static SentMessage? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = MessageKind.values.where((k) => k.name == raw['k']).firstOrNull;
    final at = raw['at'];
    if (kind == null || at is! int) return null;
    return SentMessage(kind: kind, dueRef: raw['d'] is String ? raw['d'] as String : '', at: DateTime.fromMillisecondsSinceEpoch(at));
  }
}

/// Who was messaged and when, per member. Kept short: only the last few messages per member.
class MessageLog {
  MessageLog([Map<String, List<SentMessage>>? entries]) : entries = entries ?? {};

  final Map<String, List<SentMessage>> entries;
  static const _keep = 6;

  List<SentMessage> forMember(String id) => entries[id] ?? const [];

  SentMessage? last(String id, {Set<MessageKind>? kinds}) {
    final list = forMember(id).where((m) => kinds == null || kinds.contains(m.kind)).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    return list.firstOrNull;
  }

  MessageLog record(String memberId, SentMessage m) {
    final copy = {for (final e in entries.entries) e.key: List<SentMessage>.of(e.value)};
    final list = copy.putIfAbsent(memberId, () => []);
    list.add(m);
    list.sort((a, b) => a.at.compareTo(b.at));
    if (list.length > _keep) list.removeRange(0, list.length - _keep);
    return MessageLog(copy);
  }

  /// Drops entries for members that no longer exist.
  MessageLog prune(Set<String> memberIds) => MessageLog({for (final e in entries.entries) if (memberIds.contains(e.key)) e.key: e.value});

  String toJson() => jsonEncode({for (final e in entries.entries) e.key: [for (final m in e.value) m.toJson()]});

  factory MessageLog.fromJson(String? raw) {
    try {
      final j = jsonDecode(raw ?? '{}') as Map<String, dynamic>;
      return MessageLog({
        for (final e in j.entries)
          e.key: [for (final m in (e.value as List)) ?SentMessage.fromJson(m)],
      });
    } catch (_) {
      return MessageLog();
    }
  }
}

/// Which fee reminder (if any) applies to a member today under [schedule].
MessageKind? feeStage(MemberView m, ReminderSchedule schedule) {
  if (!m.isBillable) return null;
  final d = m.daysUntilDue;
  if (d < 0) return MessageKind.overdue;
  if (d == 0) return MessageKind.dueDay;
  if (schedule.daysBefore > 0 && d <= schedule.daysBefore) return MessageKind.before;
  return null;
}

/// True when the member should get a fee reminder today and has not had this one yet.
/// Each stage is sent once per fee period; overdue reminders repeat every [ReminderSchedule.overdueEvery] days.
bool needsFeeReminder(MemberView m, ReminderSchedule schedule, MessageLog log) {
  final stage = feeStage(m, schedule);
  if (stage == null) return false;
  final due = ymd(m.due);
  final sameStage = log.forMember(m.id).where((s) => s.kind == stage && s.dueRef == due).toList()
    ..sort((a, b) => b.at.compareTo(a.at));
  if (sameStage.isEmpty) return true;
  if (stage != MessageKind.overdue) return false;
  return daysBetween(dateOnly(sameStage.first.at), m.today) >= schedule.overdueEvery;
}

/// Members who need a fee reminder today: overdue first (longest overdue first), then due today, then due soon.
List<MemberView> reminderQueue(List<MemberView> members, ReminderSchedule schedule, MessageLog log) {
  final out = members.where((m) => needsFeeReminder(m, schedule, log)).toList();
  int rank(MemberView m) => switch (feeStage(m, schedule)) { MessageKind.overdue => 0, MessageKind.dueDay => 1, _ => 2 };
  out.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : a.due.compareTo(b.due);
  });
  return out;
}

// =============================================================================================
// Members at risk: people who stopped coming, or are about to renew but barely visit.
// =============================================================================================

enum RiskReason { stoppedComing, neverCame, lowVisitsBeforeRenewal }

class AtRisk {
  const AtRisk(this.member, this.reason, {this.daysAway, this.visits30 = 0});
  final MemberView member;
  final RiskReason reason;

  /// Days since the last visit (or since joining when they never came).
  final int? daysAway;
  final int visits30;

  String get line => switch (reason) {
        RiskReason.stoppedComing => 'No visit for $daysAway days',
        RiskReason.neverCame => 'Joined $daysAway days ago, no visits yet',
        RiskReason.lowVisitsBeforeRenewal => '$visits30 ${visits30 == 1 ? 'visit' : 'visits'} in 30 days, fee due ${m.isDueToday ? 'today' : 'in ${m.daysUntilDue} days'}',
      };

  MemberView get m => member;
}

/// Thresholds: away for [awayDays]+ days, or fewer than [lowVisits] visits in 30 days with the fee due within a week.
/// Members messaged with a win-back note in the last [quietDays] days are left out.
List<AtRisk> membersAtRisk(
  List<MemberView> members, {
  required Map<String, String> lastVisit,
  required Map<String, int> visits30,
  required MessageLog log,
  int awayDays = 10,
  int lowVisits = 4,
  int quietDays = 14,
}) {
  final out = <AtRisk>[];
  for (final m in members) {
    if (!m.isBillable) continue;
    final recent = log.last(m.id, kinds: {MessageKind.winBack});
    if (recent != null && daysBetween(dateOnly(recent.at), m.today) < quietDays) continue;
    final last = tryParseYmd(lastVisit[m.id]);
    final joined = tryParseYmd(m.member.joinedOn) ?? m.today;
    final visits = visits30[m.id] ?? 0;
    if (last == null) {
      final since = daysBetween(joined, m.today);
      if (since >= awayDays) out.add(AtRisk(m, RiskReason.neverCame, daysAway: since));
      continue;
    }
    final away = daysBetween(last, m.today);
    if (away >= awayDays) {
      out.add(AtRisk(m, RiskReason.stoppedComing, daysAway: away, visits30: visits));
    } else if (m.isDueSoon && visits < lowVisits && daysBetween(joined, m.today) >= 30) {
      out.add(AtRisk(m, RiskReason.lowVisitsBeforeRenewal, daysAway: away, visits30: visits));
    }
  }
  out.sort((a, b) => (b.daysAway ?? 0).compareTo(a.daysAway ?? 0));
  return out;
}

// =============================================================================================
// Message templates (English, Roman Urdu, Urdu), editable by the owner.
// =============================================================================================

enum TemplateLanguage { english, romanUrdu, urdu }

extension TemplateLanguageLabel on TemplateLanguage {
  String get label => switch (this) {
        TemplateLanguage.english => 'English',
        TemplateLanguage.romanUrdu => 'Roman Urdu',
        TemplateLanguage.urdu => 'اردو',
      };
}

/// Placeholders the owner can use in a template.
const templatePlaceholders = <String, String>{
  '{name}': 'Full name',
  '{id}': 'Member number (#12)',
  '{first}': 'First name',
  '{gym}': 'Gym name',
  '{amount}': 'Fee amount',
  '{due}': 'Due date',
  '{days}': 'Days (until due, overdue or away)',
  '{plan}': 'Plan length',
};

const _defaults = <TemplateLanguage, Map<MessageKind, String>>{
  TemplateLanguage.english: {
    MessageKind.before: 'Assalam-o-Alaikum {name} (member {id}),\n\nA friendly reminder from {gym}: your fee of {amount} is due on {due} ({days} days from now).\n\nThank you,\n{gym}',
    MessageKind.dueDay: 'Assalam-o-Alaikum {name} (member {id}),\n\nA friendly reminder from {gym}: your fee of {amount} is due today.\n\nThank you,\n{gym}',
    MessageKind.overdue: 'Assalam-o-Alaikum {name} (member {id}),\n\nA friendly reminder from {gym}: your fee of {amount} was due on {due}. Please clear it at your next visit.\n\nThank you,\n{gym}',
    MessageKind.winBack: 'Assalam-o-Alaikum {name} (member {id}),\n\nWe have not seen you at {gym} for {days} days. Everything okay? Your spot is waiting, come back and keep up the good work!\n\n{gym}',
    MessageKind.birthday: 'Happy birthday {name}! Wishing you a great year ahead from all of us at {gym}.',
  },
  TemplateLanguage.romanUrdu: {
    MessageKind.before: 'Assalam-o-Alaikum {name} (member {id}),\n\n{gym} ki taraf se yaad-dihani: aap ki fee {amount} {due} ko due hai ({days} din baqi).\n\nShukriya,\n{gym}',
    MessageKind.dueDay: 'Assalam-o-Alaikum {name} (member {id}),\n\n{gym} ki taraf se yaad-dihani: aap ki fee {amount} aaj due hai.\n\nShukriya,\n{gym}',
    MessageKind.overdue: 'Assalam-o-Alaikum {name} (member {id}),\n\n{gym} ki taraf se yaad-dihani: aap ki fee {amount} {due} ko due thi. Baraye meherbani agli visit par ada kar dein.\n\nShukriya,\n{gym}',
    MessageKind.winBack: 'Assalam-o-Alaikum {name} (member {id}),\n\nAap {days} din se {gym} nahi aaye. Sab khairiyat hai? Hum aap ka intezar kar rahe hain!\n\n{gym}',
    MessageKind.birthday: 'Saalgirah mubarak {name}! {gym} ki poori team ki taraf se dher saari duaein.',
  },
  TemplateLanguage.urdu: {
    MessageKind.before: 'السلام علیکم {name} (ممبر نمبر {id})،\n\n{gym} کی طرف سے یاد دہانی: آپ کی فیس {amount} مورخہ {due} کو واجب الادا ہے ({days} دن باقی)۔\n\nشکریہ،\n{gym}',
    MessageKind.dueDay: 'السلام علیکم {name} (ممبر نمبر {id})،\n\n{gym} کی طرف سے یاد دہانی: آپ کی فیس {amount} آج واجب الادا ہے۔\n\nشکریہ،\n{gym}',
    MessageKind.overdue: 'السلام علیکم {name} (ممبر نمبر {id})،\n\n{gym} کی طرف سے یاد دہانی: آپ کی فیس {amount} مورخہ {due} کو واجب الادا تھی۔ براہ کرم اگلی آمد پر ادا کر دیں۔\n\nشکریہ،\n{gym}',
    MessageKind.winBack: 'السلام علیکم {name} (ممبر نمبر {id})،\n\nآپ {days} دن سے {gym} نہیں آئے۔ سب خیریت ہے؟ ہم آپ کا انتظار کر رہے ہیں!\n\n{gym}',
    MessageKind.birthday: 'سالگرہ مبارک {name}! {gym} کی پوری ٹیم کی طرف سے نیک تمنائیں۔',
  },
};

/// The owner's chosen language plus any templates they edited (stored with the gym data).
class MessageTemplates {
  const MessageTemplates({this.language = TemplateLanguage.english, this.custom = const {}});

  final TemplateLanguage language;

  /// Edited texts per language, keyed by kind; missing ones use the default.
  final Map<TemplateLanguage, Map<MessageKind, String>> custom;

  String text(MessageKind kind, [TemplateLanguage? lang]) {
    final l = lang ?? language;
    final edited = custom[l]?[kind];
    return edited != null && edited.trim().isNotEmpty ? edited : defaultText(kind, l);
  }

  static String defaultText(MessageKind kind, TemplateLanguage lang) => _defaults[lang]![kind]!;

  bool isEdited(MessageKind kind, [TemplateLanguage? lang]) => custom[lang ?? language]?[kind]?.trim().isNotEmpty ?? false;

  MessageTemplates withLanguage(TemplateLanguage l) => MessageTemplates(language: l, custom: custom);

  MessageTemplates withText(MessageKind kind, String? text, [TemplateLanguage? lang]) {
    final l = lang ?? language;
    final copy = {for (final e in custom.entries) e.key: Map<MessageKind, String>.of(e.value)};
    final map = copy.putIfAbsent(l, () => {});
    if (text == null || text.trim().isEmpty || text == defaultText(kind, l)) {
      map.remove(kind);
    } else {
      map[kind] = text;
    }
    return MessageTemplates(language: language, custom: copy);
  }

  String toJson() => jsonEncode({
        'lang': language.name,
        'custom': {
          for (final e in custom.entries) e.key.name: {for (final k in e.value.entries) k.key.name: k.value},
        },
      });

  factory MessageTemplates.fromJson(String? raw) {
    try {
      final j = jsonDecode(raw ?? '{}') as Map<String, dynamic>;
      final lang = TemplateLanguage.values.where((l) => l.name == j['lang']).firstOrNull ?? TemplateLanguage.english;
      final custom = <TemplateLanguage, Map<MessageKind, String>>{};
      final c = j['custom'];
      if (c is Map) {
        for (final e in c.entries) {
          final l = TemplateLanguage.values.where((x) => x.name == e.key).firstOrNull;
          if (l == null || e.value is! Map) continue;
          final inner = <MessageKind, String>{};
          for (final k in (e.value as Map).entries) {
            final kind = MessageKind.values.where((x) => x.name == k.key).firstOrNull;
            if (kind != null && k.value is String && (k.value as String).length <= 2000) inner[kind] = k.value as String;
          }
          custom[l] = inner;
        }
      }
      return MessageTemplates(language: lang, custom: custom);
    } catch (_) {
      return const MessageTemplates();
    }
  }
}

const _urduMonths = ['جنوری', 'فروری', 'مارچ', 'اپریل', 'مئی', 'جون', 'جولائی', 'اگست', 'ستمبر', 'اکتوبر', 'نومبر', 'دسمبر'];

/// True when the text is written right to left (Urdu, Arabic script).
bool isRightToLeft(String text) => RegExp(r'[\u0600-\u06FF\u0750-\u077F]').hasMatch(text);

/// Wraps left-to-right words (an English name, "Rs 2,000", "Mr. Gym") so they sit correctly inside
/// right-to-left text instead of flipping the sentence around them (Unicode directional isolates).
String isolateLtr(String value) => isRightToLeft(value) ? value : '\u2066$value\u2069';

/// Fills a template's placeholders. Unknown placeholders are left as they are. In an Urdu template
/// the date uses Urdu month names and English words are isolated so the sentence reads correctly.
String fillTemplate(String template, {required String gym, required MemberView m, required String amount, int? days}) {
  final rtl = isRightToLeft(template);
  String v(String s) => rtl ? isolateLtr(s) : s;
  final first = m.name.trim().split(RegExp(r'\s+')).first;
  final d = days ?? (m.daysUntilDue < 0 ? -m.daysUntilDue : m.daysUntilDue);
  final due = rtl ? '${m.due.day} ${_urduMonths[m.due.month - 1]} ${m.due.year}' : longDate(m.due);
  return template
      .replaceAll('{first}', v(first))
      .replaceAll('{name}', v(m.name.trim()))
      .replaceAll('{id}', v(m.idLabel.isEmpty ? '-' : m.idLabel))
      .replaceAll('{gym}', v(gym))
      .replaceAll('{amount}', v(amount))
      .replaceAll('{due}', due)
      .replaceAll('{days}', '$d')
      .replaceAll('{plan}', v(monthsLabel(m.member.planMonths)));
}

// =============================================================================================
// Daily report
// =============================================================================================

class DailyReport {
  DailyReport({
    required this.day,
    required this.members,
    required this.collectedToday,
    required this.paymentsToday,
    required this.collectedMonth,
    required this.checkinsToday,
    required this.newThisMonth,
    required this.atRisk,
    required this.remindersToSend,
  });

  final DateTime day;
  final List<MemberView> members;
  final double collectedToday;
  final int paymentsToday;
  final double collectedMonth;
  final int checkinsToday;
  final int newThisMonth;
  final int atRisk;
  final int remindersToSend;

  late final active = members.where((m) => m.isBillable).toList();
  late final frozen = members.where((m) => m.isFrozen).length;
  late final expired = members.where((m) => m.isOverdue).toList()..sort((a, b) => a.due.compareTo(b.due));
  late final dueToday = members.where((m) => m.isDueToday).toList();
  late final expiringThisWeek = members.where((m) => m.isBillable && m.daysUntilDue > 0 && m.daysUntilDue <= dueSoonDays).toList()
    ..sort((a, b) => a.due.compareTo(b.due));

  /// Fees owed now: overdue plus due today.
  late final double pendingAmount = [...expired, ...dueToday].fold<double>(0, (s, m) => s + m.member.fee);

  /// Plain text for WhatsApp or any app (no formatting that breaks in plain viewers).
  String toText({required String gym, required String Function(double) money}) {
    String names(List<MemberView> list) {
      final shown = list.take(15).map((m) => '• ${m.name}: ${m.statusLine.toLowerCase()} (${money(m.member.fee)})').join('\n');
      return list.length > 15 ? '$shown\n• +${list.length - 15} more' : shown;
    }

    final b = StringBuffer()
      ..writeln('$gym: daily report, ${longDate(day)}')
      ..writeln()
      ..writeln('Active members: ${active.length}${frozen > 0 ? ' (+$frozen frozen)' : ''}')
      ..writeln('Expired (fee overdue): ${expired.length}')
      ..writeln('Due today: ${dueToday.length}')
      ..writeln('Expiring this week: ${expiringThisWeek.length}')
      ..writeln('Pending payments: ${money(pendingAmount)}')
      ..writeln()
      ..writeln('Collected today: ${money(collectedToday)} ($paymentsToday ${paymentsToday == 1 ? 'payment' : 'payments'})')
      ..writeln('Collected this month: ${money(collectedMonth)}')
      ..writeln('Check-ins today: $checkinsToday')
      ..writeln('New members this month: $newThisMonth');
    if (atRisk > 0) b.writeln('Members at risk: $atRisk');
    if (expired.isNotEmpty) {
      b
        ..writeln()
        ..writeln('Overdue:')
        ..writeln(names(expired));
    }
    if (dueToday.isNotEmpty) {
      b
        ..writeln()
        ..writeln('Due today:')
        ..writeln(names(dueToday));
    }
    if (expiringThisWeek.isNotEmpty) {
      b
        ..writeln()
        ..writeln('Expiring this week:')
        ..writeln(names(expiringThisWeek));
    }
    b
      ..writeln()
      ..write('Sent from Gymdesk');
    return b.toString();
  }
}
