import 'package:dt13_pos/features/payment/domain/cash_change.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // ── 8 ca chỉ định ────────────────────────────────────────────────────────

  test('f09_exact: due 45000 / tender 45000 → change 0, canConfirm true', () {
    final q = cashChange(dueVnd: 45000, tenderVnd: 45000);
    expect(q.canConfirm, isTrue);
    expect(q.changeVnd, 0);
    expect(q.shortVnd, 0);
  });

  test('f09_over: due 45000 / tender 50000 → change 5000, canConfirm true', () {
    final q = cashChange(dueVnd: 45000, tenderVnd: 50000);
    expect(q.canConfirm, isTrue);
    expect(q.changeVnd, 5000);
    expect(q.shortVnd, 0);
  });

  test('f09_short_1: due 45000 / tender 44999 → short 1, canConfirm false', () {
    final q = cashChange(dueVnd: 45000, tenderVnd: 44999);
    expect(q.canConfirm, isFalse);
    expect(q.shortVnd, 1);
    expect(q.changeVnd, 0);
  });

  test(
    'f09_zero_tender: due 45000 / tender 0 → short 45000, canConfirm false',
    () {
      final q = cashChange(dueVnd: 45000, tenderVnd: 0);
      expect(q.canConfirm, isFalse);
      expect(q.shortVnd, 45000);
      expect(q.changeVnd, 0);
    },
  );

  test('f09_big: due 45000 / tender 1000000 → change 955000', () {
    final q = cashChange(dueVnd: 45000, tenderVnd: 1000000);
    expect(q.canConfirm, isTrue);
    expect(q.changeVnd, 955000);
    expect(q.shortVnd, 0);
  });

  test('f09_odd: due 123456 / tender 200000 → change 76544', () {
    final q = cashChange(dueVnd: 123456, tenderVnd: 200000);
    expect(q.canConfirm, isTrue);
    expect(q.changeVnd, 76544);
    expect(q.shortVnd, 0);
  });

  test('f09_due0: due 0 → ném CashChangeError.dueNotPositive', () {
    expect(
      () => cashChange(dueVnd: 0, tenderVnd: 50000),
      throwsA(CashChangeError.dueNotPositive),
    );
  });

  test('f09_negative_tender: tender -1 → ném CashChangeError.tenderNegative',
      () {
    expect(
      () => cashChange(dueVnd: 45000, tenderVnd: -1),
      throwsA(CashChangeError.tenderNegative),
    );
  });

  // ── 12 ca bổ sung ────────────────────────────────────────────────────────

  test('f09_due1_tender1: due 1 / tender 1 → change 0, canConfirm true', () {
    final q = cashChange(dueVnd: 1, tenderVnd: 1);
    expect(q.canConfirm, isTrue);
    expect(q.changeVnd, 0);
    expect(q.shortVnd, 0);
  });

  test('f09_due1_tender2: due 1 / tender 2 → change 1, canConfirm true', () {
    final q = cashChange(dueVnd: 1, tenderVnd: 2);
    expect(q.canConfirm, isTrue);
    expect(q.changeVnd, 1);
    expect(q.shortVnd, 0);
  });

  test(
    'f09_due1_tender0: due 1 / tender 0 → short 1, canConfirm false',
    () {
      final q = cashChange(dueVnd: 1, tenderVnd: 0);
      expect(q.canConfirm, isFalse);
      expect(q.shortVnd, 1);
      expect(q.changeVnd, 0);
    },
  );

  test(
    'f09_round_note: due 100000 / tender 200000 → change 100000',
    () {
      final q = cashChange(dueVnd: 100000, tenderVnd: 200000);
      expect(q.canConfirm, isTrue);
      expect(q.changeVnd, 100000);
      expect(q.shortVnd, 0);
    },
  );

  test(
    'f09_half_million: due 500000 / tender 500000 → change 0',
    () {
      final q = cashChange(dueVnd: 500000, tenderVnd: 500000);
      expect(q.canConfirm, isTrue);
      expect(q.changeVnd, 0);
      expect(q.shortVnd, 0);
    },
  );

  test(
    'f09_million_over: due 500000 / tender 1000000 → change 500000',
    () {
      final q = cashChange(dueVnd: 500000, tenderVnd: 1000000);
      expect(q.canConfirm, isTrue);
      expect(q.changeVnd, 500000);
      expect(q.shortVnd, 0);
    },
  );

  test(
    'f09_short_large: due 1000000 / tender 500000 → short 500000',
    () {
      final q = cashChange(dueVnd: 1000000, tenderVnd: 500000);
      expect(q.canConfirm, isFalse);
      expect(q.shortVnd, 500000);
      expect(q.changeVnd, 0);
    },
  );

  test(
    'f09_prime_due: due 99991 / tender 100000 → change 9',
    () {
      final q = cashChange(dueVnd: 99991, tenderVnd: 100000);
      expect(q.canConfirm, isTrue);
      expect(q.changeVnd, 9);
      expect(q.shortVnd, 0);
    },
  );

  test(
    'f09_prime_short: due 99991 / tender 99990 → short 1',
    () {
      final q = cashChange(dueVnd: 99991, tenderVnd: 99990);
      expect(q.canConfirm, isFalse);
      expect(q.shortVnd, 1);
      expect(q.changeVnd, 0);
    },
  );

  test(
    'f09_due_negative: due -1 → ném CashChangeError.dueNotPositive',
    () {
      expect(
        () => cashChange(dueVnd: -1, tenderVnd: 50000),
        throwsA(CashChangeError.dueNotPositive),
      );
    },
  );

  test(
    'f09_large_change: due 10000 / tender 10000000 → change 9990000',
    () {
      final q = cashChange(dueVnd: 10000, tenderVnd: 10000000);
      expect(q.canConfirm, isTrue);
      expect(q.changeVnd, 9990000);
      expect(q.shortVnd, 0);
    },
  );

  test(
    'f09_odd_short: due 77777 / tender 70000 → short 7777',
    () {
      final q = cashChange(dueVnd: 77777, tenderVnd: 70000);
      expect(q.canConfirm, isFalse);
      expect(q.shortVnd, 7777);
      expect(q.changeVnd, 0);
    },
  );

  test(
    'f09_triple_due: due 30000 / tender 100000 → change 70000',
    () {
      final q = cashChange(dueVnd: 30000, tenderVnd: 100000);
      expect(q.canConfirm, isTrue);
      expect(q.changeVnd, 70000);
      expect(q.shortVnd, 0);
    },
  );

  test(
    'f09_exact_hundred_k: due 100000 / tender 100000 → change 0',
    () {
      final q = cashChange(dueVnd: 100000, tenderVnd: 100000);
      expect(q.canConfirm, isTrue);
      expect(q.changeVnd, 0);
      expect(q.shortVnd, 0);
    },
  );
}
