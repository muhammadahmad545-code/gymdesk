// Gymdesk with a made-up gym in memory, for README screenshots (scripts/screenshots.sh).
// The released app starts at lib/main.dart, so nothing here is part of it.
import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:gymdesk/app.dart';
import 'package:gymdesk/app_services.dart';
import 'package:gymdesk/data/db.dart';
import 'package:gymdesk/data/gym_repository.dart';
import 'package:gymdesk/data/ids.dart';
import 'package:gymdesk/domain/dates.dart';
import 'package:gymdesk/services/backup_service.dart';
import 'package:gymdesk/services/prefs.dart';
import 'package:gymdesk/services/reminders.dart';
import 'package:gymdesk/ui/check_in_screen.dart';
import 'package:gymdesk/ui/expenses_screen.dart';
import 'package:gymdesk/ui/member_detail_screen.dart';
import 'package:gymdesk/ui/outreach_screens.dart';
import 'package:gymdesk/ui/shell.dart';

/// The screen to open comes from `adb shell am start … --es route <name>`; `<name>-dark` uses the dark theme.
Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final route = binding.platformDispatcher.defaultRouteName.replaceAll('/', '');
  final dark = route.endsWith('-dark');
  final screen = dark ? route.substring(0, route.length - 5) : route;

  final prefs = await AppPrefs.load();
  await prefs.setOnboarded();
  await prefs.setThemeMode(dark ? ThemeMode.dark : ThemeMode.light);
  final repo = GymRepository(AppDatabase.memory());
  final featured = await _seed(repo);
  final services = AppServices(
    repo: repo,
    prefs: prefs,
    backup: BackupService(repo: repo, databasePath: ':memory:'),
    reminders: ReminderService(repo: repo, prefs: prefs, platformEnabled: false),
  );
  await services.refreshGym();

  runApp(GymdeskApp(boot: () async => services));

  // The tab bar starts on Home, so switch only once it is on screen.
  final shell = await _waitForShell();
  if (!shell.mounted) return;
  Widget? page;
  switch (screen) {
    case 'members':
      services.tabs.index = 1;
    case 'analytics':
      services.tabs.index = 2;
    case 'member':
      page = MemberDetailScreen(memberId: featured);
    case 'checkin':
      page = const CheckInScreen();
    case 'report':
      page = const ReportScreen();
    case 'reminders':
      page = const ReminderQueueScreen();
    case 'at-risk':
      page = const ReminderQueueScreen(winBack: true);
    case 'expenses':
      page = const ExpensesScreen();
  }
  final open = page;
  if (open != null) unawaited(Navigator.of(shell).push(MaterialPageRoute<void>(builder: (_) => open)));
}

Future<BuildContext> _waitForShell() async {
  while (true) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    BuildContext? found;
    void visit(Element e) {
      if (found != null) return;
      if (e.widget is HomeShell) {
        found = e;
      } else {
        e.visitChildren(visit);
      }
    }

    WidgetsBinding.instance.rootElement?.visitChildren(visit);
    final shell = found;
    if (shell != null) return shell;
  }
}

/// Where a sample member stands today.
class _Person {
  const _Person(this.name, this.due, this.months, {this.visits = 5, this.away = 0, this.status = 'active', this.frozenDays, this.birthdayIn});

  final String name;

  /// Days until the next fee (negative = overdue).
  final int due;

  /// Months paid so far.
  final int months;

  /// Visits in an average week.
  final int visits;

  /// Days since the last visit, for members who stopped coming.
  final int away;
  final String status;
  final int? frozenDays;
  final int? birthdayIn;
}

const _people = [
  _Person('Bilal Ahmed', 18, 11, visits: 6),
  _Person('Hamza Tariq', -4, 8, visits: 3),
  _Person('Usman Ghani', 0, 9, visits: 4),
  _Person('Ayesha Malik', 3, 7, visits: 5),
  _Person('Zain Abbas', 24, 10),
  _Person('Fahad Iqbal', -9, 6, visits: 2, away: 14),
  _Person('Sana Javed', 12, 8, birthdayIn: 2),
  _Person('Omar Farooq', 6, 5, visits: 4),
  _Person('Danish Raza', 21, 9, visits: 6),
  _Person('Maryam Khan', 15, 6),
  _Person('Ali Khan', 27, 7, visits: 4),
  _Person('Saad Hussain', 2, 4, visits: 1),
  _Person('Hira Nadeem', 19, 5),
  _Person('Kashif Mehmood', 9, 8, away: 17),
  _Person('Talha Saeed', 23, 6, visits: 6),
  _Person('Noman Sheikh', -1, 3, visits: 3),
  _Person('Iqra Yousaf', 14, 4),
  _Person('Adeel Aslam', 26, 5, visits: 4),
  _Person('Rabia Anwar', 11, 3, frozenDays: 8),
  _Person('Shahzaib Butt', 17, 4, visits: 6),
  _Person('Waqas Haider', 5, 3, visits: 3),
  _Person('Ali Khan', 22, 2, visits: 5),
  _Person('Mehwish Aftab', 28, 3),
  _Person('Junaid Akram', 10, 2, visits: 6),
  _Person('Faizan Qureshi', 16, 3, visits: 4),
  _Person('Komal Riaz', 20, 2),
  _Person('Asad Mirza', -40, 4, status: 'inactive', away: 60),
  _Person('Imran Siddiqui', 25, 2, visits: 5),
  _Person('Laiba Shah', 13, 1, visits: 4),
  _Person('Haris Chaudhry', 29, 1, visits: 6),
  _Person('Yasir Latif', 26, 1, visits: 3),
  _Person('Areeba Noor', 30, 1, visits: 5),
];

/// Fills the database and returns the member used for the profile screenshot.
Future<String> _seed(GymRepository repo) async {
  final db = repo.db;
  final now = DateTime.now();
  final t = dateOnly(now);
  const fee = 3500.0;
  await repo.setupGym(name: 'Iron Temple Gym', currency: 'Rs', monthlyFee: fee);
  final monthly = (await repo.plans()).first;

  // Joining order decides the member numbers.
  final people = [
    for (final p in _people) (person: p, joined: addMonths(addDays(t, p.due), -p.months)),
  ]..sort((a, b) => a.joined.compareTo(b.joined));

  var featured = '';
  await db.batch((batch) {
    for (final (i, row) in people.indexed) {
      final p = row.person;
      final id = newId();
      if (p.name == 'Bilal Ahmed') featured = id;
      final due = addDays(t, p.due);
      batch.insert(
        db.members,
        MembersCompanion.insert(
          id: id,
          code: Value(i + 1),
          name: p.name,
          // Plainly made-up numbers.
          phone: Value('0300 00000${(i + 1).toString().padLeft(2, '0')}'),
          notes: Value(p.name == 'Bilal Ahmed' ? 'Trains in the evening. Training for a powerlifting meet.' : ''),
          birthday: Value(p.birthdayIn == null ? null : ymd(addDays(DateTime(t.year - 24, t.month, t.day), p.birthdayIn!))),
          planId: Value(monthly.id),
          fee: const Value(fee),
          joinedOn: ymd(row.joined),
          cycleDay: due.day,
          nextDue: ymd(due),
          status: Value(p.status),
          frozenSince: Value(p.frozenDays == null ? null : ymd(addDays(t, -p.frozenDays!))),
          createdAt: row.joined,
          updatedAt: now,
        ),
      );
      for (var m = 0; m < p.months; m++) {
        final start = addMonths(row.joined, m);
        // Most people pay on the day, some a day or two late; never in the future.
        final paid = addDays(start, (i + m) % 3).add(Duration(hours: 17, minutes: (i * 7 + m * 13) % 60));
        batch.insert(
          db.payments,
          PaymentsCompanion.insert(
            id: newId(),
            memberId: id,
            amount: fee,
            paidAt: paid.isAfter(now) ? now.subtract(Duration(minutes: 20 + i)) : paid,
            periodStart: ymd(start),
            periodEnd: ymd(addMonths(start, 1)),
            previousDue: ymd(start),
          ),
        );
      }
      final stays = p.frozenDays ?? p.away;
      for (var d = 59; d >= stays; d--) {
        final day = addDays(t, -d);
        if (day.isBefore(row.joined)) continue;
        // A fixed pattern that gives each member about [visits] days a week; quieter on Sundays.
        final comes = (d * 3 + i * 5) % 7 < p.visits && (day.weekday != DateTime.sunday || i % 3 == 0);
        if (!comes) continue;
        final at = d == 0 ? now.subtract(Duration(minutes: 4 + i * 6)) : day.add(Duration(hours: 17 + i % 4, minutes: (i * 11 + d * 7) % 60));
        batch.insert(db.checkins, CheckinsCompanion.insert(id: newId(), memberId: id, day: ymd(day), at: at));
      }
    }
    for (var m = 0; m < 6; m++) {
      void spend(String category, double amount, int dayOfMonth, String note) {
        final day = DateTime(t.year, t.month - m, dayOfMonth);
        if (day.isAfter(t)) return;
        batch.insert(
          db.expenses,
          ExpensesCompanion.insert(id: newId(), category: category, amount: amount, day: ymd(day), note: Value(note), createdAt: day),
        );
      }

      spend('Rent', 18000, 1, 'Hall rent');
      spend('Electricity', 6200 + m * 350, 8, 'Electricity bill');
      spend('Maintenance', 2400, 12, 'Treadmill belt and oil');
      spend('Salaries', 20000, 28, 'Trainer');
    }
  });
  return featured;
}
