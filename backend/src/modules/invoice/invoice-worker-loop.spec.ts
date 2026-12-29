import {
  describe,
  expect,
  it,
  jest,
} from '@jest/globals';
import { runInvoiceWorkerLoop } from './invoice-worker-loop';

import type {
  InvoiceWorkerResult,
} from './invoice-outbox-worker.service';

describe('Invoice Worker Loop', () => {
  function setup(limit: number) {
    const processNext =
      jest.fn<() => Promise<InvoiceWorkerResult>>();

    const wait = jest.fn(
      async (_ms: number) => undefined,
    );

    const onResult = jest.fn();
    const onError = jest.fn();

    const options = {
      processNext,
      shouldStop: () =>
        processNext.mock.calls.length >= limit,
      wait,
      onResult,
      onError,
    };

    return {
      options,
      processNext,
      wait,
      onResult,
      onError,
    };
  }

  it('Chờ 1 giây khi hàng đợi rỗng', async () => {
    const {
      options,
      processNext,
      wait,
      onResult,
    } = setup(2);

    processNext
      .mockResolvedValueOnce({
        status: 'EMPTY',
      })
      .mockResolvedValueOnce({
        status: 'ISSUED',
        invoice_id: 'invoice-001',
      });

    await runInvoiceWorkerLoop(options);

    expect(processNext).toHaveBeenCalledTimes(2);
    expect(wait).toHaveBeenCalledWith(1000);
    expect(onResult).toHaveBeenCalledTimes(1);
  });

  it('Tiếp tục xử lý sau khi gặp lỗi hệ thống', async () => {
    const {
      options,
      processNext,
      wait,
      onError,
      onResult,
    } = setup(2);

    const error = new Error('Database unavailable');

    processNext
      .mockRejectedValueOnce(error)
      .mockResolvedValueOnce({
        status: 'ISSUED',
        invoice_id: 'invoice-002',
      });

    await runInvoiceWorkerLoop(options);

    expect(onError).toHaveBeenCalledWith(error);
    expect(wait).toHaveBeenCalledWith(3000);
    expect(processNext).toHaveBeenCalledTimes(2);
    expect(onResult).toHaveBeenCalledTimes(1);
  });

  it('Không xử lý thêm khi có yêu cầu dừng', async () => {
    const {
      options,
      processNext,
      wait,
    } = setup(0);

    await runInvoiceWorkerLoop(options);

    expect(processNext).not.toHaveBeenCalled();
    expect(wait).not.toHaveBeenCalled();
  });

  it('Xử lý tuần tự các yêu cầu hóa đơn', async () => {
    const {
      options,
      processNext,
      wait,
      onResult,
    } = setup(3);

    processNext
      .mockResolvedValueOnce({
        status: 'ISSUED',
        invoice_id: 'invoice-001',
      })
      .mockResolvedValueOnce({
        status: 'RETRY',
        invoice_id: 'invoice-002',
      })
      .mockResolvedValueOnce({
        status: 'ISSUED',
        invoice_id: 'invoice-003',
      });

    await runInvoiceWorkerLoop(options);

    expect(processNext).toHaveBeenCalledTimes(3);
    expect(onResult).toHaveBeenCalledTimes(3);
    expect(wait).not.toHaveBeenCalled();
  });
});