import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:money_flow/core/database/database.dart';
import 'package:money_flow/core/formatting/formatters.dart';
import 'package:money_flow/core/providers/balance_visibility_provider.dart';
import 'package:money_flow/core/theme/app_theme.dart';
import 'package:money_flow/data/repositories/bill_repository.dart';
import 'package:money_flow/data/repositories/purchase_plan_repository.dart';

/// Bottom sheet "Hari ini" yang dibuka saat pengguna mengetuk notifikasi pengingat harian.
/// Menampilkan:
/// - Tagihan jatuh tempo hari ini / besok
/// - Rencana belanja aktif
/// - Tombol utama "Catat transaksi"
class TodaySummarySheet extends ConsumerWidget {
  const TodaySummarySheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => const TodaySummarySheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final isHidden = ref.watch(balanceVisibilityProvider);
    final billsStream = ref.watch(billRepositoryProvider).watchBills();
    final plansStream = ref.watch(purchasePlanRepositoryProvider).watchPlans();

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Handle drag
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: tokens.borderStrong,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Hari ini',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: tokens.textPrimary,
                      letterSpacing: -0.2,
                    ),
                  ),
                  Text(
                    formatDate(now),
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Bagian 1: Tagihan hari ini / besok
              Text(
                'Tagihan hari ini dan besok',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              StreamBuilder<List<Bill>>(
                stream: billsStream,
                builder: (context, snapshot) {
                  final bills = (snapshot.data ?? []).where((b) {
                    if (!b.isActive || b.status == BillStatus.paid) {
                      return false;
                    }
                    final d = DateTime(
                        b.dueDate.year, b.dueDate.month, b.dueDate.day);
                    return d == today || d == tomorrow;
                  }).toList();

                  if (bills.isEmpty) {
                    return const _FlatInfoRow(
                      text:
                          'Tidak ada tagihan jatuh tempo hari ini atau besok.',
                    );
                  }

                  return Column(
                    children: bills.map((bill) {
                      final d = DateTime(bill.dueDate.year, bill.dueDate.month,
                          bill.dueDate.day);
                      final dueLabel = d == today ? 'Hari ini' : 'Besok';
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: tokens.surfaceRaised,
                          borderRadius:
                              BorderRadius.circular(tokens.radiusControl),
                          border: Border.all(color: tokens.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    bill.name,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Jatuh tempo: $dueLabel',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              BalanceVisibilityNotifier.formatOrMask(
                                bill.amount,
                                isHidden: isHidden,
                              ),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tokens.textPrimary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  );
                },
              ),

              const SizedBox(height: 16),

              // Bagian 2: Rencana belanja aktif
              Text(
                'Rencana belanja aktif',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              StreamBuilder<List<PurchasePlan>>(
                stream: plansStream,
                builder: (context, snapshot) {
                  final plans = (snapshot.data ?? [])
                      .where((p) => p.status == PlanStatus.active)
                      .toList();

                  if (plans.isEmpty) {
                    return const _FlatInfoRow(
                      text: 'Belum ada rencana belanja aktif saat ini.',
                    );
                  }

                  final total =
                      plans.fold<int>(0, (sum, p) => sum + p.targetAmount);

                  return Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: tokens.surfaceRaised,
                      borderRadius: BorderRadius.circular(tokens.radiusControl),
                      border: Border.all(color: tokens.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${plans.length} barang direncanakan',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tokens.textPrimary,
                              ),
                            ),
                            Text(
                              BalanceVisibilityNotifier.formatOrMask(
                                total,
                                isHidden: isHidden,
                              ),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tokens.textPrimary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ...plans.take(3).map(
                              (p) => Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  p.name,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                        if (plans.length > 3)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              '+${plans.length - 3} barang lainnya',
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.textMuted,
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),

              const SizedBox(height: 16),

              // Tombol utama charcoal penuh lebar
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: tokens.primaryButtonBg,
                    foregroundColor: tokens.primaryButtonInk,
                    elevation: 0,
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(tokens.radiusControl),
                    ),
                  ),
                  onPressed: () {
                    Navigator.of(context).pop();
                    context.pushNamed('create_transaction');
                  },
                  child: const Text('Catat transaksi'),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    'Tutup',
                    style: TextStyle(color: tokens.textSecondary),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FlatInfoRow extends StatelessWidget {
  final String text;

  const _FlatInfoRow({required this.text});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.surfaceRaised,
        borderRadius: BorderRadius.circular(tokens.radiusControl),
        border: Border.all(color: tokens.border),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          color: tokens.textSecondary,
        ),
      ),
    );
  }
}
