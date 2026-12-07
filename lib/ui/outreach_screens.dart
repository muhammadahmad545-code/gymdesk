import 'package:basalt/basalt.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../app_services.dart';
import '../data/gym_repository.dart';
import '../domain/dates.dart';
import '../domain/member_view.dart';
import '../domain/outreach.dart';
import '../services/contact.dart';
import '../services/sms.dart';
import 'common.dart';
import 'home_screen.dart' show openMember;
import 'live.dart';

/// Everything the daily report, the reminder queue and the at-risk list need, loaded in one go.
class Outreach {
  Outreach({
    required this.members,
    required this.schedule,
    required this.log,
    required this.templates,
    required this.lastVisit,
    required this.visits30,
    required this.collectedToday,
    required this.paymentsToday,
    required this.collectedMonth,
    required this.checkinsToday,
  });

  final List<MemberView> members;
  final ReminderSchedule schedule;
  final MessageLog log;
  final MessageTemplates templates;
  final Map<String, String> lastVisit;
  final Map<String, int> visits30;
  final double collectedToday;
  final int paymentsToday;
  final double collectedMonth;
  final int checkinsToday;

  late final queue = reminderQueue(members, schedule, log);
  late final atRisk = membersAtRisk(members, lastVisit: lastVisit, visits30: visits30, log: log);

  DailyReport report() {
    final now = DateTime.now();
    return DailyReport(
      day: dateOnly(now),
      members: members,
      collectedToday: collectedToday,
      paymentsToday: paymentsToday,
      collectedMonth: collectedMonth,
      checkinsToday: checkinsToday,
      newThisMonth: members.where((m) {
        final j = tryParseYmd(m.member.joinedOn);
        return j != null && j.year == now.year && j.month == now.month;
      }).length,
      atRisk: atRisk.length,
      remindersToSend: queue.length,
    );
  }

  static Future<Outreach> load(GymRepository repo) async {
    final now = DateTime.now();
    final t = dateOnly(now);
    final today = await repo.paymentsBetween(t, addDays(t, 1));
    final month = await repo.paymentsBetween(DateTime(t.year, t.month), DateTime(t.year, t.month + 1));
    return Outreach(
      members: [for (final m in await repo.members()) MemberView(m, now)],
      schedule: await repo.reminderSchedule(),
      log: await repo.messageLog(),
      templates: await repo.templates(),
      lastVisit: await repo.lastVisitByMember(),
      visits30: await repo.visitsByMemberSince(addDays(t, -29)),
      collectedToday: today.fold<double>(0, (s, p) => s + p.amount),
      paymentsToday: today.length,
      collectedMonth: month.fold<double>(0, (s, p) => s + p.amount),
      checkinsToday: (await repo.checkinsOn(t)).length,
    );
  }
}

/// The message for a member: the fee stage that applies today (or [kind] when given), from the owner's templates.
Future<({MessageKind kind, String text})> messageFor(AppServices app, MemberView m, {MessageKind? kind, int? days}) async {
  final schedule = await app.repo.reminderSchedule();
  final templates = await app.repo.templates();
  final k = kind ?? feeStage(m, schedule) ?? (m.isOverdue ? MessageKind.overdue : MessageKind.before);
  final text = fillTemplate(templates.text(k), gym: app.gym.value.name, m: m, amount: app.money(m.member.fee), days: days);
  return (kind: k, text: text);
}

/// Opens WhatsApp with the right message for [m] and records it in the reminder log.
Future<void> sendMessage(BuildContext context, MemberView m, {MessageKind? kind, int? days}) async {
  final app = context.app;
  await attempt(context, () async {
    final msg = await messageFor(app, m, kind: kind, days: days);
    await Contact.whatsApp(phone: m.member.phone, countryCode: app.gym.value.countryCode, message: msg.text);
    await app.repo.recordMessage(m.id, msg.kind, dueRef: ymd(m.due));
  });
}

// =============================================================================================
// Daily report
// =============================================================================================

class ReportScreen extends StatelessWidget {
  const ReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.basalt;
    return Live<Outreach>(
      load: Outreach.load,
      builder: (context, o) {
        final r = o.report();
        return SubPage(
          title: "Today's report",
          bottom: BButton(
            label: 'Share report',
            icon: Icons.ios_share_rounded,
            expand: true,
            onPressed: () => attempt(
              context,
              () => SharePlus.instance.share(ShareParams(text: r.toText(gym: app.gym.value.name, money: app.money), subject: '${app.gym.value.name} daily report')),
            ),
          ),
          children: [
            Text(longDate(r.day), style: BasaltType.label.copyWith(color: p.textMuted)),
            const SizedBox(height: Gap.md),
            Row(children: [
              Expanded(child: BStatTile(label: 'Active', value: '${r.active.length}', hint: r.frozen > 0 ? '+${r.frozen} frozen' : 'members', icon: Icons.groups_rounded, color: p.accent)),
              const SizedBox(width: Gap.md),
              Expanded(child: BStatTile(label: 'Expired', value: '${r.expired.length}', hint: 'fee overdue', icon: Icons.error_outline_rounded, color: p.danger)),
            ]),
            const SizedBox(height: Gap.md),
            Row(children: [
              Expanded(child: BStatTile(label: 'Pending', value: app.money(r.pendingAmount), hint: 'unpaid fees', icon: Icons.hourglass_bottom_rounded, color: p.warning)),
              const SizedBox(width: Gap.md),
              Expanded(child: BStatTile(label: 'Today', value: app.money(r.collectedToday), hint: 'collected · ${r.paymentsToday} paid', icon: Icons.payments_outlined, color: p.success)),
            ]),
            const SizedBox(height: Gap.md),
            BGroup(children: [
              BListRow(icon: Icons.event_rounded, title: 'Expiring this week', trailing: Text('${r.expiringThisWeek.length}', style: BasaltType.bodyStrong.copyWith(color: p.text))),
              BListRow(icon: Icons.today_rounded, title: 'Due today', trailing: Text('${r.dueToday.length}', style: BasaltType.bodyStrong.copyWith(color: p.text))),
              BListRow(icon: Icons.how_to_reg_rounded, title: 'Check-ins today', trailing: Text('${r.checkinsToday}', style: BasaltType.bodyStrong.copyWith(color: p.text))),
              BListRow(icon: Icons.account_balance_wallet_outlined, title: 'This month', trailing: Text(app.money(r.collectedMonth), style: BasaltType.bodyStrong.copyWith(color: p.text))),
              BListRow(icon: Icons.person_add_alt_rounded, title: 'New members this month', trailing: Text('${r.newThisMonth}', style: BasaltType.bodyStrong.copyWith(color: p.text))),
            ]),
            if (o.queue.isNotEmpty || o.atRisk.isNotEmpty) ...[
              const BSectionTitle('To do'),
              BGroup(children: [
                if (o.queue.isNotEmpty)
                  BListRow(
                    icon: Icons.send_rounded,
                    iconColor: p.accent,
                    title: 'Send fee reminders',
                    subtitle: '${o.queue.length} ${o.queue.length == 1 ? 'member is' : 'members are'} waiting for a reminder',
                    chevron: true,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReminderQueueScreen())),
                  ),
                if (o.atRisk.isNotEmpty)
                  BListRow(
                    icon: Icons.trending_down_rounded,
                    iconColor: p.warning,
                    title: 'Members at risk',
                    subtitle: '${o.atRisk.length} stopped coming or may not renew',
                    chevron: true,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReminderQueueScreen(winBack: true))),
                  ),
              ]),
            ],
            if (r.expired.isNotEmpty) ..._list(context, 'Expired (fee overdue)', r.expired),
            if (r.dueToday.isNotEmpty) ..._list(context, 'Due today', r.dueToday),
            if (r.expiringThisWeek.isNotEmpty) ..._list(context, 'Expiring this week', r.expiringThisWeek),
          ],
        );
      },
    );
  }

  List<Widget> _list(BuildContext context, String title, List<MemberView> list) {
    final app = context.app;
    return [
      BSectionTitle(title),
      BGroup(children: [
        for (final m in list)
          BListRow(
            leading: Avatar(m.name, size: 36, color: statusColor(context, m)),
            title: m.nameWithId,
            subtitle: '${m.statusLine} · ${app.money(m.member.fee)}',
            dense: true,
            onTap: () => openMember(context, m.id),
          ),
      ]),
    ];
  }
}

// =============================================================================================
// Reminder queue: fee reminders, or win-back messages for members at risk.
// =============================================================================================

/// Lists everyone who needs a message today and walks the owner through them one by one:
/// WhatsApp opens with the message ready, and on return the owner confirms it was sent.
class ReminderQueueScreen extends StatefulWidget {
  const ReminderQueueScreen({super.key, this.winBack = false});

  /// Members at risk (win-back messages) instead of fee reminders.
  final bool winBack;

  @override
  State<ReminderQueueScreen> createState() => _ReminderQueueScreenState();
}

class _QueueItem {
  _QueueItem(this.member, this.kind, this.detail, {this.days});
  final MemberView member;
  final MessageKind kind;
  final String detail;
  final int? days;
}

class _ReminderQueueScreenState extends State<ReminderQueueScreen> with WidgetsBindingObserver {
  /// The WhatsApp message the owner is sending right now (one by one).
  _QueueItem? _awaiting;
  List<_QueueItem> _rest = const [];
  bool _asking = false;
  SmsStatus _sms = SmsStatus.unsupported;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Sms.status().then((s) {
      if (mounted) setState(() => _sms = s);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from WhatsApp: ask whether the message went out, so the log stays accurate.
    if (state == AppLifecycleState.resumed && _awaiting != null && !_asking) _askSent();
  }

  List<_QueueItem> _items(Outreach o) {
    if (widget.winBack) {
      return [for (final r in o.atRisk) _QueueItem(r.member, MessageKind.winBack, r.line, days: r.daysAway)];
    }
    return [
      for (final m in o.queue) _QueueItem(m, feeStage(m, o.schedule)!, '${m.statusLine} · ${context.app.money(m.member.fee)}'),
    ];
  }

  String _text(_QueueItem item, MessageTemplates templates) {
    final app = context.app;
    return fillTemplate(templates.text(item.kind), gym: app.gym.value.name, m: item.member, amount: app.money(item.member.member.fee), days: item.days);
  }

  // ------------------------------------------------------------------ WhatsApp, one by one

  Future<void> _openWhatsApp(_QueueItem item, List<_QueueItem> rest, MessageTemplates templates) async {
    final app = context.app;
    final ok = await attempt(context, () async {
      await Contact.whatsApp(phone: item.member.member.phone, countryCode: app.gym.value.countryCode, message: _text(item, templates));
      return true;
    });
    if (!mounted) return;
    setState(() {
      _awaiting = ok == true ? item : null;
      _rest = ok == true ? rest : const [];
    });
  }

  Future<void> _askSent() async {
    final item = _awaiting;
    if (item == null) return;
    _asking = true;
    final hasNext = _rest.isNotEmpty;
    final answer = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Was the message sent?'),
        content: Text('To ${item.member.nameWithId} on WhatsApp.${hasNext ? '\n\n${_rest.length} more after this one.' : ''}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'no'), child: const Text('Not sent')),
          if (hasNext) TextButton(onPressed: () => Navigator.pop(ctx, 'stop'), child: const Text('Sent, stop')),
          FilledButton(onPressed: () => Navigator.pop(ctx, hasNext ? 'next' : 'yes'), child: Text(hasNext ? 'Sent, next' : 'Sent')),
        ],
      ),
    );
    _asking = false;
    if (!mounted) return;
    final rest = _rest;
    setState(() {
      _awaiting = null;
      _rest = const [];
    });
    if (answer == 'yes' || answer == 'next' || answer == 'stop') {
      await context.app.repo.recordMessage(item.member.id, item.kind, dueRef: ymd(item.member.due));
    }
    if (answer == 'next' && rest.isNotEmpty && mounted) {
      final templates = await context.app.repo.templates();
      if (mounted) await _openWhatsApp(rest.first, rest.skip(1).toList(), templates);
    }
  }

  // ------------------------------------------------------------------ SMS, all at once

  Future<void> _sendAllSms(List<_QueueItem> items, MessageTemplates templates) async {
    final app = context.app;
    if (_sms != SmsStatus.granted) {
      final ok = await Sms.request();
      if (!mounted) return;
      setState(() => _sms = ok ? SmsStatus.granted : SmsStatus.denied);
      if (!ok) {
        BToast.show(context, 'Allow SMS for Gymdesk to send reminders automatically.');
        return;
      }
    }
    final go = await bConfirm(
      context,
      title: 'Send ${items.length} ${items.length == 1 ? 'reminder' : 'reminders'} by SMS?',
      message: 'They go out from this phone\'s SIM right away, one after another, without opening any app. '
          'Your SMS package or normal SMS charges apply.',
      confirmLabel: 'Send ${items.length} SMS',
    );
    if (!go || !mounted) return;
    final progress = ValueNotifier<(int, String)>((0, ''));
    var stopped = false;
    final failures = <String>[];
    var sent = 0;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Sending reminders'),
          content: ValueListenableBuilder<(int, String)>(
            valueListenable: progress,
            builder: (_, v, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LinearProgressIndicator(value: items.isEmpty ? null : v.$1 / items.length),
                const SizedBox(height: Gap.md),
                Text('${v.$1} of ${items.length} done${v.$2.isEmpty ? '' : '\n${v.$2}'}'),
              ],
            ),
          ),
          actions: [TextButton(onPressed: () => stopped = true, child: const Text('Stop'))],
        ),
      ),
    );
    for (final item in items) {
      if (stopped) break;
      progress.value = (progress.value.$1, 'Sending to ${item.member.nameWithId}…');
      final error = await Sms.send(phone: item.member.member.phone, countryCode: app.gym.value.countryCode, text: _text(item, templates));
      if (error == null) {
        sent++;
        await app.repo.recordMessage(item.member.id, item.kind, dueRef: ymd(item.member.due));
      } else {
        failures.add('${item.member.nameWithId}: $error');
      }
      progress.value = (progress.value.$1 + 1, '');
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    progress.dispose();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(failures.isEmpty ? 'All $sent sent' : 'Sent $sent of ${items.length}'),
        content: Text(
          [
            if (stopped) 'Stopped before the end. The rest are still in the list.',
            if (failures.isNotEmpty) 'Not sent:\n${failures.join('\n')}',
            if (failures.isEmpty && !stopped) 'Each member got their reminder by SMS. They will not be reminded again for this fee.',
          ].join('\n\n'),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.basalt;
    final title = widget.winBack ? 'Members at risk' : 'Send reminders';
    return Live<Outreach>(
      load: Outreach.load,
      builder: (context, o) {
        final items = _items(o);
        final withPhone = items.where((i) => i.member.member.phone.trim().isNotEmpty).toList();
        final noPhone = items.where((i) => i.member.member.phone.trim().isEmpty).toList();
        final smsPossible = _sms != SmsStatus.unsupported;
        final bottom = withPhone.isEmpty
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (smsPossible) ...[
                    BButton(
                      label: 'Send all ${withPhone.length} by SMS',
                      icon: Icons.sms_outlined,
                      expand: true,
                      onPressed: () => _sendAllSms(withPhone, o.templates),
                    ),
                    const SizedBox(height: Gap.sm),
                  ],
                  BButton(
                    label: 'One by one on WhatsApp',
                    icon: Icons.chat_outlined,
                    variant: smsPossible ? BButtonVariant.secondary : BButtonVariant.primary,
                    expand: true,
                    onPressed: () => _openWhatsApp(withPhone.first, withPhone.skip(1).toList(), o.templates),
                  ),
                ],
              );
        return SubPage(
          title: title,
          bottom: bottom,
          actions: [
            IconButton(
              tooltip: 'Reminder messages and schedule',
              icon: const Icon(Icons.tune_rounded),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TemplatesScreen())),
            ),
          ],
          children: [
            Text(
              widget.winBack
                  ? 'Members who stopped coming (no visit for 10+ days) or barely visit with their fee due this week. A friendly message often brings them back.'
                  : _scheduleText(o.schedule),
              style: BasaltType.caption.copyWith(color: p.textMuted),
            ),
            if (withPhone.isNotEmpty) ...[
              const SizedBox(height: Gap.sm),
              Text(
                smsPossible
                    ? 'SMS goes to everyone automatically. WhatsApp does not let any app send messages by itself, so for WhatsApp each chat opens with the message ready and you press Send.'
                    : 'WhatsApp does not let any app send messages by itself, so each chat opens with the message ready and you press Send.',
                style: BasaltType.caption.copyWith(color: p.textMuted),
              ),
            ],
            const SizedBox(height: Gap.md),
            if (items.isEmpty)
              BEmptyState(
                icon: widget.winBack ? Icons.favorite_border_rounded : Icons.mark_chat_read_outlined,
                title: widget.winBack ? 'Nobody at risk right now' : 'All caught up',
                message: widget.winBack ? 'Everyone has visited recently.' : 'Nobody needs a reminder today. Reminders already sent are not repeated.',
              ),
            if (withPhone.isNotEmpty)
              BGroup(children: [
                for (final i in withPhone)
                  BListRow(
                    leading: Avatar(i.member.name, size: 36, color: statusColor(context, i.member)),
                    title: i.member.nameWithId,
                    subtitle: _subtitle(i, o),
                    maxSubtitleLines: 2,
                    onTap: () => openMember(context, i.member.id),
                    trailing: IconButton(
                      tooltip: 'Send to ${i.member.name} on WhatsApp',
                      icon: Icon(Icons.chat_outlined, color: p.accent),
                      onPressed: () => _openWhatsApp(i, const [], o.templates),
                    ),
                  ),
              ]),
            if (noPhone.isNotEmpty) ...[
              BSectionTitle('No phone number (${noPhone.length})'),
              BGroup(children: [
                for (final i in noPhone)
                  BListRow(
                    leading: Avatar(i.member.name, size: 36, color: p.textFaint),
                    title: i.member.nameWithId,
                    subtitle: 'Add a number to send messages',
                    chevron: true,
                    onTap: () => openMember(context, i.member.id),
                  ),
              ]),
            ],
          ],
        );
      },
    );
  }

  String _subtitle(_QueueItem i, Outreach o) {
    final last = o.log.last(i.member.id);
    final sent = last == null ? '' : ' · last message ${_ago(last.at, i.member.today)}';
    return '${i.detail}$sent';
  }

  static String _ago(DateTime at, DateTime today) {
    final d = daysBetween(dateOnly(at), today);
    return d == 0 ? 'today' : (d == 1 ? 'yesterday' : '$d days ago');
  }

  static String _scheduleText(ReminderSchedule s) {
    final before = s.daysBefore == 0 ? 'on the due day' : '${s.daysBefore} ${s.daysBefore == 1 ? 'day' : 'days'} before the due date, on the day';
    return 'Reminders go out $before, and every ${s.overdueEvery} days while a fee is overdue. Each one is listed once; after you send it, it leaves this list.';
  }
}

// =============================================================================================
// Templates and schedule
// =============================================================================================

class TemplatesScreen extends StatefulWidget {
  const TemplatesScreen({super.key});

  @override
  State<TemplatesScreen> createState() => _TemplatesScreenState();
}

class _TemplatesScreenState extends State<TemplatesScreen> {
  MessageTemplates? _t;
  ReminderSchedule? _s;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_t == null) _load();
  }

  Future<void> _load() async {
    final repo = context.app.repo;
    final t = await repo.templates();
    final s = await repo.reminderSchedule();
    if (mounted) {
      setState(() {
        _t = t;
        _s = s;
      });
    }
  }

  Future<void> _saveTemplates(MessageTemplates t) async {
    setState(() => _t = t);
    await attempt(context, () => context.app.repo.setTemplates(t));
  }

  Future<void> _saveSchedule(ReminderSchedule s) async {
    setState(() => _s = s);
    await attempt(context, () => context.app.repo.setReminderSchedule(s));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.basalt;
    final t = _t;
    final s = _s;
    if (t == null || s == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return SubPage(
      title: 'Reminder messages',
      children: [
        const BSectionTitle('Schedule'),
        BCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Remind before the due date', style: BasaltType.bodyStrong.copyWith(color: p.text)),
              const SizedBox(height: Gap.sm),
              Wrap(spacing: Gap.sm, runSpacing: Gap.sm, children: [
                for (final d in ReminderSchedule.daysBeforeOptions)
                  BChip(
                    label: d == 0 ? 'No' : '$d ${d == 1 ? 'day' : 'days'}',
                    selected: s.daysBefore == d,
                    onTap: () => _saveSchedule(ReminderSchedule(daysBefore: d, overdueEvery: s.overdueEvery)),
                  ),
              ]),
              const SizedBox(height: Gap.lg),
              Text('While overdue, remind again every', style: BasaltType.bodyStrong.copyWith(color: p.text)),
              const SizedBox(height: Gap.sm),
              Wrap(spacing: Gap.sm, runSpacing: Gap.sm, children: [
                for (final d in ReminderSchedule.overdueEveryOptions)
                  BChip(
                    label: '$d days',
                    selected: s.overdueEvery == d,
                    onTap: () => _saveSchedule(ReminderSchedule(daysBefore: s.daysBefore, overdueEvery: d)),
                  ),
              ]),
            ],
          ),
        ),
        const BSectionTitle('Language'),
        Wrap(spacing: Gap.sm, runSpacing: Gap.sm, children: [
          for (final l in TemplateLanguage.values) BChip(label: l.label, selected: t.language == l, onTap: () => _saveTemplates(t.withLanguage(l))),
        ]),
        const SizedBox(height: Gap.sm),
        Text(
          'Tap a message to edit it. Words in braces are filled in for each member: ${templatePlaceholders.keys.join(' ')}',
          style: BasaltType.caption.copyWith(color: p.textMuted),
        ),
        for (final k in MessageKind.values) ...[
          BSectionTitle(k.label),
          BCard(
            onTap: () => _edit(k, t),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  t.text(k),
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  textDirection: t.language == TemplateLanguage.urdu ? TextDirection.rtl : TextDirection.ltr,
                  style: BasaltType.body.copyWith(color: p.text, fontSize: 14),
                ),
                if (t.isEdited(k)) ...[
                  const SizedBox(height: Gap.sm),
                  Text('Edited', style: BasaltType.caption.copyWith(color: p.accent)),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _edit(MessageKind kind, MessageTemplates t) async {
    final controller = TextEditingController(text: t.text(kind));
    final result = await showSheet<String>(
      context,
      title: kind.label,
      builder: (ctx) {
        final p = ctx.basalt;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('template-text'),
              controller: controller,
              maxLines: 10,
              minLines: 5,
              textDirection: t.language == TemplateLanguage.urdu ? TextDirection.rtl : TextDirection.ltr,
            ),
            const SizedBox(height: Gap.sm),
            Wrap(spacing: Gap.xs, runSpacing: Gap.xs, children: [
              for (final e in templatePlaceholders.entries)
                ActionChip(
                  label: Text(e.key),
                  tooltip: e.value,
                  onPressed: () {
                    final sel = controller.selection;
                    final at = sel.isValid ? sel.start : controller.text.length;
                    final end = sel.isValid ? sel.end : controller.text.length;
                    controller.value = TextEditingValue(
                      text: controller.text.replaceRange(at, end, e.key),
                      selection: TextSelection.collapsed(offset: at + e.key.length),
                    );
                  },
                ),
            ]),
            const SizedBox(height: Gap.md),
            Text('Words in braces are filled in for each member.', style: BasaltType.caption.copyWith(color: p.textMuted)),
            const SizedBox(height: Gap.lg),
            Row(children: [
              Expanded(
                child: BButton(
                  label: 'Use default',
                  variant: BButtonVariant.secondary,
                  expand: true,
                  onPressed: () => Navigator.of(ctx).pop(''),
                ),
              ),
              const SizedBox(width: Gap.sm),
              Expanded(child: BButton(label: 'Save', icon: Icons.check_rounded, expand: true, onPressed: () => Navigator.of(ctx).pop(controller.text))),
            ]),
          ],
        );
      },
    );
    controller.dispose();
    if (result == null) return;
    await _saveTemplates(t.withText(kind, result.isEmpty ? null : result));
  }
}
