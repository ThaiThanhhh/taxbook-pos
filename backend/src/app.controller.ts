import { Controller, Get } from '@nestjs/common';
import { AppService } from './app.service';
import { Database } from './common/database';

@Controller()
export class AppController {
  constructor(private readonly appService: AppService, private readonly database: Database) {}

  @Get('health')
  async health(): Promise<{ status: 'ok' }> {
    await this.database.query('SELECT 1');
    return { status: 'ok' };
  }

  @Get()
  getHello(): string {
    return this.appService.getHello();
  }
}
