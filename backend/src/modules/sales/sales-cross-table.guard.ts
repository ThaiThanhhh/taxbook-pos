
import {
  ConflictException,
  ServiceUnavailableException,
} from '@nestjs/common';

import type { SqlClient } from '../../common/database';

type SyncTable = 'sales' | 'sales_sync_review';

export async function lockSalesSyncHousehold(
  client: SqlClient,
  householdId: string,
): Promise<void> {
  // 1. Xác minh database trên chính transaction.
  const db = await client.query<{ db: string }>(
    'SELECT current_database() AS db',
  );

  if (db.rows[0]?.db !== 'taxbook_sales_test') {
    throw new ServiceUnavailableException(
      'Chỉ được kiểm tra trên database sandbox',
    );
  }

  // 2. Khóa giao dịch theo hộ kinh doanh.
  // Khóa tự giải phóng khi COMMIT hoặc ROLLBACK.
  await client.query(
    `SELECT pg_advisory_xact_lock(
       43127,
       hashtext($1::text)
     )`,
    [householdId],
  );
}

export async function assertNoSyncIdentity(
  client: SqlClient,
  householdId: string,
  deviceId: string,
  clientOpId: string,
  localSeq: number,
  otherTable: SyncTable,
): Promise<void> {
  // 3. Tên bảng lấy từ danh sách cố định,
  // không lấy trực tiếp từ dữ liệu người dùng.
  const table =
    otherTable === 'sales'
      ? 'public.sales'
      : 'public.sales_sync_review';

  // 4. Kiểm tra đơn đã tồn tại ở bảng còn lại.
  const existing = await client.query(
    `SELECT 1
     FROM ${table}
     WHERE household_id = $1
       AND (
         client_op_id = $2
         OR (
           device_id = $3
           AND local_seq = $4
         )
       )
     LIMIT 1`,
    [
      householdId,
      clientOpId,
      deviceId,
      localSeq,
    ],
  );

  if (existing.rows.length > 0) {
    throw new ConflictException(
      'Đơn đã tồn tại ở luồng đồng bộ khác',
    );
  }
}

export async function lockAndCheckCrossTable(
  client: SqlClient,
  householdId: string,
  deviceId: string,
  clientOpId: string,
  localSeq: number,
  otherTable: SyncTable,
): Promise<void> {
  await lockSalesSyncHousehold(client, householdId);
  await assertNoSyncIdentity(client, householdId, deviceId, clientOpId, localSeq, otherTable);
}
