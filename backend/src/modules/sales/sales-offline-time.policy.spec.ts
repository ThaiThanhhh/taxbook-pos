
import { assessSaleTime } from './sales-offline-time.policy';

describe('Sales Offline Time Policy', () => {
  const receivedAt = new Date('2026-11-29T17:30:00.000Z');

  it('Nhận diện đơn cùng ngày', () => {
    const result = assessSaleTime(
      '2026-11-29T17:20:00.000Z',
      receivedAt,
      'Asia/Ho_Chi_Minh',
    );

    expect(result.status).toBe('SAME_DAY');
    expect(result.serverDate).toBe('2026-11-30');
  });

  it('Nhận diện đơn offline đồng bộ qua ngày', () => {
    const result = assessSaleTime(
      '2026-11-29T16:50:00.000Z',
      receivedAt,
      'Asia/Ho_Chi_Minh',
    );

    expect(result).toEqual({
      status: 'CROSS_DAY',
      clientDate: '2026-11-29',
      serverDate: '2026-11-30',
    });
  });

  it('Phát hiện đồng hồ thiết bị đi trước quá xa', () => {
    const result = assessSaleTime(
      '2026-11-29T17:40:00.000Z',
      receivedAt,
      'Asia/Ho_Chi_Minh',
    );

    expect(result.status).toBe('FUTURE_TIME');
  });

  it('Từ chối timestamp thiếu múi giờ', () => {
    const result = assessSaleTime(
      '2026-11-29T16:50:00',
      receivedAt,
      'Asia/Ho_Chi_Minh',
    );

    expect(result.status).toBe('INVALID_TIME');
  });

  it('Tính ngày chính xác theo UTC', () => {
    const result = assessSaleTime(
      '2026-11-29T16:50:00.000Z',
      receivedAt,
      'UTC',
    );

    expect(result.status).toBe('SAME_DAY');
    expect(result.clientDate).toBe('2026-11-29');
    expect(result.serverDate).toBe('2026-11-29');
  });
});
