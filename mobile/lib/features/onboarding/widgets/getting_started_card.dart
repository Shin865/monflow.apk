import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:money_flow/core/theme/app_theme.dart';
import 'package:money_flow/data/services/notification_service.dart';
import 'package:money_flow/data/services/onboarding_service.dart';

/// Panel datar "Langkah awal" di Dashboard (di bawah kartu saldo).
///
/// Menampilkan 3 langkah inti yang tercentang otomatis dari DB nyata +
/// 1 baris opsional untuk mengaktifkan pengingat harian jam 18.00
/// dengan permintaan izin kontekstual.
class GettingStartedCard extends ConsumerWidget {
  final VoidCallback? onDashboardStepTap;

  const GettingStartedCard({
    super.key,
    this.onDashboardStepTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(onboardingProvider);
    if (!state.shouldShowChecklist) {
      return const SizedBox.shrink();
    }

    final tokens = context.tokens;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 12),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(tokens.radiusCard),
        border: Border.all(color: tokens.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Langkah awal',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: tokens.textPrimary,
                    ),
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Opsi Langkah awal',
                icon: Icon(
                  Icons.more_vert_rounded,
                  size: 18,
                  color: tokens.textSecondary,
                ),
                onSelected: (value) {
                  if (value == 'hide') {
                    ref.read(onboardingProvider.notifier).hideChecklist();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem<String>(
                    value: 'hide',
                    child: Text('Sembunyikan'),
                  ),
                ],
              ),
            ],
          ),
          _ChecklistRow(
            label: 'Buat dompet pertama',
            done: state.stepWalletDone,
            onTap: state.stepWalletDone
                ? null
                : () => context.pushNamed('create_account'),
          ),
          _ChecklistRow(
            label: 'Catat transaksi pertama',
            done: state.stepTransactionDone,
            onTap: state.stepTransactionDone
                ? null
                : () => context.pushNamed('create_transaction'),
          ),
          _ChecklistRow(
            label: 'Pantau di Dashboard setelah transaksi',
            done: state.stepDashboardDone,
            onTap: state.stepDashboardDone ? null : onDashboardStepTap,
          ),
          Divider(color: tokens.rule, height: 14, thickness: 1),
          _OptionalReminderRow(
            onTap: () async {
              final notif = ref.read(notificationServiceProvider);
              final shouldAsk = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Aktifkan pengingat harian'),
                  content: const Text(
                    'Izin notifikasi dipakai untuk mengirim pengingat sore jam 18.00 agar catatan harianmu tidak terlewat.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text('Nanti saja'),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: tokens.primaryButtonBg,
                      ),
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: const Text('Lanjutkan'),
                    ),
                  ],
                ),
              );
              if (shouldAsk != true || !context.mounted) return;

              final granted = await notif.requestPermission();
              final current = await notif.loadDailyReminderSettings();
              await notif.saveDailyReminderSettings(
                current.copyWith(enabled: granted),
              );
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    granted
                        ? 'Pengingat harian jam 18.00 aktif.'
                        : 'Izin notifikasi ditolak. Pengingat tetap dapat dilihat di menu Notifikasi.',
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ChecklistRow extends StatelessWidget {
  final String label;
  final bool done;
  final VoidCallback? onTap;

  const _ChecklistRow({
    required this.label,
    required this.done,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Semantics(
      checked: done,
      button: onTap != null,
      label: done ? '$label, selesai' : '$label, belum selesai',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Row(
            children: [
              Icon(
                done
                    ? Icons.check_circle_outline_rounded
                    : Icons.circle_outlined,
                size: 18,
                color: done ? tokens.brand : tokens.textMuted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: done ? FontWeight.w400 : FontWeight.w500,
                    color: done ? tokens.textSecondary : tokens.textPrimary,
                    decoration: done ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              Text(
                done ? 'Selesai' : 'Mulai',
                style: TextStyle(
                  fontSize: 12,
                  color: done ? tokens.textMuted : tokens.brand,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OptionalReminderRow extends StatelessWidget {
  final VoidCallback onTap;

  const _OptionalReminderRow({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Semantics(
      button: true,
      label: 'Aktifkan pengingat harian jam 18.00, opsional',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: Row(
            children: [
              Icon(
                Icons.notifications_none_rounded,
                size: 18,
                color: tokens.textSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Aktifkan pengingat harian jam 18.00',
                  style: TextStyle(
                    fontSize: 13,
                    color: tokens.textPrimary,
                  ),
                ),
              ),
              Text(
                'Opsional',
                style: TextStyle(
                  fontSize: 12,
                  color: tokens.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
