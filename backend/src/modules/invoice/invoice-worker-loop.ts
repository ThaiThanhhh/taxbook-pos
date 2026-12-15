import type {
  InvoiceWorkerResult,
} from './invoice-outbox-worker.service';

interface InvoiceWorkerLoopOptions {
  processNext: () => Promise<InvoiceWorkerResult>;
  shouldStop: () => boolean;
  wait: (ms: number) => Promise<unknown>;
  onResult: (result: InvoiceWorkerResult) => void;
  onError: (error: unknown) => void;
}

export async function runInvoiceWorkerLoop(
  options: InvoiceWorkerLoopOptions,
): Promise<void> {
  while (!options.shouldStop()) {
    try {
      const result = await options.processNext();

      if (result.status === 'EMPTY') {
        if (!options.shouldStop()) {
          await options.wait(1000);
        }
      } else {
        options.onResult(result);
      }
    } catch (error: unknown) {
      options.onError(error);

      if (!options.shouldStop()) {
        await options.wait(3000);
      }
    }
  }
}