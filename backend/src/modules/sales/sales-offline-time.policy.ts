
export type SaleTimeStatus =
  | 'SAME_DAY'
  | 'CROSS_DAY'
  | 'FUTURE_TIME'
  | 'INVALID_TIME';

export type SaleTimeZone =
  | 'Asia/Ho_Chi_Minh'
  | 'UTC';

export interface SaleTimeAssessment {
  status: SaleTimeStatus;
  clientDate: string | null;
  serverDate: string;
}

function localDate(date: Date, timeZone: SaleTimeZone): string {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(date);

  const get = (type: string) =>
    parts.find((part) => part.type === type)?.value;

  return `${get('year')}-${get('month')}-${get('day')}`;
}

export function assessSaleTime(
  clientCreatedAt: string,
  serverReceivedAt: Date,
  timeZone: SaleTimeZone,
): SaleTimeAssessment {
  if (!Number.isFinite(serverReceivedAt.getTime())) {
    throw new Error('Thời gian máy chủ không hợp lệ');
  }

  const serverDate = localDate(serverReceivedAt, timeZone);

  // Yêu cầu timestamp có múi giờ rõ ràng.
  const hasTimeZone =
    /T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$/i
      .test(clientCreatedAt);

  const clientTime = new Date(clientCreatedAt);

  if (!hasTimeZone || !Number.isFinite(clientTime.getTime())) {
    return {
      status: 'INVALID_TIME',
      clientDate: null,
      serverDate,
    };
  }

  const clientDate = localDate(clientTime, timeZone);

  // Ngưỡng thử nghiệm: đồng hồ thiết bị đi trước quá 5 phút.
  // Đây chưa phải chính sách được phê duyệt để áp dụng thực tế.
  if (
    clientTime.getTime() >
    serverReceivedAt.getTime() + 5 * 60 * 1000
  ) {
    return {
      status: 'FUTURE_TIME',
      clientDate,
      serverDate,
    };
  }

  if (clientDate !== serverDate) {
    return {
      status: 'CROSS_DAY',
      clientDate,
      serverDate,
    };
  }

  return {
    status: 'SAME_DAY',
    clientDate,
    serverDate,
  };
}
