import 'dart:async';
import 'dart:io';
import 'package:drift/drift.dart'
    show BooleanExpressionOperators, ComparableExpr, Value;
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:money_flow/core/database/database.dart';
import 'package:money_flow/core/formatting/formatters.dart';
import 'package:money_flow/core/providers/balance_visibility_provider.dart';
import 'package:money_flow/data/services/daily_reminder_scheduler.dart';
import 'package:money_flow/data/services/daily_reminder_templates.dart';
import 'package:money_flow/data/services/in_app_notification_service.dart';
import 'package:money_flow/data/services/security_service.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

/// Event saat pengguna mengetuk notifikasi pengingat harian.
final openTodaySheetRequestProvider = StateProvider<int>((ref) => 0);

/// Menentukan nama zona waktu lokal perangkat berdasarkan offset UTC saat ini.
/// Mendukung penuh WIB (UTC+7), WITA (UTC+8), WIT (UTC+9), dan offset global.
String resolveDeviceTimezoneName(Duration offset) {
  final totalMinutes = offset.inMinutes;
  switch (totalMinutes) {
    case 420: // UTC+7 WIB
      return 'Asia/Jakarta';
    case 480: // UTC+8 WITA
      return 'Asia/Makassar';
    case 540: // UTC+9 WIT
      return 'Asia/Jayapura';
    default:
      final hours = offset.inHours;
      if (offset.inMinutes == hours * 60 && hours >= -12 && hours <= 14) {
        if (hours == 0) return 'UTC';
        // Konvensi POSIX Etc/GMT: tanda kebalikan dari offset UTC.
        return hours > 0 ? 'Etc/GMT-$hours' : 'Etc/GMT+${hours.abs()}';
      }
      return 'UTC';
  }
}

/// Pengaturan pengingat harian yang tersimpan di tabel `settings`.
class DailyReminderSettings {
  final bool enabled;
  final int hour;
  final int minute;

  const DailyReminderSettings({
    this.enabled = true,
    this.hour = 18,
    this.minute = 0,
  });

  DailyReminderSettings copyWith({
    bool? enabled,
    int? hour,
    int? minute,
  }) {
    return DailyReminderSettings(
      enabled: enabled ?? this.enabled,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
    );
  }
}

/// Service pengingat lokal Android untuk:
/// 1) Tagihan jatuh tempo (H-7, H-3, H-1, H-0 pukul 09.00)
/// 2) Pengingat harian (default pukul 18.00 waktu lokal perangkat) dengan rotasi 10 template.
///
/// Menggunakan penjadwalan tidak-tepat (`inexactAllowWhileIdle`) agar tidak memerlukan
/// izin alarm tepat (`SCHEDULE_EXACT_ALARM`). Catatan: penghemat baterai vendor Android
/// dapat menunda notifikasi beberapa menit.
class NotificationService {
  final FlutterLocalNotificationsPlugin _notificationsPlugin;
  final Ref? _ref;
  final DailyReminderRotator _rotator;
  bool _isInitialized = false;
  Timer? _dailySyncDebounce;

  static const String dailyChannelId = 'daily_reminder_channel';
  static const String dailyChannelName = 'Pengingat harian';
  static const String dailyChannelDescription =
      'Pengingat harian sore untuk mengecek catatan keuangan Money Flow';

  static const String keyDailyEnabled = 'setting_daily_reminder_enabled';
  static const String keyDailyHour = 'setting_daily_reminder_hour';
  static const String keyDailyMinute = 'setting_daily_reminder_minute';
  static const String keyRotationState = 'daily_reminder_rotation_state';
  static const int rollingWindowDays = 14;
  static const String dailyPayload = 'daily_today_sheet';
  static const int sampleNotificationId = 900000001;

  NotificationService({
    FlutterLocalNotificationsPlugin? plugin,
    Ref? ref,
    DailyReminderRotator? rotator,
  })  : _notificationsPlugin = plugin ?? FlutterLocalNotificationsPlugin(),
        _ref = ref,
        _rotator = rotator ?? DailyReminderRotator();

  /// Inisialisasi notifikasi lokal dan zona waktu perangkat.
  Future<void> init() async {
    if (_isInitialized) return;

    try {
      tz.initializeTimeZones();
      final tzName = resolveDeviceTimezoneName(DateTime.now().timeZoneOffset);
      try {
        tz.setLocalLocation(tz.getLocation(tzName));
      } catch (_) {
        tz.setLocalLocation(tz.UTC);
      }

      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidSettings);

      await _notificationsPlugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: _handleNotificationResponse,
      );

      // Pastikan channel terpisah "Pengingat harian" dibuat (Android 8+)
      if (Platform.isAndroid) {
        final androidImpl =
            _notificationsPlugin.resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>();
        await androidImpl?.createNotificationChannel(
          const AndroidNotificationChannel(
            dailyChannelId,
            dailyChannelName,
            description: dailyChannelDescription,
            importance: Importance.defaultImportance,
          ),
        );
      }

      // Tangani cold-start jika aplikasi dibuka dari ketukan notifikasi
      final launchDetails =
          await _notificationsPlugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true &&
          launchDetails?.notificationResponse != null) {
        _handleNotificationResponse(launchDetails!.notificationResponse!);
      }

      _isInitialized = true;
    } catch (e) {
      debugPrint('NotificationService init error: $e');
    }
  }

  void _handleNotificationResponse(NotificationResponse response) {
    final payload = response.payload;
    debugPrint('Notification clicked: $payload');
    if (payload == dailyPayload && _ref != null) {
      final current = _ref.read(openTodaySheetRequestProvider);
      _ref.read(openTodaySheetRequestProvider.notifier).state = current + 1;
    }
  }

  /// Cek apakah izin notifikasi sistem aktif.
  Future<bool> areNotificationsEnabled() async {
    if (!Platform.isAndroid) return true;
    try {
      if (!_isInitialized) await init();
      final androidImpl =
          _notificationsPlugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      final enabled = await androidImpl?.areNotificationsEnabled();
      return enabled ?? false;
    } catch (e) {
      debugPrint('areNotificationsEnabled error: $e');
      return false;
    }
  }

  /// Minta izin notifikasi Android 13+ (POST_NOTIFICATIONS) secara kontekstual.
  Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return false;

    try {
      if (!_isInitialized) await init();
      final androidImplementation =
          _notificationsPlugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();

      if (androidImplementation != null) {
        final granted =
            await androidImplementation.requestNotificationsPermission();
        return granted ?? false;
      }
    } catch (e) {
      debugPrint('Notification permission error: $e');
    }
    return false;
  }

  // ============================================================
  // PENGATURAN & PENJADWALAN PENGINGAT HARIAN (BAGIAN A)
  // ============================================================

  Future<DailyReminderSettings> loadDailyReminderSettings() async {
    final db = _ref?.read(databaseProvider);
    if (db == null) return const DailyReminderSettings();

    final enabledStr = (await _getSetting(db, keyDailyEnabled))?.value;
    final hourStr = (await _getSetting(db, keyDailyHour))?.value;
    final minuteStr = (await _getSetting(db, keyDailyMinute))?.value;

    final enabled = enabledStr == null ? true : enabledStr != 'false';
    final hour = int.tryParse(hourStr ?? '') ?? 18;
    final minute = int.tryParse(minuteStr ?? '') ?? 0;

    return DailyReminderSettings(
      enabled: enabled,
      hour: hour.clamp(0, 23),
      minute: minute.clamp(0, 59),
    );
  }

  Future<void> saveDailyReminderSettings(DailyReminderSettings settings) async {
    final db = _ref?.read(databaseProvider);
    if (db == null) return;

    await _setSetting(
      db,
      keyDailyEnabled,
      settings.enabled ? 'true' : 'false',
      'Status aktif pengingat harian jam 18.00',
    );
    await _setSetting(
      db,
      keyDailyHour,
      settings.hour.toString(),
      'Jam pengingat harian',
    );
    await _setSetting(
      db,
      keyDailyMinute,
      settings.minute.toString(),
      'Menit pengingat harian',
    );

    if (!settings.enabled) {
      await cancelAllDailyReminders();
    } else {
      await syncDailyReminders();
    }
  }

  /// Jadwalkan sinkronisasi pengingat harian dengan debounce agar hemat saat data berubah beruntun.
  void scheduleDailyReminderSync(
      {Duration delay = const Duration(milliseconds: 500)}) {
    _dailySyncDebounce?.cancel();
    _dailySyncDebounce = Timer(delay, () {
      syncDailyReminders();
    });
  }

  /// Batalkan seluruh jadwal pengingat harian (jendela lampau & masa depan) tanpa menyentuh notifikasi tagihan.
  Future<void> cancelAllDailyReminders() async {
    try {
      if (!_isInitialized) await init();
      final now = DateTime.now();
      // Bersihkan jendela aman -7 s/d +30 hari agar tidak ada notifikasi yatim
      for (var i = -7; i <= 30; i++) {
        final d = DateTime(now.year, now.month, now.day + i);
        await _notificationsPlugin.cancel(dailyReminderNotificationId(d));
      }
      debugPrint('Cancelled all scheduled daily reminders.');
    } catch (e) {
      debugPrint('Error cancelling daily reminders: $e');
    }
  }

  /// Sinkronkan jendela bergulir 14 hari pengingat harian beserta rotasi persisten & konteks data nyata.
  Future<void> syncDailyReminders({DateTime? nowOverride}) async {
    final db = _ref?.read(databaseProvider);
    if (db == null) return;

    try {
      if (!_isInitialized) await init();

      final settings = await loadDailyReminderSettings();
      if (!settings.enabled) {
        await cancelAllDailyReminders();
        return;
      }

      final now = nowOverride ?? DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final startDate = computeDailyReminderStartDate(
        now: now,
        hour: settings.hour,
        minute: settings.minute,
      );

      final windowDates = List<DateTime>.generate(
        rollingWindowDays,
        (index) =>
            DateTime(startDate.year, startDate.month, startDate.day + index),
      );

      // Pastikan tanggal hari ini tetap memiliki entri rotasi untuk layar Notifikasi in-app
      final datesToAssign = <DateTime>[today, ...windowDates];

      // Muat & perbarui state rotasi persisten
      final rawState = (await _getSetting(db, keyRotationState))?.value;
      final currentState = DailyReminderRotationState.fromJsonString(rawState);
      final nextState = _rotator.assignForDates(currentState, datesToAssign);
      await _setSetting(
        db,
        keyRotationState,
        nextState.toJsonString(),
        'Pemetaan rotasi shuffle-bag pengingat harian',
      );

      // Muat data nyata untuk baris konteks & status privasi
      final bills = await db.select(db.bills).get();
      final plans = await db.select(db.purchasePlans).get();
      final endOfToday =
          DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
      final allTxnsToday = await (db.select(db.transactions)
            ..where((t) =>
                t.date.isBiggerOrEqualValue(today) &
                t.date.isSmallerOrEqualValue(endOfToday))
            ..limit(1))
          .get();

      final hideBalance = _ref!.read(balanceVisibilityProvider);
      final appLockEnabled =
          await _ref.read(securityServiceProvider).isPinEnabled();
      final isPrivacyMode = hideBalance || appLockEnabled;

      final contextData = DailyReminderContextData(
        bills: bills,
        activePlans: plans,
        hasTransactionToday: allTxnsToday.isNotEmpty,
        isPrivacyMode: isPrivacyMode,
      );

      // Jika jam hari ini sudah lewat, batalkan ID hari ini jika masih tersisa
      if (startDate.isAfter(today)) {
        await _notificationsPlugin.cancel(dailyReminderNotificationId(today));
      }

      // Sinkronkan juga item hari ini ke layar Notifikasi dalam aplikasi
      final todayTemplateId = nextState.scheduleMap[formatDateKey(today)] ?? 1;
      final todayTemplate = findDailyReminderTemplate(todayTemplateId);
      final todayContextLines = buildDailyReminderContextLines(
        targetDate: today,
        isToday: true,
        data: contextData,
      );
      final todayBody =
          composeDailyReminderBody(todayTemplate, todayContextLines);
      await _ref.read(inAppNotificationsProvider.notifier).upsertDailyReminder(
            id: dailyReminderInAppKey(today),
            title: todayTemplate.title,
            message: todayBody,
            scheduledTime: DateTime(today.year, today.month, today.day,
                settings.hour, settings.minute),
          );

      // Jadwalkan jendela bergulir 14 hari ke depan
      for (final date in windowDates) {
        final key = formatDateKey(date);
        final templateId = nextState.scheduleMap[key] ?? 1;
        final template = findDailyReminderTemplate(templateId);
        final isToday = date.year == today.year &&
            date.month == today.month &&
            date.day == today.day;

        final contextLines = buildDailyReminderContextLines(
          targetDate: date,
          isToday: isToday,
          data: contextData,
        );
        final body = composeDailyReminderBody(template, contextLines);

        final targetLocal = DateTime(
          date.year,
          date.month,
          date.day,
          settings.hour,
          settings.minute,
        );
        final scheduledTZ = tz.TZDateTime(
          tz.local,
          targetLocal.year,
          targetLocal.month,
          targetLocal.day,
          targetLocal.hour,
          targetLocal.minute,
        );

        final details = NotificationDetails(
          android: AndroidNotificationDetails(
            dailyChannelId,
            dailyChannelName,
            channelDescription: dailyChannelDescription,
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            visibility: NotificationVisibility.private,
            styleInformation: BigTextStyleInformation(body),
            icon: '@mipmap/ic_launcher',
          ),
        );

        final notifId = dailyReminderNotificationId(date);
        await _notificationsPlugin.zonedSchedule(
          notifId,
          template.title,
          body,
          scheduledTZ,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: dailyPayload,
        );
      }

      debugPrint(
        'Synced $rollingWindowDays daily reminders starting $startDate at '
        '${settings.hour.toString().padLeft(2, '0')}:${settings.minute.toString().padLeft(2, '0')} '
        '(privacy=$isPrivacyMode, tz=${tz.local.name}).',
      );
    } catch (e) {
      debugPrint('Error syncing daily reminders: $e');
    }
  }

  /// Kirim contoh notifikasi pengingat harian sekarang untuk uji dari Pengaturan.
  Future<bool> sendSampleDailyReminder() async {
    final db = _ref?.read(databaseProvider);
    if (db == null) return false;

    try {
      if (!_isInitialized) await init();
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      final rawState = (await _getSetting(db, keyRotationState))?.value;
      final currentState = DailyReminderRotationState.fromJsonString(rawState);
      final nextState = _rotator.assignForDates(currentState, [today]);
      final templateId = nextState.scheduleMap[formatDateKey(today)] ?? 1;
      final template = findDailyReminderTemplate(templateId);

      final bills = await db.select(db.bills).get();
      final plans = await db.select(db.purchasePlans).get();
      final endOfToday =
          DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
      final allTxnsToday = await (db.select(db.transactions)
            ..where((t) =>
                t.date.isBiggerOrEqualValue(today) &
                t.date.isSmallerOrEqualValue(endOfToday))
            ..limit(1))
          .get();

      final hideBalance = _ref!.read(balanceVisibilityProvider);
      final appLockEnabled =
          await _ref.read(securityServiceProvider).isPinEnabled();
      final isPrivacyMode = hideBalance || appLockEnabled;

      final contextLines = buildDailyReminderContextLines(
        targetDate: today,
        isToday: true,
        data: DailyReminderContextData(
          bills: bills,
          activePlans: plans,
          hasTransactionToday: allTxnsToday.isNotEmpty,
          isPrivacyMode: isPrivacyMode,
        ),
      );
      final body = composeDailyReminderBody(template, contextLines);

      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          dailyChannelId,
          dailyChannelName,
          channelDescription: dailyChannelDescription,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          visibility: NotificationVisibility.private,
          styleInformation: BigTextStyleInformation(body),
          icon: '@mipmap/ic_launcher',
        ),
      );

      await _notificationsPlugin.show(
        sampleNotificationId,
        template.title,
        body,
        details,
        payload: dailyPayload,
      );
      return true;
    } catch (e) {
      debugPrint('Error sending sample daily reminder: $e');
      return false;
    }
  }

  // ============================================================
  // PENGINGAT TAGIHAN (H-7, H-3, H-1, H-0)
  // ============================================================

  /// ID deterministik: (billId * 10) + offsetIndex
  /// Memastikan id stabil dan tidak bertabrakan (offset 7->1, 3->2, 1->3, 0->4)
  int getDeterministicNotificationId(int billId, int offsetDays) {
    int subIndex;
    switch (offsetDays) {
      case 7:
        subIndex = 1;
        break;
      case 3:
        subIndex = 2;
        break;
      case 1:
        subIndex = 3;
        break;
      default:
        subIndex = 4;
        break;
    }
    return 100000 + ((billId % 80000) * 10) + subIndex;
  }

  /// Jadwalkan pengingat tagihan pada H-7, H-3, H-1, dan hari H (pukul 09:00 pagi)
  Future<void> scheduleBillReminder(Bill bill) async {
    if (!_isInitialized) await init();

    // Jika tagihan sudah lunas atau nonaktif, batalkan semua pengingat terkait
    if (bill.status == BillStatus.paid || !bill.isActive) {
      await cancelBillReminder(bill.id);
      scheduleDailyReminderSync();
      return;
    }

    try {
      final now = DateTime.now();
      const offsets = [7, 3, 1, 0];
      final due = bill.dueDate;

      for (final offset in offsets) {
        final notifId = getDeterministicNotificationId(bill.id, offset);
        final targetDate =
            DateTime(due.year, due.month, due.day - offset, 9, 0);

        // Lewati pengingat yang waktunya sudah lewat
        if (targetDate.isBefore(now)) {
          continue;
        }

        final scheduledTZ = tz.TZDateTime.from(targetDate, tz.local);

        String title;
        String body;
        final formattedAmount = formatRupiah(bill.amount);

        if (offset == 0) {
          title = 'Tagihan Jatuh Tempo Hari Ini';
          body = '${bill.name} sebesar $formattedAmount jatuh tempo hari ini';
        } else if (offset == 1) {
          title = 'Tagihan Jatuh Tempo Besok';
          body = '${bill.name} sebesar $formattedAmount jatuh tempo besok.';
        } else {
          title = 'Pengingat Tagihan: ${bill.name}';
          body =
              'Tagihan ${bill.name} sebesar $formattedAmount jatuh tempo $offset hari lagi.';
        }

        const androidDetails = AndroidNotificationDetails(
          'bills_reminder_channel',
          'Pengingat Tagihan',
          channelDescription: 'Pengingat jatuh tempo tagihan Money Flow',
          importance: Importance.high,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
        );

        const details = NotificationDetails(android: androidDetails);

        await _notificationsPlugin.zonedSchedule(
          notifId,
          title,
          body,
          scheduledTZ,
          details,
          androidScheduleMode: AndroidScheduleMode.inexact,
          payload: 'bill_${bill.id}',
        );

        debugPrint(
            'Scheduled reminder #$notifId for bill #${bill.id} (H-$offset) at $scheduledTZ');
      }
      scheduleDailyReminderSync();
    } catch (e) {
      debugPrint('Gagal menjadwalkan notifikasi tagihan #${bill.id}: $e');
    }
  }

  /// Batalkan seluruh pengingat untuk satu tagihan (H-7, H-3, H-1, H-0)
  Future<void> cancelBillReminder(int billId) async {
    try {
      if (!_isInitialized) await init();
      const offsets = [7, 3, 1, 0];
      for (final offset in offsets) {
        final notifId = getDeterministicNotificationId(billId, offset);
        await _notificationsPlugin.cancel(notifId);
      }
      debugPrint('Cancelled all scheduled notifications for bill #$billId');
    } catch (e) {
      debugPrint('Error cancelling notifications for bill #$billId: $e');
    }
  }

  /// Sinkronkan seluruh jadwal notifikasi sistem & notifikasi in-app
  Future<void> syncAllBillReminders(List<Bill> bills) async {
    for (final b in bills) {
      if (b.isActive && b.status != BillStatus.paid) {
        await scheduleBillReminder(b);
      } else {
        await cancelBillReminder(b.id);
      }
    }

    // Sinkronkan juga daftar notifikasi dalam aplikasi jika ref tersedia
    if (_ref != null) {
      await _ref.read(inAppNotificationsProvider.notifier).syncWithBills(bills);
    }

    scheduleDailyReminderSync();
  }

  // Helper SQLite Settings
  Future<Setting?> _getSetting(AppDatabase db, String key) {
    return (db.select(db.settings)..where((s) => s.key.equals(key)))
        .getSingleOrNull();
  }

  Future<void> _setSetting(
    AppDatabase db,
    String key,
    String value,
    String description,
  ) async {
    final existing = await _getSetting(db, key);
    if (existing == null) {
      await db.into(db.settings).insert(
            SettingsCompanion.insert(
              key: key,
              value: Value(value),
              description: Value(description),
            ),
          );
    } else {
      await (db.update(db.settings)..where((s) => s.key.equals(key))).write(
        SettingsCompanion(
          value: Value(value),
          description: Value(description),
          updatedAt: Value(DateTime.now()),
        ),
      );
    }
  }

  void dispose() {
    _dailySyncDebounce?.cancel();
  }
}

final notificationServiceProvider = Provider<NotificationService>((ref) {
  final service = NotificationService(ref: ref);
  ref.onDispose(service.dispose);
  return service;
});
