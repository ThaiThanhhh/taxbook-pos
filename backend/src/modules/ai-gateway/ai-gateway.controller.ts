import { Body, Controller, Get, Headers as RequestHeader, Post, Req, Res, ServiceUnavailableException, UploadedFile, UseGuards, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { IsOptional, IsString, Length, Matches } from 'class-validator';
import type { Request, Response } from 'express';
import { invalid, LedgerAuthGuard } from '../../common/http';

const maxImageBytes = 5 * 1024 * 1024;
const jpeg = Buffer.from([0xff, 0xd8, 0xff]);
const png = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
const routes = {
  ask: { path: '/ai/ask', method: 'POST', timeoutMs: 15_000 },
  ocr: { path: '/ai/expense-ocr', method: 'POST', timeoutMs: 20_000 },
  suggestions: { path: '/ai/suggestions', method: 'GET', timeoutMs: 15_000 },
} as const;

class AskDto {
  @IsString() @Length(2, 1000) question!: string;
  @IsOptional() @IsString()
  @Matches(/^\d{4}(?:-(?:\d{2}-\d{2}|0[1-9]|1[0-2]|Q[1-4]))?$/) period?: string | null;
}

interface ImageUpload { size: number; mimetype: string; buffer: Buffer }

function imageType(content: Buffer) {
  if (content.subarray(0, jpeg.length).equals(jpeg)) return 'image/jpeg';
  if (content.subarray(0, png.length).equals(png)) return 'image/png';
  if (content.toString('ascii', 0, 4) === 'RIFF' && content.toString('ascii', 8, 12) === 'WEBP') return 'image/webp';
  return undefined;
}

@Controller('ai')
@UseGuards(LedgerAuthGuard)
export class AiGatewayController {
  @Post('ask')
  ask(@Body() body: AskDto, @RequestHeader('authorization') authorization: string, @Res() response: Response) {
    if (!body.question.trim()) invalid('question', 'Question is required');
    return this.forward('ask', authorization, response, JSON.stringify(body));
  }

  @Post('expense-ocr')
  @UseInterceptors(FileInterceptor('image', { limits: { fileSize: maxImageBytes + 1, files: 1, fields: 0 } }))
  ocr(@UploadedFile() image: ImageUpload | undefined, @RequestHeader('authorization') authorization: string, @Res() response: Response) {
    if (!image?.size || image.size > maxImageBytes) invalid('image', 'An image up to 5 MB is required');
    const type = imageType(image.buffer);
    const declared = image.mimetype === 'image/jpg' ? 'image/jpeg' : image.mimetype;
    if (!type || (declared !== 'application/octet-stream' && type !== declared)) {
      invalid('image', 'Expected JPEG, PNG, or WebP image');
    }
    const form = new FormData();
    const extension = type.slice('image/'.length);
    form.set('image', new Blob([new Uint8Array(image.buffer)], { type }), `image.${extension}`);
    return this.forward('ocr', authorization, response, form);
  }

  @Get('suggestions')
  suggestions(@Req() request: Request, @RequestHeader('authorization') authorization: string, @Res() response: Response) {
    const queryStart = request.originalUrl.indexOf('?');
    const query = queryStart === -1 ? '' : request.originalUrl.slice(queryStart + 1);
    return this.forward('suggestions', authorization, response, undefined, query);
  }

  private async forward(route: keyof typeof routes, authorization: string, response: Response, body?: string | FormData, query = '') {
    const { path, method, timeoutMs } = routes[route];
    let status: number;
    let payload: Record<string, unknown>;
    try {
      const configuredOrigin = new URL(process.env.AI_SERVICE_URL ?? '');
      if (!['http:', 'https:'].includes(configuredOrigin.protocol) || configuredOrigin.username ||
          configuredOrigin.password || configuredOrigin.pathname !== '/' || configuredOrigin.search || configuredOrigin.hash) {
        throw new Error('Invalid AI origin');
      }
      const upstream = new URL(path, configuredOrigin);
      upstream.search = query;
      const headers = new Headers({ authorization, accept: 'application/json' });
      if (typeof body === 'string') headers.set('content-type', 'application/json');
      const result = await fetch(upstream, { method, headers, body, redirect: 'error', signal: AbortSignal.timeout(timeoutMs) });
      status = result.status;
      payload = await result.json();
      if (!payload || typeof payload !== 'object' || Array.isArray(payload) || (route === 'ask' && payload.is_mock === true)) {
        throw new Error('Invalid AI response');
      }
    } catch {
      throw new ServiceUnavailableException('AI provider unavailable');
    }
    return response.status(status).json(payload);
  }
}
