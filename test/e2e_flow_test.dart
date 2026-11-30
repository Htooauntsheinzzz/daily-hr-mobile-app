import 'package:flutter_test/flutter_test.dart';
import 'package:daily_hr_mobile_application/src/store.dart';

/// The app's side of the end-to-end check: two employees (Maya DH-001,
/// Nina DH-002) and one HR admin share one store, switching sessions the way
/// three phones would. supabase/tests/e2e_verification.sql checks the same
/// rules inside Supabase.
void main() {
  test('two employees and HR: isolation, approvals, deactivation, payroll', () {
    final store = HrStore(clock: () => DateTime(2026, 11, 30, 12));

    // Maya submits overtime.
    store.session = 'DH-001';
    final ot = store.submit(
      'Overtime',
      'Overtime',
      DateTime(2026, 11, 26, 18),
      DateTime(2026, 11, 26, 20, 30),
      'Month-end reporting',
    );
    expect(ot.hours, 2.5);

    // Maya can't approve her own overtime or open HR-only actions.
    expect(() => store.decide(ot, 'Approved'), throwsStateError);
    expect(() => store.calculate('DH-001', '2026-11'), throwsStateError);

    // Nina can't see or act on Maya's requests, payslips or record.
    store.session = 'DH-002';
    expect(store.visibleRequests('Overtime'), isEmpty);
    expect(
      store.visiblePayslips().every((p) => p.employeeId == 'DH-002'),
      isTrue,
    );
    expect(() => store.requireOwner('DH-001'), throwsStateError);
    expect(() => store.decide(ot, 'Approved'), throwsStateError);

    // HR approves; a second tap is refused.
    store.session = 'hr';
    store.decide(ot, 'Approved');
    expect(() => store.decide(ot, 'Approved'), throwsStateError);

    // HR prepares and publishes Maya's payslip.
    final draft = store.calculate('DH-001', '2026-11');
    expect(draft.overtime, 937.5); // 250 × 1.5 × 2.5
    expect(draft.net, 30000 + 937.5 - 750);
    store.saveDraft(draft);

    // Maya can't see the draft.
    store.session = 'DH-001';
    expect(store.visiblePayslips().where((p) => p.month == '2026-11'), isEmpty);

    store.session = 'hr';
    store.publish(draft);
    expect(() => store.publish(draft), throwsStateError);

    // A later rate change doesn't touch the published payslip.
    store.employee('DH-001').rate = 400;
    expect(draft.overtime, 937.5);

    // Maya sees it; Nina doesn't.
    store.session = 'DH-001';
    expect(store.visiblePayslips().map((p) => p.month), contains('2026-11'));
    store.session = 'DH-002';
    expect(
      store.visiblePayslips().where((p) => p.employeeId == 'DH-001'),
      isEmpty,
    );

    // HR deactivates Nina; payroll shows her as Inactive. (Sign-in refusal for
    // inactive accounts is covered in store_test.dart.)
    store.session = 'hr';
    store.employee('DH-002').active = false;
    expect(
      store.payrollStatus(store.employee('DH-002'), '2026-12'),
      'Inactive',
    );
  });
}
