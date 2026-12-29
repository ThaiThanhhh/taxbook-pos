import 'reflect-metadata';
import { runInvoiceWorkerLoop } from './invoice-worker-loop';
import { Module } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { setTimeout as sleep } from 'node:timers/promises';

import {
  Database,
  DatabaseModule,
} from '../../common/database';

import { InvoiceModule } from './invoice.module';
import { InvoiceOutboxWorkerService } from './invoice-outbox-worker.service';

@Module({
  imports: [
    DatabaseModule.register(),
    InvoiceModule,
  ],
})
class InvoiceWorkerCliModule {}

async function main() {
  const connection = process.env.DATABASE_URL;

  if (!connection) {
    throw new Error('Thiếu DATABASE_URL');
  }

  const url = new URL(connection);

  // Chỉ cho phép Worker chạy trên sandbox local.
  if (
    !['postgres:', 'postgresql:'].includes(url.protocol) ||
    !['localhost', '127.0.0.1'].includes(url.hostname) ||
    url.pathname !== '/taxbook_sales_test'
  ) {
    throw new Error(
      'Invoice Worker chỉ được chạy trên database sandbox',
    );
  }

  const watchMode = process.argv.includes('--watch');

  // Không tự động xử lý hàng đợi khi Mock Provider
  // chưa được cấu hình thành công.
  if (
    watchMode &&
    process.env.INVOICE_MOCK_MODE !== 'SUCCESS'
  ) {
    throw new Error(
      'Cần cấu hình INVOICE_MOCK_MODE=SUCCESS',
    );
  }

  const app = await NestFactory.createApplicationContext(
    InvoiceWorkerCliModule,
    { logger: ['error', 'warn'] },
  );

  let stopping = false;

  const stop = () => {
    stopping = true;
  };

  process.on('SIGINT', stop);
  process.on('SIGTERM', stop);

  try {
    const database = app.get(Database);

    const check = await database.query<{
      db: string;
      outbox_table: string | null;
    }>(
      `SELECT
         current_database() AS db,
         to_regclass('public.invoice_outbox')::text
           AS outbox_table`,
    );

    if (
      check.rows[0]?.db !== 'taxbook_sales_test' ||
      !check.rows[0]?.outbox_table
    ) {
      throw new Error(
        'Database thử nghiệm chưa có bảng invoice_outbox',
      );
    }

    const worker = app.get(
      InvoiceOutboxWorkerService,
    );

    // Giữ tương thích với chế độ xử lý một yêu cầu.
    if (!watchMode) {
      const result = await worker.processNext();
      console.log('Invoice Worker:', result);
      return;
    }

    console.log('Invoice Worker đang chạy tự động');

       await runInvoiceWorkerLoop({
  processNext: () => worker.processNext(),
  shouldStop: () => stopping,
  wait: (ms) => sleep(ms),

  onResult: (result) => {
    console.log('Invoice Worker:', result);
  },

  onError: (error) => {
    console.error(
      'Invoice Worker lỗi:',
      error instanceof Error
        ? error.message
        : error,
    );
  },
});
  } finally {
    try {
      await app.close();
    } finally {
      process.off('SIGINT', stop);
      process.off('SIGTERM', stop);
    }
  }
}

void main().catch((error: unknown) => {
  console.error(
    'Invoice Worker lỗi:',
    error instanceof Error ? error.message : error,
  );

  process.exitCode = 1;
});