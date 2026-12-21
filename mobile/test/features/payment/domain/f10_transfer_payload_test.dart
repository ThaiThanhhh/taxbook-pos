import 'package:dt13_pos/features/payment/domain/transfer_payload.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // ── 3 ca test chỉ định ────────────────────────────────────────────────────

  test('f10_missing_bin: bin rỗng → trả null', () {
    final result = transferPayloadText(
      bankBin: '',
      accountNumber: '1234567890',
      accountName: 'Nguyen Van A',
      amountVnd: 45000,
      addInfo: 'A1-261113-0001',
    );
    expect(result, isNull);
  });

  test('f10_amount: đủ 3 trường, amount 45000, addInfo A1-261113-0001 '
      '→ chứa 45000 không dấu chấm, chứa addInfo', () {
    final result = transferPayloadText(
      bankBin: '970415',
      accountNumber: '1234567890',
      accountName: 'Nguyen Van A',
      amountVnd: 45000,
      addInfo: 'A1-261113-0001',
    );
    expect(result, isNotNull);
    // Phải chứa '45000' dạng số, không dấu chấm
    expect(result, contains('45000'));
    expect(result, isNot(contains('45.000')));
    // Phải chứa addInfo nguyên văn
    expect(result, contains('A1-261113-0001'));
  });

  test('f10_amount_zero: amountVnd 0 → ném TransferPayloadError', () {
    expect(
      () => transferPayloadText(
        bankBin: '970415',
        accountNumber: '1234567890',
        accountName: 'Nguyen Van A',
        amountVnd: 0,
        addInfo: '',
      ),
      throwsA(TransferPayloadError.amountNotPositive),
    );
  });

  // ── Ca bổ sung ──────────────────────────────────────────────────────────

  test('f10_missing_account_number: account_number rỗng → null', () {
    final result = transferPayloadText(
      bankBin: '970415',
      accountNumber: '',
      accountName: 'Nguyen Van A',
      amountVnd: 45000,
      addInfo: 'SO-PHIEU',
    );
    expect(result, isNull);
  });

  test('f10_missing_account_name: account_name rỗng → null', () {
    final result = transferPayloadText(
      bankBin: '970415',
      accountNumber: '1234567890',
      accountName: '',
      amountVnd: 45000,
      addInfo: 'SO-PHIEU',
    );
    expect(result, isNull);
  });

  test('f10_whitespace_bin: bin toàn khoảng trắng → null', () {
    final result = transferPayloadText(
      bankBin: '   ',
      accountNumber: '1234567890',
      accountName: 'Nguyen Van A',
      amountVnd: 45000,
      addInfo: 'SO-PHIEU',
    );
    expect(result, isNull);
  });

  test(
    'f10_whitespace_account_number: account_number toàn khoảng trắng → null',
    () {
      final result = transferPayloadText(
        bankBin: '970415',
        accountNumber: '   ',
        accountName: 'Nguyen Van A',
        amountVnd: 45000,
        addInfo: 'SO-PHIEU',
      );
      expect(result, isNull);
    },
  );

  test(
    'f10_whitespace_account_name: account_name toàn khoảng trắng → null',
    () {
      final result = transferPayloadText(
        bankBin: '970415',
        accountNumber: '1234567890',
        accountName: '   ',
        amountVnd: 45000,
        addInfo: 'SO-PHIEU',
      );
      expect(result, isNull);
    },
  );

  test('f10_negative_amount: amountVnd -1 → ném', () {
    expect(
      () => transferPayloadText(
        bankBin: '970415',
        accountNumber: '1234567890',
        accountName: 'Nguyen Van A',
        amountVnd: -1,
        addInfo: '',
      ),
      throwsA(TransferPayloadError.amountNotPositive),
    );
  });

  test('f10_all_fields_ok: đủ trường → không null, chứa tất cả thông tin', () {
    final result = transferPayloadText(
      bankBin: '970415',
      accountNumber: '1234567890',
      accountName: 'Nguyen Van A',
      amountVnd: 100000,
      addInfo: 'TEST-001',
    );
    expect(result, isNotNull);
    expect(result, contains('970415'));
    expect(result, contains('1234567890'));
    expect(result, contains('Nguyen Van A'));
    expect(result, contains('100000'));
    expect(result, contains('TEST-001'));
  });

  test('f10_empty_add_info: addInfo rỗng vẫn trả chuỗi', () {
    final result = transferPayloadText(
      bankBin: '970415',
      accountNumber: '1234567890',
      accountName: 'Nguyen Van A',
      amountVnd: 50000,
      addInfo: '',
    );
    expect(result, isNotNull);
    expect(result, contains('50000'));
  });

  test('f10_amount_1: amountVnd 1 (giá trị nhỏ nhất hợp lệ) → không null', () {
    final result = transferPayloadText(
      bankBin: '970415',
      accountNumber: '1234567890',
      accountName: 'Nguyen Van A',
      amountVnd: 1,
      addInfo: '',
    );
    expect(result, isNotNull);
    expect(result, contains('1'));
  });

  test(
    'f10_large_amount: amountVnd 999999999 → chứa đúng số không dấu chấm',
    () {
      final result = transferPayloadText(
        bankBin: '970415',
        accountNumber: '1234567890',
        accountName: 'Nguyen Van A',
        amountVnd: 999999999,
        addInfo: 'LARGE',
      );
      expect(result, isNotNull);
      expect(result, contains('999999999'));
      expect(result, isNot(contains('999.999.999')));
    },
  );

  test('f10_all_three_missing: tất cả rỗng → null (không ném)', () {
    final result = transferPayloadText(
      bankBin: '',
      accountNumber: '',
      accountName: '',
      amountVnd: 45000,
      addInfo: 'X',
    );
    expect(result, isNull);
  });
}
