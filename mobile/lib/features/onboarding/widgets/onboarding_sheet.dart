import 'package:flutter/material.dart';
import 'package:money_flow/core/theme/app_theme.dart';

/// Hasil aksi ketika pengguna menutup atau menyelesaikan sheet tutorial awal.
enum OnboardingSheetAction {
  createFirstWallet,
  skip,
  dismissed,
}

/// Bottom sheet ringkas 3 langkah: "Mulai dalam 3 langkah".
///
/// Prinsip taste-skill-mobile:
/// - Judul maksimal 4 kata.
/// - Tanpa ilustrasi, tanpa emoji, tanpa gradien, tanpa bayangan selain sheet.
/// - Ikon garis abu 22dp + judul + satu baris <= 10 kata.
/// - Tombol utama charcoal penuh lebar "Buat dompet pertama" & "Lewati" tetap terlihat.
/// - Aman pada textScale 1.5.
class OnboardingSheet extends StatelessWidget {
  final VoidCallback onCreateFirstWallet;
  final VoidCallback onSkip;

  const OnboardingSheet({
    super.key,
    required this.onCreateFirstWallet,
    required this.onSkip,
  });

  /// Tampilkan sheet. Mengembalikan [OnboardingSheetAction] HANYA setelah
  /// pengguna menutup atau menyelesaikan sheet (Back, tarik turun, Lewati, atau tombol utama).
  /// Jika aplikasi dimatikan paksa saat sheet terbuka, future ini tidak selesai
  /// sehingga flag tidak tersimpan.
  static Future<OnboardingSheetAction> show(BuildContext context) async {
    final result = await showModalBottomSheet<OnboardingSheetAction>(
      context: context,
      isScrollControlled: true,
      isDismissible: true,
      enableDrag: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => OnboardingSheet(
        onCreateFirstWallet: () =>
            Navigator.of(ctx).pop(OnboardingSheetAction.createFirstWallet),
        onSkip: () => Navigator.of(ctx).pop(OnboardingSheetAction.skip),
      ),
    );
    return result ?? OnboardingSheetAction.dismissed;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Handle tarik turun
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: tokens.borderStrong,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Semantics(
                header: true,
                child: Text(
                  'Mulai dalam 3 langkah',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: tokens.textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(height: 16),

              const _StepRow(
                number: '1',
                icon: Icons.account_balance_wallet_outlined,
                title: 'Buat dompet',
                subtitle: 'Tunai, bank, atau e-wallet.',
              ),
              const SizedBox(height: 12),
              const _StepRow(
                number: '2',
                icon: Icons.receipt_long_outlined,
                title: 'Catat transaksi',
                subtitle: 'Pemasukan atau pengeluaran, cukup beberapa ketukan.',
              ),
              const SizedBox(height: 12),
              const _StepRow(
                number: '3',
                icon: Icons.dashboard_outlined,
                title: 'Pantau di Dashboard',
                subtitle: 'Lihat saldo dan arus kas bulan ini.',
              ),

              const SizedBox(height: 20),

              // Tombol utama charcoal penuh lebar
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: tokens.primaryButtonBg,
                    foregroundColor: tokens.primaryButtonInk,
                    elevation: 0,
                    shadowColor: Colors.transparent,
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(tokens.radiusControl),
                    ),
                  ),
                  onPressed: onCreateFirstWallet,
                  child: const Text('Buat dompet pertama'),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: tokens.textSecondary,
                    minimumSize: const Size(88, 44),
                  ),
                  onPressed: onSkip,
                  child: const Text('Lewati'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  final String number;
  final IconData icon;
  final String title;
  final String subtitle;

  const _StepRow({
    required this.number,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Semantics(
      label: 'Langkah $number, $title. $subtitle',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              icon,
              size: 22,
              color: tokens.textSecondary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$number. $title',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    color: tokens.textSecondary,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
