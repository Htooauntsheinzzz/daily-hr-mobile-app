import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:daily_hr_mobile_application/src/app.dart';
import 'package:daily_hr_mobile_application/src/payroll.dart';
import 'package:daily_hr_mobile_application/src/store.dart';

void main() {
  Future<void> size(WidgetTester tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('employee home has the notification bell at the top', (
    tester,
  ) async {
    await size(tester);
    final store = HrStore(clock: () => DateTime(2026, 11, 24, 10))
      ..session = 'DH-001';
    await tester.pumpWidget(DailyHrApp(store: store, showSplash: false));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Notifications'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Notifications'), findsNothing);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('Notifications'), findsWidgets);
  });

  testWidgets('publishing returns to Monthly payroll', (tester) async {
    await size(tester);
    final store = HrStore(clock: () => DateTime(2026, 11, 24, 10))
      ..session = 'hr';
    await tester.pumpWidget(DailyHrApp(store: store, showSplash: false));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Payroll'));
    await tester.tap(find.text('Payroll'));
    await tester.pumpAndSettle();
    expect(find.text('Monthly payroll'), findsWidgets);
    await tester.tap(find.textContaining('Maya Chen'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Calculate and review'));
    await tester.tap(find.text('Calculate and review'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.ensureVisible(find.text('Publish payslip'));
    await tester.tap(find.text('Publish payslip'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Publish').last);
    await tester.pumpAndSettle();
    expect(find.text('Monthly payroll'), findsWidgets);
    expect(find.text('Published'), findsWidgets);
    expect(find.text('Payslip published for Maya Chen.'), findsOneWidget);
    expect(find.byType(PayslipPage), findsNothing);
  });

  testWidgets('HR bell lists requests waiting for a decision', (tester) async {
    await size(tester);
    final store = HrStore(clock: () => DateTime(2026, 11, 24, 10))
      ..session = 'hr';
    await tester.pumpWidget(DailyHrApp(store: store, showSplash: false));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Notifications'), findsOneWidget);
    expect(find.byTooltip('Account menu'), findsOneWidget);
    // Maya's demo Annual Leave request is pending.
    expect(find.text('1'), findsOneWidget);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('Leave request · Maya Chen'), findsOneWidget);
    await tester.tap(find.text('Leave request · Maya Chen'));
    await tester.pumpAndSettle();
    expect(find.text('Approve request'), findsOneWidget);
  });
}
