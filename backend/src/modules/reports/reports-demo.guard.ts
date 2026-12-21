import {
  CanActivate,
  ExecutionContext,
  Injectable,
  ServiceUnavailableException,
} from '@nestjs/common';
import { Database } from '../../common/database';

@Injectable()
export class ReportsDemoGuard implements CanActivate {
  constructor(private readonly database: Database) {}

  async canActivate(_context: ExecutionContext): Promise<boolean> {
    const unavailable = () =>
      new ServiceUnavailableException(
        'Reports are available only in the local PostgreSQL demo',
      );
    if (
      process.env.NODE_ENV === 'production' ||
      process.env.REPORTS_MODE !== 'DEMO'
    ) {
      throw unavailable();
    }

    let url: URL;
    try {
      url = new URL(process.env.DATABASE_URL ?? '');
    } catch {
      throw unavailable();
    }
    if (
      !['postgres:', 'postgresql:'].includes(url.protocol) ||
      !['localhost', '127.0.0.1'].includes(url.hostname) ||
      url.pathname !== '/taxbook_sales_test'
    ) {
      throw unavailable();
    }

    const result = await this.database.query<{ db: string }>(
      'SELECT current_database() AS db',
    );
    if (result.rows[0]?.db !== 'taxbook_sales_test') throw unavailable();
    return true;
  }
}
