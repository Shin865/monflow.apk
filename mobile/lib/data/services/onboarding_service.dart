import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:money_flow/core/database/database.dart';

/// Versi skema tutorial awal saat ini.
const int currentOnboardingVersion = 1;

/// State status tutorial awal dan blok "Langkah awal" di Dashboard.
class OnboardingState {
  final bool isLoaded;
  final int? versionSeen;
  final bool checklistHidden;
  final bool dashboardSeenWithTxn;
  final bool completionSnackShown;
  final bool hasAnyAccount;
  final bool hasAnyTransaction;

  /// Flag sementara per sesi aplikasi agar sheet tidak tampil dua kali dalam satu sesi.
  final bool dismissedThisSession;

  const OnboardingState({
    this.isLoaded = false,
    this.versionSeen,
    this.checklistHidden = false,
    this.dashboardSeenWithTxn = false,
    this.completionSnackShown = false,
    this.hasAnyAccount = false,
    this.hasAnyTransaction = false,
    this.dismissedThisSession = false,
  });

  /// True hanya jika:
  /// - data sudah selesai dimuat (cegah kilatan bagi pengguna lama),
  /// - flag `onboarding_version_seen` belum mencapai versi saat ini,
  /// - belum ada dompet maupun transaksi (instalasi baru),
  /// - belum ditutup pada sesi yang sama.
  bool get shouldShowInitialSheet =>
      isLoaded &&
      !dismissedThisSession &&
      (versionSeen ?? 0) < currentOnboardingVersion &&
      !hasAnyAccount &&
      !hasAnyTransaction;

  bool get stepWalletDone => hasAnyAccount;
  bool get stepTransactionDone => hasAnyTransaction;
  bool get stepDashboardDone => hasAnyTransaction && dashboardSeenWithTxn;

  bool get allCoreStepsDone =>
      stepWalletDone && stepTransactionDone && stepDashboardDone;

  bool get shouldShowChecklist =>
      isLoaded && !checklistHidden && !allCoreStepsDone;

  OnboardingState copyWith({
    bool? isLoaded,
    int? versionSeen,
    bool? checklistHidden,
    bool? dashboardSeenWithTxn,
    bool? completionSnackShown,
    bool? hasAnyAccount,
    bool? hasAnyTransaction,
    bool? dismissedThisSession,
  }) {
    return OnboardingState(
      isLoaded: isLoaded ?? this.isLoaded,
      versionSeen: versionSeen ?? this.versionSeen,
      checklistHidden: checklistHidden ?? this.checklistHidden,
      dashboardSeenWithTxn: dashboardSeenWithTxn ?? this.dashboardSeenWithTxn,
      completionSnackShown: completionSnackShown ?? this.completionSnackShown,
      hasAnyAccount: hasAnyAccount ?? this.hasAnyAccount,
      hasAnyTransaction: hasAnyTransaction ?? this.hasAnyTransaction,
      dismissedThisSession: dismissedThisSession ?? this.dismissedThisSession,
    );
  }
}

/// Mengelola persistensi `onboarding_version_seen` dan progres "Langkah awal"
/// menggunakan tabel `settings` Drift yang sudah ada.
class OnboardingNotifier extends StateNotifier<OnboardingState> {
  final AppDatabase _db;

  static const String keyVersionSeen = 'onboarding_version_seen';
  static const String keyChecklistHidden = 'onboarding_checklist_hidden';
  static const String keyDashboardSeenWithTxn =
      'onboarding_dashboard_seen_with_txn';
  static const String keyCompletionSnackShown =
      'onboarding_completion_snack_shown';

  OnboardingNotifier(this._db) : super(const OnboardingState());

  /// Memuat status tutorial awal dan melakukan migrasi diam bagi pengguna lama.
  ///
  /// Pengguna lama atau hasil pemulihan backup (memiliki dompet atau transaksi)
  /// tidak pernah melihat sheet tutorial dan otomatis ditandai `onboarding_version_seen = 1`.
  Future<void> load() async {
    try {
      final versionStr = (await _getSetting(keyVersionSeen))?.value;
      final hiddenStr = (await _getSetting(keyChecklistHidden))?.value;
      final dashSeenStr = (await _getSetting(keyDashboardSeenWithTxn))?.value;
      final snackStr = (await _getSetting(keyCompletionSnackShown))?.value;

      final accountRows = await (_db.select(_db.accounts)..limit(1)).get();
      final txnRows = await (_db.select(_db.transactions)..limit(1)).get();
      final hasAnyAccount = accountRows.isNotEmpty;
      final hasAnyTransaction = txnRows.isNotEmpty;

      int? versionSeen = int.tryParse(versionStr ?? '');

      // Migrasi otomatis pengguna lama / hasil restore backup yang sudah punya data.
      if ((versionSeen ?? 0) < currentOnboardingVersion &&
          (hasAnyAccount || hasAnyTransaction)) {
        versionSeen = currentOnboardingVersion;
        await _setSetting(
          keyVersionSeen,
          currentOnboardingVersion.toString(),
          'Versi tutorial awal yang sudah dilewati/dilihat (migrasi pengguna lama)',
        );
      }

      if (!mounted) return;
      state = OnboardingState(
        isLoaded: true,
        versionSeen: versionSeen,
        checklistHidden: hiddenStr == 'true',
        dashboardSeenWithTxn: dashSeenStr == 'true',
        completionSnackShown: snackStr == 'true',
        hasAnyAccount: hasAnyAccount,
        hasAnyTransaction: hasAnyTransaction,
        dismissedThisSession: state.dismissedThisSession,
      );
    } catch (e) {
      debugPrint('OnboardingNotifier.load error: $e');
      if (!mounted) return;
      state = state.copyWith(isLoaded: true);
    }
  }

  /// Sinkronkan status keberadaan dompet dan transaksi dari data nyata di DB.
  void updateCounts({
    required bool hasAnyAccount,
    required bool hasAnyTransaction,
  }) {
    if (!state.isLoaded) return;
    if (state.hasAnyAccount == hasAnyAccount &&
        state.hasAnyTransaction == hasAnyTransaction) {
      return;
    }
    state = state.copyWith(
      hasAnyAccount: hasAnyAccount,
      hasAnyTransaction: hasAnyTransaction,
    );
  }

  /// Tandai tutorial awal selesai/ditutup (HANYA dipanggil saat tombol utama,
  /// Lewati, Back, atau tarik turun selesai — tidak pernah saat sheet baru dibuka).
  Future<void> markSeen() async {
    state = state.copyWith(
      versionSeen: currentOnboardingVersion,
      dismissedThisSession: true,
    );
    await _setSetting(
      keyVersionSeen,
      currentOnboardingVersion.toString(),
      'Versi tutorial awal yang sudah dilihat atau ditutup pengguna',
    );
  }

  /// Tandai bahwa pengguna sudah melihat Dashboard setelah memiliki transaksi.
  Future<void> markDashboardSeenWithTransaction() async {
    if (!state.isLoaded || !state.hasAnyTransaction) return;
    if (state.dashboardSeenWithTxn) return;

    state = state.copyWith(dashboardSeenWithTxn: true);
    await _setSetting(
      keyDashboardSeenWithTxn,
      'true',
      'Pengguna sudah melihat Dashboard setelah mencatat transaksi pertama',
    );
  }

  /// Tandai snackbar selesai semua langkah awal sudah pernah ditampilkan.
  Future<void> markCompletionSnackShown() async {
    if (state.completionSnackShown) return;
    state = state.copyWith(completionSnackShown: true);
    await _setSetting(
      keyCompletionSnackShown,
      'true',
      'Snackbar selesai Langkah awal sudah ditampilkan',
    );
  }

  /// Sembunyikan blok "Langkah awal" permanen dari Dashboard.
  Future<void> hideChecklist() async {
    state = state.copyWith(checklistHidden: true);
    await _setSetting(
      keyChecklistHidden,
      'true',
      'Blok Langkah awal disembunyikan oleh pengguna',
    );
  }

  /// Pulihkan kembali blok "Langkah awal" dari Pengaturan > Bantuan.
  Future<void> showChecklistAgain() async {
    state = state.copyWith(checklistHidden: false);
    await _setSetting(
      keyChecklistHidden,
      'false',
      'Blok Langkah awal ditampilkan kembali oleh pengguna',
    );
  }

  Future<Setting?> _getSetting(String key) {
    return (_db.select(_db.settings)..where((s) => s.key.equals(key)))
        .getSingleOrNull();
  }

  Future<void> _setSetting(String key, String value, String description) async {
    final existing = await _getSetting(key);
    if (existing == null) {
      await _db.into(_db.settings).insert(
            SettingsCompanion.insert(
              key: key,
              value: Value(value),
              description: Value(description),
            ),
          );
    } else {
      await (_db.update(_db.settings)..where((s) => s.key.equals(key))).write(
        SettingsCompanion(
          value: Value(value),
          description: Value(description),
          updatedAt: Value(DateTime.now()),
        ),
      );
    }
  }
}

final onboardingProvider =
    StateNotifierProvider<OnboardingNotifier, OnboardingState>((ref) {
  final db = ref.watch(databaseProvider);
  final notifier = OnboardingNotifier(db);
  notifier.load();
  return notifier;
});
