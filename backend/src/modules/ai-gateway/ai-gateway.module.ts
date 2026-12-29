import { Module } from '@nestjs/common';
import { LedgerAuthGuard } from '../../common/http';
import { AiGatewayController } from './ai-gateway.controller';

@Module({ controllers: [AiGatewayController], providers: [LedgerAuthGuard] })
export class AiGatewayModule {}
