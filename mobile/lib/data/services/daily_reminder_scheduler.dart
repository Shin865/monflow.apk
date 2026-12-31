import 'dart:convert';
import 'dart:math';
import 'package:money_flow/core/database/database.dart';
import 'package:money_flow/core/formatting/formatters.dart';
import 'package:money_flow/data/services/daily_reminder_templates.dart';

/// Format tanggal menjadi kunci `YYYY-MM-DD`.
String formatDateKey(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// ID notifikasi deterministik berbasis tanggal: `9` + `yyyymmdd` (aman 32-bit int).
int dailyReminderNotificationId(DateTime date) {
  final yyyymmdd = (date.year * 10000) + (date.month * 100) + date.day;
  return 900000000 + yyyymmdd;
}

/// Pembuat ID kunci unik notifikasi in-app untuk pengingat harian.
String dailyReminderInAppKey(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return 'daily_$y$m$d';
}

/// State persisten rotasi "shuffle bag" untuk pengingat harian.
///
/// Menjamin:
/// - Setiap siklus 10 hari memakai 10 template berbeda tepat sekali.
/// - Setiap 3 hari berurutan memakai 3 template berbeda (termasuk batas antar-siklus).
/// - Pemetaan tanggal -> templateId tetap konsisten setelah restart/reschedule.
class DailyReminderRotationState {
  /// Pemetaan `YYYY-MM-DD` -> templateId (1..10).
  final Map<String, int> scheduleMap;

  /// Sisa antrean template dalam siklus berjalan.
  final List<int> bagQueue;

  /// 2 template terakhir yang dipakai/dijadwalkan (urutan kronologis, terakhir di akhir).
  final List<int> recentIds;

  /// Riwayat tanggal -> templateId (maks 60 entri terbaru untuk hemat ruang).
  final Map<String, int> history;

  const DailyReminderRotationState._({
    required this.scheduleMap,
    required this.bagQueue,
    required this.recentIds,
    required this.history,
  });

  factory DailyReminderRotationState({
    Map<String, int>? scheduleMap,
    List<int>? bagQueue,
    List<int>? recentIds,
    Map<String, int>? history,
  }) =>
      DailyReminderRotationState._(
        scheduleMap: Map<String, int>.unmodifiable(scheduleMap ?? const {}),
        bagQueue: List<int>.unmodifiable(bagQueue ?? const []),
        recentIds: List<int>.unmodifiable(recentIds ?? const []),
        history: Map<String, int>.unmodifiable(history ?? const {}),
      );

  factory DailyReminderRotationState.initial() {
    return DailyReminderRotationState();
  }

  String toJsonString() {
    return jsonEncode({
      'scheduleMap': scheduleMap,
      'bagQueue': bagQueue,
      'recentIds': recentIds,
      'history': history,
    });
  }

  factory DailyReminderRotationState.fromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) {
      return DailyReminderRotationState.initial();
    }
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final sm = <String, int>{};
      final rawSm = decoded['scheduleMap'];
      if (rawSm is Map) {
        rawSm.forEach((k, v) {
          if (k is String && v is num) sm[k] = v.toInt();
        });
      }
      final hist = <String, int>{};
      final rawHist = decoded['history'];
      if (rawHist is Map) {
        rawHist.forEach((k, v) {
          if (k is String && v is num) hist[k] = v.toInt();
        });
      }
      final bag = <int>[];
      final rawBag = decoded['bagQueue'];
      if (rawBag is List) {
        for (final v in rawBag) {
          if (v is num) bag.add(v.toInt());
        }
      }
      final recent = <int>[];
      final rawRecent = decoded['recentIds'];
      if (rawRecent is List) {
        for (final v in rawRecent) {
          if (v is num) recent.add(v.toInt());
        }
      }
      return DailyReminderRotationState(
        scheduleMap: sm,
        bagQueue: bag,
        recentIds: recent,
        history: hist,
      );
    } catch (_) {
      return DailyReminderRotationState.initial();
    }
  }
}

/// Generator rotasi shuffle-bag deterministik (mendukung [Random] ber-seed).
class DailyReminderRotator {
  final Random _random;
  final List<int> _allTemplateIds;

  DailyReminderRotator({Random? random, List<int>? templateIds})
      : _random = random ?? Random(),
        _allTemplateIds = templateIds ??
            dailyReminderTemplates.map((t) => t.id).toList(growable: false);

  /// Membuat siklus baru berisi semua 10 ID yang diacak.
  ///
  /// Menjamin:
  /// - Elemen ke-0 != 2 elemen terakhir siklus sebelumnya (`prevLast1`, `prevLast2`).
  /// - Elemen ke-1 != elemen terakhir siklus sebelumnya (`prevLast1`).
  List<int> createNextBag(List<int> recentIds) {
    final prevLast1 = recentIds.isNotEmpty ? recentIds.last : null;
    final prevLast2 =
        recentIds.length >= 2 ? recentIds[recentIds.length - 2] : null;

    final ids = List<int>.from(_allTemplateIds);
    for (var attempt = 0; attempt < 200; attempt++) {
      ids.shuffle(_random);
      final okFirst = ids[0] != prevLast1 && ids[0] != prevLast2;
      final okSecond = ids.length < 2 || ids[1] != prevLast1;
      if (okFirst && okSecond) {
        return ids;
      }
    }

    // Fallback deterministik yang pasti valid
    ids.shuffle(_random);
    if (prevLast1 != null || prevLast2 != null) {
      final firstValidIdx = ids.indexWhere(
        (id) => id != prevLast1 && id != prevLast2,
      );
      if (firstValidIdx > 0) {
        final tmp = ids[0];
        ids[0] = ids[firstValidIdx];
        ids[firstValidIdx] = tmp;
      }
      if (ids.length >= 2 && ids[1] == prevLast1) {
        final secondValidIdx =
            ids.indexWhere((id) => id != prevLast1 && id != ids[0]);
        if (secondValidIdx > 1) {
          final tmp = ids[1];
          ids[1] = ids[secondValidIdx];
          ids[secondValidIdx] = tmp;
        }
      }
    }
    return ids;
  }

  /// Pastikan setiap tanggal dalam daftar [dates] memiliki mapping templateId.
  /// Mengembalikan state baru beserta map tanggal -> templateId.
  DailyReminderRotationState assignForDates(
    DailyReminderRotationState current,
    List<DateTime> dates,
  ) {
    final scheduleMap = Map<String, int>.from(current.scheduleMap);
    final history = Map<String, int>.from(current.history);
    final bagQueue = List<int>.from(current.bagQueue);
    final recentIds = List<int>.from(current.recentIds);

    // Urutkan tanggal secara kronologis agar aturan 3 hari berurutan selalu terjaga
    final sortedDates = dates
        .map((d) => DateTime(d.year, d.month, d.day))
        .toList()
      ..sort((a, b) => a.compareTo(b));

    for (final date in sortedDates) {
      final key = formatDateKey(date);
      if (scheduleMap.containsKey(key)) {
        continue;
      }

      if (bagQueue.isEmpty) {
        bagQueue.addAll(createNextBag(recentIds));
      }

      final nextId = bagQueue.removeAt(0);
      scheduleMap[key] = nextId;
      history[key] = nextId;

      recentIds.add(nextId);
      if (recentIds.length > 2) {
        recentIds.removeAt(0);
      }
    }

    // Pangkas entri scheduleMap yang sangat lama (> 30 hari ke belakang)
    if (sortedDates.isNotEmpty) {
      final cutoff = sortedDates.first.subtract(const Duration(days: 30));
      final cutoffKey = formatDateKey(cutoff);
      scheduleMap.removeWhere((k, _) => k.compareTo(cutoffKey) < 0);
    }

    // Pangkas riwayat agar maksimal 90 entri terbaru
    if (history.length > 90) {
      final keys = history.keys.toList()..sort();
      final toRemove = history.length - 90;
      for (var i = 0; i < toRemove; i++) {
        history.remove(keys[i]);
      }
    }

    return DailyReminderRotationState(
      scheduleMap: scheduleMap,
      bagQueue: bagQueue,
      recentIds: recentIds,
      history: history,
    );
  }
}

/// Snapshot konteks data nyata untuk menyusun maksimal 2 baris tambahan notifikasi.
class DailyReminderContextData {
  final List<Bill> bills;
  final List<PurchasePlan> activePlans;
  final bool hasTransactionToday;
  final bool isPrivacyMode; // true jika hideBalance ATAU appLock aktif

  const DailyReminderContextData({
    this.bills = const [],
    this.activePlans = const [],
    this.hasTransactionToday = false,
    this.isPrivacyMode = false,
  });
}

/// Membangun maksimal 2 baris konteks di bawah isi template sesuai urutan prioritas:
/// (a) Tagihan jatuh tempo hari ini / besok
/// (b) Rencana belanja aktif (hanya untuk notifikasi hari ini)
/// (c) Belum ada transaksi tercatat hari ini (hanya untuk notifikasi hari ini)
List<String> buildDailyReminderContextLines({
  required DateTime targetDate,
  required bool isToday,
  required DailyReminderContextData data,
}) {
  final lines = <String>[];
  final targetDay = DateTime(targetDate.year, targetDate.month, targetDate.day);
  final tomorrow = targetDay.add(const Duration(days: 1));

  final unpaidBills = data.bills
      .where((b) => b.isActive && b.status != BillStatus.paid)
      .toList();

  // (a) Tagihan jatuh tempo hari ini atau besok
  final dueToday = unpaidBills.where((b) {
    final d = DateTime(b.dueDate.year, b.dueDate.month, b.dueDate.day);
    return d == targetDay;
  }).toList();

  final dueTomorrow = unpaidBills.where((b) {
    final d = DateTime(b.dueDate.year, b.dueDate.month, b.dueDate.day);
    return d == tomorrow;
  }).toList();

  if (dueToday.isNotEmpty) {
    if (data.isPrivacyMode) {
      lines.add(dueToday.length == 1
          ? 'Ada 1 tagihan jatuh tempo hari ini.'
          : 'Ada ${dueToday.length} tagihan jatuh tempo hari ini.');
    } else {
      final names = dueToday.take(2).map((b) => b.name).join(', ');
      final extra =
          dueToday.length > 2 ? ' +${dueToday.length - 2} lainnya' : '';
      lines.add('Tagihan jatuh tempo hari ini: $names$extra.');
    }
  } else if (dueTomorrow.isNotEmpty) {
    lines.add('Besok ada ${dueTomorrow.length} tagihan jatuh tempo.');
  }

  // Untuk hari-hari ke depan hanya pakai baris yang berasal dari tanggal pasti (tagihan jatuh tempo).
  if (!isToday || lines.length >= 2) {
    return lines.take(2).toList();
  }

  // (b) Rencana belanja aktif
  final activePlans =
      data.activePlans.where((p) => p.status == PlanStatus.active).toList();
  if (activePlans.isNotEmpty && lines.length < 2) {
    final count = activePlans.length;
    if (data.isPrivacyMode) {
      lines.add('Rencana belanja aktif: $count barang.');
    } else {
      final total = activePlans.fold<int>(0, (sum, p) => sum + p.targetAmount);
      lines.add(
          'Rencana belanja aktif: $count barang (${formatRupiah(total)}).');
    }
  }

  // (c) Belum ada transaksi hari ini
  if (!data.hasTransactionToday && lines.length < 2) {
    lines.add('Belum ada transaksi tercatat hari ini.');
  }

  return lines.take(2).toList();
}

/// Menggabungkan isi template dengan baris konteks.
String composeDailyReminderBody(
  DailyReminderTemplate template,
  List<String> contextLines,
) {
  if (contextLines.isEmpty) return template.body;
  return '${template.body}\n${contextLines.join('\n')}';
}

/// Hitung tanggal mulai penjadwalan:
/// jika waktu pengingat hari ini sudah lewat, mulai dari besok.
DateTime computeDailyReminderStartDate({
  required DateTime now,
  required int hour,
  required int minute,
}) {
  final todayScheduled = DateTime(now.year, now.month, now.day, hour, minute);
  if (todayScheduled.isAfter(now)) {
    return DateTime(now.year, now.month, now.day);
  }
  return DateTime(now.year, now.month, now.day + 1);
}
