import { Test, TestingModule } from '@nestjs/testing';
import { AppController } from './app.controller';
import { AppService } from './app.service';
import { Database } from './common/database';
import { jest } from '@jest/globals';

describe('AppController', () => {
  let appController: AppController;
  const query = jest.fn();

  beforeEach(async () => {
    query.mockReset();
    const app: TestingModule = await Test.createTestingModule({
      controllers: [AppController],
      providers: [AppService, { provide: Database, useValue: { query } }],
    }).compile();

    appController = app.get<AppController>(AppController);
  });

  describe('root', () => {
    it('should return "Hello World!"', () => {
      expect(appController.getHello()).toBe('Hello World!');
    });
  });

  it('checks PostgreSQL before reporting healthy', async () => {
    query.mockResolvedValueOnce({ rows: [{ '?column?': 1 }] });
    await expect(appController.health()).resolves.toEqual({ status: 'ok' });
    expect(query).toHaveBeenCalledWith('SELECT 1');
    query.mockRejectedValueOnce(new Error('database unavailable'));
    await expect(appController.health()).rejects.toThrow('database unavailable');
  });
});
