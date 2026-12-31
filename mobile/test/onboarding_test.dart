import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_flow/core/theme/app_theme.dart';
import 'package:money_flow/data/services/onboarding_service.dart';
import 'package:money_flow/features/onboarding/widgets/dashed_hint_box.dart';
import 'package:money_flow/features/onboarding/widgets/onboarding_sheet.dart';

void main() {
  group('OnboardingState logic', () {
    test('fresh install shows initial sheet once', () {
      const state = OnboardingState(
        isLoaded: true,
        versionSeen: null,
        hasAnyAccount: false,
        hasAnyTransaction: false,
      );
      expect(state.shouldShowInitialSheet, isTrue);
    });

    test('dismissed or version seen hides initial sheet', () {
      const state = OnboardingState(
        isLoaded: true,
        versionSeen: currentOnboardingVersion,
        hasAnyAccount: false,
        hasAnyTransaction: false,
      );
      expect(state.shouldShowInitialSheet, isFalse);
    });

    test('existing user with account or transaction does not see sheet', () {
      const withAccount = OnboardingState(
        isLoaded: true,
        versionSeen: null,
        hasAnyAccount: true,
        hasAnyTransaction: false,
      );
      const withTxn = OnboardingState(
        isLoaded: true,
        versionSeen: null,
        hasAnyAccount: false,
        hasAnyTransaction: true,
      );
      expect(withAccount.shouldShowInitialSheet, isFalse);
      expect(withTxn.shouldShowInitialSheet, isFalse);
    });

    test('does not flash before data is loaded', () {
      const loading = OnboardingState(isLoaded: false);
      expect(loading.shouldShowInitialSheet, isFalse);
      expect(loading.shouldShowChecklist, isFalse);
    });

    test('checklist completes and hides when all 3 core steps are done', () {
      const partial = OnboardingState(
        isLoaded: true,
        hasAnyAccount: true,
        hasAnyTransaction: true,
        dashboardSeenWithTxn: false,
      );
      expect(partial.allCoreStepsDone, isFalse);
      expect(partial.shouldShowChecklist, isTrue);

      const complete = OnboardingState(
        isLoaded: true,
        hasAnyAccount: true,
        hasAnyTransaction: true,
        dashboardSeenWithTxn: true,
      );
      expect(complete.allCoreStepsDone, isTrue);
      expect(complete.shouldShowChecklist, isFalse);
    });
  });

  group('Onboarding UI widgets', () {
    testWidgets('OnboardingSheet renders without overflow at textScale 1.5',
        (tester) async {
      bool createdWallet = false;
      bool skipped = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MediaQuery(
            data: const MediaQueryData(
              textScaler: TextScaler.linear(1.5),
            ),
            child: Scaffold(
              body: OnboardingSheet(
                onCreateFirstWallet: () => createdWallet = true,
                onSkip: () => skipped = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Mulai dalam 3 langkah'), findsOneWidget);
      expect(find.text('1. Buat dompet'), findsOneWidget);
      expect(find.text('2. Catat transaksi'), findsOneWidget);
      expect(find.text('3. Pantau di Dashboard'), findsOneWidget);
      expect(find.text('Buat dompet pertama'), findsOneWidget);
      expect(find.text('Lewati'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Buat dompet pertama'));
      await tester.pump();
      expect(createdWallet, isTrue);

      await tester.tap(find.text('Lewati'));
      await tester.pump();
      expect(skipped, isTrue);
    });

    testWidgets('DashedHintBox renders message and action button',
        (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: DashedHintBox(
              message: 'Belum ada dompet. Tambahkan yang pertama.',
              actionLabel: 'Buat Dompet',
              onAction: () => tapped = true,
            ),
          ),
        ),
      );

      expect(
        find.text('Belum ada dompet. Tambahkan yang pertama.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Buat Dompet'));
      await tester.pump();
      expect(tapped, isTrue);
    });
  });
}
