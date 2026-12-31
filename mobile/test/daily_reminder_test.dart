import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_flow/core/database/database.dart';
import 'package:money_flow/data/services/daily_reminder_scheduler.dart';
import 'package:money_flow/data/services/daily_reminder_templates.dart';
import 'package:money_flow/data/services/in_app_notification_service.dart';
import 'package:money_flow/data/services/notification_service.dart';

void main() {
  group('DailyReminderTemplates', () {
    test('has exactly 10 templates with unique IDs 1..10', () {
      expect(dailyReminderTemplates.length, 10);
      final ids = dailyReminderTemplates.map((t) => t.id).toSet();
      expect(ids, {1, 2, 3, 4, 5, 6, 7, 8, 9, 10});
    });

    test('contains no emoji, exclamation marks, or unfilled placeholders', () {
      final emojiRegex = RegExp(
        r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]',
        unicode: true,
      );
      final placeholderRegex = RegExp(r'\{[^}]+\}|\[[^\]]+\]');

      for (final t in dailyReminderTemplates) {
        expect(t.title.trim().isNotEmpty, isTrue);
        expect(t.body.trim().isNotEmpty, isTrue);
        expect(t.title.contains('!'), isFalse,
            reason: 'Title #${t.id} must not contain "!"');
        expect(t.body.contains('!'), isFalse,
            reason: 'Body #${t.id} must not contain "!"');
        expect(emojiRegex.hasMatch(t.title), isFalse,
            reason: 'Title #${t.id} must not contain emoji');
        expect(emojiRegex.hasMatch(t.body), isFalse,
            reason: 'Body #${t.id} must not contain emoji');
        expect(placeholderRegex.hasMatch(t.title), isFalse,
            reason: 'Title #${t.id} must not contain placeholder');
        expect(placeholderRegex.hasMatch(t.body), isFalse,
            reason: 'Body #${t.id} must not contain placeholder');
      }
    });
  });

  group('DailyReminderRotator (1000-day simulation)', () {
    test('never repeats within 3 consecutive days and covers all 10 per cycle',
        () {
      final rotator = DailyReminderRotator(random: Random(42));
      var state = DailyReminderRotationState.initial();
      final start = DateTime(2026, 1, 1);
      final dates = List<DateTime>.generate(
        1000,
        (i) => DateTime(start.year, start.month, start.day + i),
      );

      state = rotator.assignForDates(state, dates);
      final assignedIds =
          dates.map((d) => state.scheduleMap[formatDateKey(d)]!).toList();

      expect(assignedIds.length, 1000);

      // Every 3 consecutive days must use 3 distinct templates (including cycle boundaries)
      for (var i = 0; i <= assignedIds.length - 3; i++) {
        final window = {assignedIds[i], assignedIds[i + 1], assignedIds[i + 2]};
        expect(
          window.length,
          3,
          reason:
              'Duplicate found in 3-day window at index $i: ${assignedIds.sublist(i, i + 3)}',
        );
      }

      // Every 10-day cycle uses all 10 unique templates exactly once
      for (var c = 0; c < 100; c++) {
        final cycle = assignedIds.sublist(c * 10, (c + 1) * 10).toSet();
        expect(
          cycle.length,
          10,
          reason: 'Cycle $c did not contain all 10 unique templates',
        );
      }
    });

    test('rotation state survives JSON serialization and restart', () {
      final rotator = DailyReminderRotator(random: Random(99));
      final firstDates = List<DateTime>.generate(
        10,
        (i) => DateTime(2026, 5, 1 + i),
      );
      final firstState = rotator.assignForDates(
        DailyReminderRotationState.initial(),
        firstDates,
      );

      // Simulate restart via JSON round-trip
      final raw = firstState.toJsonString();
      final restored = DailyReminderRotationState.fromJsonString(raw);

      final nextDates = List<DateTime>.generate(
        10,
        (i) => DateTime(2026, 5, 1 + i),
      );
      final afterRestart = rotator.assignForDates(restored, [
        ...nextDates,
        DateTime(2026, 5, 11),
        DateTime(2026, 5, 12),
      ]);

      // Existing mappings must remain identical
      for (final d in firstDates) {
        final key = formatDateKey(d);
        expect(afterRestart.scheduleMap[key], firstState.scheduleMap[key]);
      }

      // Cycle boundary rule across restart
      final d9 = afterRestart.scheduleMap[formatDateKey(DateTime(2026, 5, 9))]!;
      final d10 =
          afterRestart.scheduleMap[formatDateKey(DateTime(2026, 5, 10))]!;
      final d11 =
          afterRestart.scheduleMap[formatDateKey(DateTime(2026, 5, 11))]!;
      final d12 =
          afterRestart.scheduleMap[formatDateKey(DateTime(2026, 5, 12))]!;
      expect({d9, d10, d11}.length, 3);
      expect({d10, d11, d12}.length, 3);
    });
  });

  group('Scheduling & Timezone helpers', () {
    test('deterministic notification ID is 9 + yyyymmdd', () {
      expect(dailyReminderNotificationId(DateTime(2026, 12, 31)), 920261231);
      expect(dailyReminderNotificationId(DateTime(2027, 1, 5)), 920270105);
    });

    test('starts today when before 18:00, starts tomorrow when at/after 18:00',
        () {
      expect(
        computeDailyReminderStartDate(
          now: DateTime(2026, 12, 31, 17, 59),
          hour: 18,
          minute: 0,
        ),
        DateTime(2026, 12, 31),
      );
      expect(
        computeDailyReminderStartDate(
          now: DateTime(2026, 12, 31, 18, 0),
          hour: 18,
          minute: 0,
        ),
        DateTime(2027, 1, 1),
      );
      expect(
        computeDailyReminderStartDate(
          now: DateTime(2026, 12, 31, 20, 30),
          hour: 18,
          minute: 0,
        ),
        DateTime(2027, 1, 1),
      );
    });

    test('resolves WIB, WITA, WIT timezones accurately', () {
      expect(
        resolveDeviceTimezoneName(const Duration(hours: 7)),
        'Asia/Jakarta',
      );
      expect(
        resolveDeviceTimezoneName(const Duration(hours: 8)),
        'Asia/Makassar',
      );
      expect(
        resolveDeviceTimezoneName(const Duration(hours: 9)),
        'Asia/Jayapura',
      );
    });
  });

  group('Context lines & Privacy mode', () {
    Bill makeBill(int id, String name, int amount, DateTime dueDate) {
      final now = DateTime(2026, 12, 31);
      return Bill(
        id: id,
        uuid: 'b-$id',
        name: name,
        amount: amount,
        dueDate: dueDate,
        frequency: BillFrequency.monthly,
        isRecurring: false,
        status: BillStatus.dueSoon,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      );
    }

    PurchasePlan makePlan(int id, String name, int target) {
      final now = DateTime(2026, 12, 31);
      return PurchasePlan(
        id: id,
        uuid: 'p-$id',
        name: name,
        targetAmount: target,
        allocatedAmount: 0,
        priority: PlanPriority.medium,
        status: PlanStatus.active,
        createdAt: now,
        updatedAt: now,
      );
    }

    test('limits context to 2 lines and shows max 2 bill names + extra count',
        () {
      final today = DateTime(2026, 12, 31);
      final lines = buildDailyReminderContextLines(
        targetDate: today,
        isToday: true,
        data: DailyReminderContextData(
          bills: [
            makeBill(1, 'Listrik', 300000, today),
            makeBill(2, 'Internet', 350000, today),
            makeBill(3, 'Air', 100000, today),
          ],
          activePlans: [
            makePlan(1, 'Sepatu', 400000),
            makePlan(2, 'Tas', 166400),
          ],
          hasTransactionToday: false,
          isPrivacyMode: false,
        ),
      );

      expect(lines.length, 2);
      expect(lines[0],
          'Tagihan jatuh tempo hari ini: Listrik, Internet +1 lainnya.');
      expect(lines[1], contains('Rencana belanja aktif: 2 barang'));
      expect(lines[1], contains('Rp'));
    });

    test('hides nominal Rupiah amounts when privacy mode is active', () {
      final today = DateTime(2026, 12, 31);
      final lines = buildDailyReminderContextLines(
        targetDate: today,
        isToday: true,
        data: DailyReminderContextData(
          bills: [makeBill(1, 'Listrik', 300000, today)],
          activePlans: [makePlan(1, 'Sepatu', 400000)],
          hasTransactionToday: false,
          isPrivacyMode: true,
        ),
      );

      expect(lines.length, 2);
      expect(lines[0], 'Ada 1 tagihan jatuh tempo hari ini.');
      expect(lines[1], 'Rencana belanja aktif: 1 barang.');
      expect(lines.join(' ').contains('Rp'), isFalse);
    });

    test('future dates only include date-exact bill lines', () {
      final tomorrow = DateTime(2027, 1, 1);
      final lines = buildDailyReminderContextLines(
        targetDate: tomorrow,
        isToday: false,
        data: DailyReminderContextData(
          bills: [],
          activePlans: [makePlan(1, 'Sepatu', 400000)],
          hasTransactionToday: false,
          isPrivacyMode: false,
        ),
      );

      expect(lines, isEmpty);
    });

    test('InAppNotificationItem keeps backward compatibility with legacy JSON',
        () {
      final legacy = {
        'id': 'bill_1_h_0',
        'billId': 1,
        'title': 'Tagihan',
        'message': 'Pesan',
        'scheduledTime': '2026-12-31T09:00:00.000',
        'isRead': false,
        'createdAt': '2026-12-31T09:00:00.000',
      };
      final parsed = AppNotificationItem.fromJson(legacy);
      expect(parsed.type, AppNotificationType.bill);
      expect(parsed.billId, 1);
    });
  });
}
