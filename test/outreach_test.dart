import 'package:flutter_test/flutter_test.dart';
import 'package:gymdesk/data/db.dart';
import 'package:gymdesk/domain/dates.dart';
import 'package:gymdesk/domain/member_view.dart';
import 'package:gymdesk/domain/outreach.dart';

final now = DateTime(2026, 11, 30, 10);

MemberView member(String id, {required DateTime due, String phone = '03001234567', String status = 'active', String? frozen, String joined = '2026-01-01', double fee = 3000}) => MemberView(
      Member(
        id: id,
        code: 7,
        name: '$id Khan',
        phone: phone,
        notes: '',
        fee: fee,
        planMonths: 1,
        joinedOn: joined,
        cycleDay: due.day,
        nextDue: ymd(due),
        status: status,
        frozenSince: frozen,
        createdAt: now,
        updatedAt: now,
      ),
      now,
    );

void main() {
  const schedule = ReminderSchedule(daysBefore: 3, overdueEvery: 3);

  group('fee reminder schedule', () {
    test('stages follow the schedule', () {
      expect(feeStage(member('a', due: DateTime(2026, 12, 10)), schedule), isNull);
      expect(feeStage(member('a', due: DateTime(2026, 12, 3)), schedule), MessageKind.before);
      expect(feeStage(member('a', due: DateTime(2026, 11, 30)), schedule), MessageKind.dueDay);
      expect(feeStage(member('a', due: DateTime(2026, 11, 20)), schedule), MessageKind.overdue);
      expect(feeStage(member('a', due: DateTime(2026, 11, 20), frozen: '2026-11-01'), schedule), isNull);
      expect(feeStage(member('a', due: DateTime(2026, 11, 20), status: 'inactive'), schedule), isNull);
      expect(feeStage(member('a', due: DateTime(2026, 12, 2)), const ReminderSchedule(daysBefore: 0)), isNull);
    });

    test('a reminder is sent once per stage, overdue repeats after the chosen days', () {
      final soon = member('soon', due: DateTime(2026, 12, 2));
      final late = member('late', due: DateTime(2026, 11, 20));
      var log = MessageLog();
      expect(reminderQueue([soon, late], schedule, log).map((m) => m.id), ['late', 'soon'], reason: 'overdue first');

      log = log.record('soon', SentMessage(kind: MessageKind.before, dueRef: '2026-12-02', at: now));
      log = log.record('late', SentMessage(kind: MessageKind.overdue, dueRef: '2026-11-20', at: DateTime(2026, 11, 28)));
      expect(reminderQueue([soon, late], schedule, log), isEmpty);

      // Three days after the last overdue reminder it comes back.
      log = MessageLog().record('late', SentMessage(kind: MessageKind.overdue, dueRef: '2026-11-20', at: DateTime(2026, 11, 27)));
      expect(needsFeeReminder(late, schedule, log), isTrue);

      // A new fee period (different due date) starts afresh.
      log = MessageLog().record('soon', SentMessage(kind: MessageKind.before, dueRef: '2026-11-02', at: DateTime(2026, 10, 30)));
      expect(needsFeeReminder(soon, schedule, log), isTrue);
    });

    test('the log survives a save and load, keeps only recent entries and drops removed members', () {
      var log = MessageLog();
      for (var i = 0; i < 10; i++) {
        log = log.record('a', SentMessage(kind: MessageKind.overdue, dueRef: '2026-11-20', at: DateTime(2026, 11, 1 + i)));
      }
      final again = MessageLog.fromJson(log.toJson());
      expect(again.forMember('a').length, 6);
      expect(again.last('a')!.at, DateTime(2026, 11, 10));
      expect(again.prune({'b'}).forMember('a'), isEmpty);
      expect(MessageLog.fromJson('not json').entries, isEmpty);
    });

    test('schedule falls back to safe values', () {
      expect(ReminderSchedule.fromJson('{"daysBefore": 5, "overdueEvery": 7}').daysBefore, 5);
      final odd = ReminderSchedule.fromJson('{"daysBefore": 99, "overdueEvery": "x"}');
      expect((odd.daysBefore, odd.overdueEvery), (3, 3));
    });
  });

  group('members at risk', () {
    test('finds members who stopped coming, never came, or barely visit before renewal', () {
      final away = member('away', due: DateTime(2026, 12, 20));
      final never = member('never', due: DateTime(2026, 12, 20), joined: '2026-11-10');
      final low = member('low', due: DateTime(2026, 12, 3), joined: '2026-06-01');
      final fine = member('fine', due: DateTime(2026, 12, 3));
      final frozen = member('frozen', due: DateTime(2026, 12, 3), frozen: '2026-11-01');
      final out = membersAtRisk(
        [away, never, low, fine, frozen],
        lastVisit: {'away': '2026-11-15', 'low': '2026-11-28', 'fine': '2026-11-29', 'frozen': '2026-10-01'},
        visits30: {'low': 2, 'fine': 12},
        log: MessageLog(),
      );
      expect({for (final r in out) r.member.id: r.reason}, {
        'away': RiskReason.stoppedComing,
        'never': RiskReason.neverCame,
        'low': RiskReason.lowVisitsBeforeRenewal,
      });
      expect(out.firstWhere((r) => r.member.id == 'away').line, 'No visit for 15 days');
    });

    test('a recent win-back message keeps a member off the list', () {
      final away = member('away', due: DateTime(2026, 12, 20));
      final log = MessageLog().record('away', SentMessage(kind: MessageKind.winBack, dueRef: '', at: DateTime(2026, 11, 25)));
      expect(membersAtRisk([away], lastVisit: {'away': '2026-11-01'}, visits30: {}, log: log), isEmpty);
    });
  });

  group('templates', () {
    test('placeholders are filled for each member', () {
      final m = member('Ali', due: DateTime(2026, 12, 3));
      final text = fillTemplate('Hi {first} ({name}), {amount} due {due} in {days} days at {gym}, {plan}', gym: 'Iron Temple', m: m, amount: 'Rs 3,000');
      expect(text, 'Hi Ali (Ali Khan), Rs 3,000 due 3 Dec 2026 in 3 days at Iron Temple, 1 month');
    });

    test('every language has every message, edits are saved and reset', () {
      for (final l in TemplateLanguage.values) {
        for (final k in MessageKind.values) {
          expect(MessageTemplates.defaultText(k, l), contains('{name}'));
        }
      }
      var t = const MessageTemplates().withLanguage(TemplateLanguage.romanUrdu);
      t = t.withText(MessageKind.overdue, 'Bhai {first}, fee {amount}');
      final again = MessageTemplates.fromJson(t.toJson());
      expect(again.language, TemplateLanguage.romanUrdu);
      expect(again.text(MessageKind.overdue), 'Bhai {first}, fee {amount}');
      expect(again.isEdited(MessageKind.overdue), isTrue);
      expect(again.text(MessageKind.overdue, TemplateLanguage.english), MessageTemplates.defaultText(MessageKind.overdue, TemplateLanguage.english));
      final reset = again.withText(MessageKind.overdue, null);
      expect(reset.isEdited(MessageKind.overdue), isFalse);
      expect(MessageTemplates.fromJson('garbage').language, TemplateLanguage.english);
    });
  });

  test('daily report counts and text', () {
    final r = DailyReport(
      day: dateOnly(now),
      members: [
        member('a', due: DateTime(2026, 11, 20)),
        member('b', due: DateTime(2026, 11, 30)),
        member('c', due: DateTime(2026, 12, 4)),
        member('d', due: DateTime(2027, 1, 4)),
        member('e', due: DateTime(2026, 11, 1), frozen: '2026-10-20'),
      ],
      collectedToday: 6000,
      paymentsToday: 2,
      collectedMonth: 90000,
      checkinsToday: 31,
      newThisMonth: 4,
      atRisk: 3,
      remindersToSend: 2,
    );
    expect(r.active.length, 4);
    expect(r.frozen, 1);
    expect(r.expired.map((m) => m.id), ['a']);
    expect(r.dueToday.map((m) => m.id), ['b']);
    expect(r.expiringThisWeek.map((m) => m.id), ['c']);
    expect(r.pendingAmount, 6000);
    final text = r.toText(gym: 'Iron Temple', money: (v) => 'Rs ${v.toStringAsFixed(0)}');
    expect(text, contains('Iron Temple: daily report, 30 Nov 2026'));
    expect(text, contains('Pending payments: Rs 6000'));
    expect(text, contains('Collected today: Rs 6000 (2 payments)'));
    expect(text, contains('• a Khan: overdue by 10 days (Rs 3000)'));
    expect(text, contains('Members at risk: 3'));
  });

  group('member numbers and unpaid members', () {
    test('a new member who has not paid is not shown as paid', () {
      final fresh = member('new', due: DateTime(2026, 11, 30), joined: '2026-11-30');
      expect(fresh.neverPaid, isTrue);
      expect(fresh.statusLine, 'No payment yet · first fee due today');
      final later = member('later', due: DateTime(2026, 12, 20), joined: '2026-12-20');
      expect(later.statusLine, 'First fee due 20 Dec');
      expect(later.badge, 'Unpaid');
      final paid = member('paid', due: DateTime(2026, 12, 20), joined: '2026-10-20');
      expect(paid.neverPaid, isFalse);
      expect(paid.statusLine, 'Paid until 19 Dec');
    });

    test('members can be found by their number', () {
      final m = member('Ali', due: DateTime(2026, 12, 20));
      expect(m.idLabel, '#7');
      expect(m.nameWithId, 'Ali Khan #7');
      expect(m.matchesQuery('#7'), isTrue);
      expect(m.matchesQuery('7'), isTrue);
      expect(m.matchesQuery('#8'), isFalse);
      expect(m.matchesQuery('ali'), isTrue);
    });
  });

  test('Urdu messages keep English names, amounts and the gym name in the right place', () {
    final m = member('Muhammad Ahmad', due: DateTime(2026, 12, 3));
    final text = fillTemplate(
      MessageTemplates.defaultText(MessageKind.overdue, TemplateLanguage.urdu),
      gym: 'Mr. Gym',
      m: m,
      amount: 'Rs 2,000',
    );
    expect(text, contains('\u2066Muhammad Ahmad Khan\u2069'));
    expect(text, contains('\u2066Rs 2,000\u2069'));
    expect(text, contains('\u2066Mr. Gym\u2069'));
    expect(text, contains('\u2066#7\u2069'));
    expect(text, contains('3 دسمبر 2026'));
    expect(text, isNot(contains('Dec')));
    // English templates are left exactly as they are.
    final en = fillTemplate('Hi {name} {id}', gym: 'Mr. Gym', m: m, amount: 'Rs 2,000');
    expect(en, 'Hi Muhammad Ahmad Khan #7');
  });
}
