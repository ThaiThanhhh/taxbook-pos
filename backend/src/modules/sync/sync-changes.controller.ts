import { Controller, Get, Module, Query, ServiceUnavailableException, UseGuards } from '@nestjs/common';
import { IsISO8601, Matches } from 'class-validator';
import { CurrentUser, invalid, LedgerAuthGuard } from '../../common/http';
import type { Principal } from '../../common/http';
import { CatalogModule } from '../catalog/catalog.module';
import { ProductRepository } from '../catalog/product.repository';
import { TaxModule } from '../tax/tax.module';
import { TaxParameterAdminService } from '../tax/tax-parameter-admin.service';

const dateTime = /^(\d{4}-\d{2}-\d{2}T(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d)(?:\.(\d+))?(Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)$/;

class ChangesQuery {
  @IsISO8601({ strict: true, strictSeparator: true })
  @Matches(dateTime)
  since!: string;
}

@Controller('sync/changes')
@UseGuards(LedgerAuthGuard)
export class SyncChangesController {
  constructor(
    private readonly products: ProductRepository,
    private readonly tax: TaxParameterAdminService,
  ) {}

  @Get()
  async changes(@CurrentUser() user: Principal, @Query() query: ChangesQuery) {
    const [, seconds, fraction = '', offset] = dateTime.exec(query.since)!;
    const utc = new Date(seconds + offset).toISOString();
    if (utc.length !== 24 || utc.startsWith('0000-')) invalid('since', 'Timestamp outside supported calendar range');
    // Date normalizes the offset, while PostgreSQL cursors retain microseconds.
    const since = `${utc.slice(0, 19)}.${fraction.slice(0, 6).padEnd(6, '0')}Z`;
    const changes = await this.products.changesSince(user.household_id, since);
    const tax = await this.tax.readableParams(changes.server_time.slice(0, 10));
    if (!tax) throw new ServiceUnavailableException('No tax parameters available for sync');
    return { ...changes, tax_param_set: tax };
  }
}

@Module({ imports: [CatalogModule, TaxModule], controllers: [SyncChangesController], providers: [LedgerAuthGuard] })
export class SyncChangesModule {}
