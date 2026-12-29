import { Readable } from 'node:stream';
import { PDFDocument } from 'pdf-lib';
import { getDocument, OPS } from 'pdfjs-dist/legacy/build/pdf.mjs';
import type { FastifyInstance, LightMyRequestResponse } from 'fastify';
import { Types } from 'mongoose';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { buildApp } from '../../src/app.js';
import { loadConfig } from '../../src/config/env.js';
import { COLLECTION_NAMES } from '../../src/database/collection-names.js';
import { createRepositories } from '../../src/database/repositories/index.js';
import { PortfolioGeneratorService } from '../../src/modules/portfolios/portfolio-generator.service.js';
import { PROFILE_OPTIONS } from '../../src/modules/users/profile-options.js';
import { EFFECTIVE_PORTFOLIO_TEMPLATE } from '../../src/modules/portfolios/portfolio-template.js';
import { portfolioDocument, PORTFOLIO_TEST_INFO } from '../helpers/portfolio-fixtures.js';
import { docxParts } from '../helpers/docx-parts.js';
import { runMigrations } from '../../src/database/migrations/migration-runner.js';
import type { AppServices } from '../../src/infrastructure/create-services.js';
import type {
  EmailMessage,
  EmailSendResult,
  EmailSender,
} from '../../src/infrastructure/email/email-sender.js';
import { createTestServices } from '../helpers/build-test-app.js';
import {
  createDisposableMongoDatabase,
  type DisposableMongoDatabase,
} from '../helpers/disposable-mongodb.js';

const SAMPLE_1X1_PNG = Buffer.from(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  'base64',
);

async function extractAllPdfText(pdfBytes: Buffer): Promise<string> {
  const task = getDocument({ data: new Uint8Array(pdfBytes), useSystemFonts: true });
  try {
    const pdf = await task.promise;
    const pages: string[] = [];
    for (let n = 1; n <= pdf.numPages; n++) {
      const page = await pdf.getPage(n);
      pages.push((await page.getTextContent()).items.filter((item) => 'str' in item).map((item) => item.str).join(' '));
    }
    return pages.join('\n');
  } finally { await task.destroy(); }
}

import type {
  ObjectStorage,
  StoredObject,
} from '../../src/infrastructure/storage/object-storage.js';
import type { ServiceHealth } from '../../src/common/types/service-health.js';

class InMemoryTestStorage implements ObjectStorage {
  readonly items = new Map<string, Buffer>();

  async put(key: string, contents: Readable): Promise<StoredObject> {
    const chunks: Buffer[] = [];
    for await (const chunk of contents) {
      chunks.push(typeof chunk === 'string' ? Buffer.from(chunk) : chunk);
    }
    const buf = Buffer.concat(chunks);
    this.items.set(key, buf);
    return { key, sizeBytes: buf.length };
  }

  async get(key: string): Promise<Readable> {
    const data = this.items.get(key);
    if (!data) throw new Error(`Object not found in test storage: ${key}`);
    return Readable.from([data]);
  }

  async delete(key: string): Promise<void> {
    this.items.delete(key);
  }

  async exists(key: string): Promise<boolean> {
    return this.items.has(key);
  }

  async healthCheck(): Promise<ServiceHealth> {
    return { status: 'local' };
  }
}

interface Credentials {
  readonly userId: string;
  readonly accessToken: string;
}

interface ErrorEnvelope {
  readonly error: {
    readonly code: string;
    readonly requestId: string;
    readonly fields?: Readonly<Record<string, readonly string[]>>;
  };
}

interface PortfolioBody {
  readonly id: string;
  readonly fullName: string;
  readonly yearAndSection: string;
  readonly schedule: string;
  readonly instructorName: string;
  readonly course: string;
  readonly courseCode: string;
  readonly semesterAndYear: string;
  readonly createdAt: string;
  readonly updatedAt: string;
}

class CapturingEmailSender implements EmailSender {
  private readonly messages: EmailMessage[] = [];

  async send(message: EmailMessage): Promise<EmailSendResult> {
    this.messages.push(message);
    return { messageId: `portfolio-test-${this.messages.length}` };
  }

  async healthCheck() {
    return { status: 'console' as const };
  }

  latestCode(): string {
    const code = this.messages.at(-1)?.text?.match(/\b\d{6}\b/)?.[0];
    if (code === undefined) throw new Error('Verification code was not captured.');
    return code;
  }
}

function bearer(token: string) {
  return { authorization: `Bearer ${token}` };
}

function expectError(response: LightMyRequestResponse, status: number, code: string) {
  expect(response.statusCode).toBe(status);
  const body = response.json<ErrorEnvelope>();
  expect(body.error).toMatchObject({ code, requestId: response.headers['x-request-id'] });
  return body;
}

async function registerVerifiedUser(
  app: FastifyInstance,
  email: string,
  emailSender: CapturingEmailSender,
): Promise<Credentials> {
  const password = 'PortfolioPassword8';
  expect(
    (
      await app.inject({
        method: 'POST',
        url: '/api/v1/auth/register',
        payload: { firstName: 'Portfolio', lastName: 'Owner', email, password },
      })
    ).statusCode,
  ).toBe(201);
  expect(
    (
      await app.inject({
        method: 'POST',
        url: '/api/v1/auth/email-verification/verify',
        payload: { email, code: emailSender.latestCode() },
      })
    ).statusCode,
  ).toBe(200);
  const login = await app.inject({
    method: 'POST',
    url: '/api/v1/auth/login',
    payload: { email, password },
  });
  expect(login.statusCode).toBe(200);
  const session = login.json<{
    readonly data: {
      readonly user: { readonly id: string };
      readonly tokens: { readonly accessToken: string };
    };
  }>();
  return { userId: session.data.user.id, accessToken: session.data.tokens.accessToken };
}

const portfolioInput = {
  fullName: '  Portfolio Student  ',
  yearAndSection: '  4BSIT-1  ',
  schedule: '  Monday 8:00 AM - 9:30 AM  ',
  instructorName: '  Professor Example  ',
  course: '  Free Elective  ',
  courseCode: '  CCSFE4-18  ',
  semesterAndYear: '  2nd Semester, A.Y. 2025-2026  ',
};

describe.sequential('authenticated portfolio API with disposable MongoDB', () => {
  let app: FastifyInstance | undefined;
  let disposable: DisposableMongoDatabase | undefined;
  let services: AppServices | undefined;
  let firstUser: Credentials;
  let secondUser: Credentials;
  const emailSender = new CapturingEmailSender();

  beforeAll(async () => {
    disposable = await createDisposableMongoDatabase();
    await runMigrations(disposable.connection.db!);
    services = {
      ...createTestServices(),
      database: disposable.database,
      storage: new InMemoryTestStorage(),
      email: emailSender,
    };
    app = await buildApp({
      config: loadConfig({ NODE_ENV: 'test', LOG_LEVEL: 'silent' }),
      services,
      connectDatabase: false,
    });
    await app.ready();
    firstUser = await registerVerifiedUser(app, 'portfolio.one@example.edu', emailSender);
    secondUser = await registerVerifiedUser(app, 'portfolio.two@example.edu', emailSender);
  }, 120_000);

  afterAll(async () => {
    if (disposable !== undefined) await disposable.stop();
    if (app !== undefined) await app.close();
  }, 120_000);

  it('rejects every unauthenticated CRUD operation', async () => {
    const id = '0123456789abcdef01234567';
    for (const request of [
      { method: 'GET', url: '/api/v1/portfolios' },
      { method: 'POST', url: '/api/v1/portfolios', payload: portfolioInput },
      { method: 'GET', url: `/api/v1/portfolios/${id}` },
      { method: 'PATCH', url: `/api/v1/portfolios/${id}`, payload: { course: 'No' } },
      { method: 'DELETE', url: `/api/v1/portfolios/${id}` },
    ] as const) {
      expectError(await app!.inject(request), 401, 'UNAUTHORIZED');
    }
  });

  let portfolioId = '';

  it('creates, normalizes, safely projects, lists, and retrieves an owned portfolio', async () => {
    const created = await app!.inject({
      method: 'POST',
      url: '/api/v1/portfolios',
      headers: bearer(firstUser.accessToken),
      payload: portfolioInput,
    });
    expect(created.statusCode).toBe(201);
    const portfolio = created.json<{ readonly data: { readonly portfolio: PortfolioBody } }>().data
      .portfolio;
    portfolioId = portfolio.id;
    expect(portfolio).toMatchObject({
      fullName: 'Portfolio Student',
      yearAndSection: '4BSIT-1',
      course: 'Free Elective',
      courseCode: 'CCSFE4-18',
    });
    const serialized = JSON.stringify(portfolio);
    for (const forbidden of ['ownerId', 'userId', 'passwordHash', 'session', '__v']) {
      expect(serialized).not.toContain(forbidden);
    }

    const raw = await disposable!.connection.db!
      .collection<Record<string, unknown>>(COLLECTION_NAMES.portfolios)
      .findOne({ _id: new Types.ObjectId(portfolioId) });
    expect(raw?.ownerId?.toString()).toBe(firstUser.userId);

    const list = await app!.inject({
      method: 'GET',
      url: '/api/v1/portfolios',
      headers: bearer(firstUser.accessToken),
    });
    expect(list.statusCode).toBe(200);
    expect(
      list.json<{ readonly data: { readonly portfolios: PortfolioBody[] } }>().data.portfolios,
    ).toEqual([expect.objectContaining({ id: portfolioId, fullName: 'Portfolio Student' })]);

    const get = await app!.inject({
      method: 'GET',
      url: `/api/v1/portfolios/${portfolioId}`,
      headers: bearer(firstUser.accessToken),
    });
    expect(get.statusCode).toBe(200);
    expect(get.json()).toMatchObject({ data: { portfolio: { id: portfolioId } } });
  });

  it('persists allowed edits and rejects invalid or protected fields', async () => {
    const updated = await app!.inject({
      method: 'PATCH',
      url: `/api/v1/portfolios/${portfolioId}`,
      headers: bearer(firstUser.accessToken),
      payload: { course: '  Updated Course  ', semesterAndYear: 'Updated semester' },
    });
    expect(updated.statusCode).toBe(200);
    expect(updated.json()).toMatchObject({
      data: { portfolio: { id: portfolioId, course: 'Updated Course', semesterAndYear: 'Updated semester' } },
    });

    const persisted = await disposable!.connection.db!
      .collection<Record<string, unknown>>(COLLECTION_NAMES.portfolios)
      .findOne({ course: 'Updated Course' });
    expect(persisted).toMatchObject({ fullName: 'Portfolio Student' });
    expect(persisted?.ownerId?.toString()).toBe(firstUser.userId);

    for (const payload of [
      {},
      { fullName: '   ' },
      { ownerId: secondUser.userId },
      { userId: secondUser.userId, course: 'Ownership violation' },
      { createdAt: new Date().toISOString() },
    ]) {
      const response = await app!.inject({
        method: 'PATCH',
        url: `/api/v1/portfolios/${portfolioId}`,
        headers: bearer(firstUser.accessToken),
        payload,
      });
      expectError(response, 400, 'VALIDATION_ERROR');
    }

    const missingRequired = await app!.inject({
      method: 'POST',
      url: '/api/v1/portfolios',
      headers: bearer(firstUser.accessToken),
      payload: { ...portfolioInput, schedule: undefined },
    });
    expectError(missingRequired, 400, 'VALIDATION_ERROR');
  });

  it('rejects invalid title fields on create, patch and direct PDF generation', async () => {
    const limits = { fullName: 200, yearAndSection: 100, schedule: 200, instructorName: 200,
      course: 200, courseCode: 100, semesterAndYear: 100 };
    for (const [key, limit] of Object.entries(limits)) {
      for (const value of ['', '   ', 'x'.repeat(limit + 1)]) {
        for (const url of ['/api/v1/portfolios', '/api/v1/portfolios/export/pdf']) {
          expectError(await app!.inject({ method: 'POST', url,
            headers: bearer(firstUser.accessToken), payload: { ...portfolioInput, [key]: value },
          }), 400, 'VALIDATION_ERROR');
        }
        expectError(await app!.inject({ method: 'PATCH', url: `/api/v1/portfolios/${portfolioId}`,
          headers: bearer(firstUser.accessToken), payload: { [key]: value },
        }), 400, 'VALIDATION_ERROR');
      }
    }
  });

  it('keeps an incomplete legacy portfolio readable and editable but blocks its PDF export', async () => {
    const collection = disposable!.connection.db!.collection(COLLECTION_NAMES.portfolios);
    await collection.updateOne({ _id: new Types.ObjectId(portfolioId) }, { $set: { course: '' } });
    expect((await app!.inject({ method: 'GET', url: `/api/v1/portfolios/${portfolioId}`,
      headers: bearer(firstUser.accessToken),
    })).statusCode).toBe(200);
    expectError(await app!.inject({ method: 'GET', url: `/api/v1/portfolios/${portfolioId}/export/pdf`,
      headers: bearer(firstUser.accessToken),
    }), 400, 'VALIDATION_ERROR');
    expect((await app!.inject({ method: 'PATCH', url: `/api/v1/portfolios/${portfolioId}`,
      headers: bearer(firstUser.accessToken), payload: { course: 'Updated Course' },
    })).statusCode).toBe(200);
  });

  it('returns the same safe not-found response for another owner', async () => {
    for (const request of [
      { method: 'GET', url: `/api/v1/portfolios/${portfolioId}` },
      {
        method: 'PATCH',
        url: `/api/v1/portfolios/${portfolioId}`,
        payload: { course: 'Stolen' },
      },
      { method: 'DELETE', url: `/api/v1/portfolios/${portfolioId}` },
    ] as const) {
      expectError(
        await app!.inject({ ...request, headers: bearer(secondUser.accessToken) }),
        404,
        'PORTFOLIO_NOT_FOUND',
      );
    }

    const secondList = await app!.inject({
      method: 'GET',
      url: '/api/v1/portfolios',
      headers: bearer(secondUser.accessToken),
    });
    expect(secondList.statusCode).toBe(200);
    expect(secondList.json()).toMatchObject({ data: { portfolios: [] } });
  });

  it('enforces owner-scoped PDF export security on GET and POST endpoints', async () => {
    const firstProgram = PROFILE_OPTIONS.programs[0]!;
    const secondProgram = PROFILE_OPTIONS.programs[1]!;
    const users = disposable!.connection.db!.collection(COLLECTION_NAMES.users);
    await users.updateOne({ _id: new Types.ObjectId(firstUser.userId) }, { $set: { program: firstProgram } });
    await users.updateOne({ _id: new Types.ObjectId(secondUser.userId) }, { $set: { program: secondProgram } });
    // 1. Unauthenticated requests are rejected
    expectError(
      await app!.inject({ method: 'GET', url: `/api/v1/portfolios/${portfolioId}/export/pdf` }),
      401,
      'UNAUTHORIZED',
    );
    expectError(
      await app!.inject({
        method: 'POST',
        url: '/api/v1/portfolios/export/pdf',
        payload: portfolioInput,
      }),
      401,
      'UNAUTHORIZED',
    );

    // 2. Second user cannot export first user's portfolio via GET
    expectError(
      await app!.inject({
        method: 'GET',
        url: `/api/v1/portfolios/${portfolioId}/export/pdf`,
        headers: bearer(secondUser.accessToken),
      }),
      404,
      'PORTFOLIO_NOT_FOUND',
    );

    // 3. First user CAN export own portfolio via GET
    const firstExport = await app!.inject({
      method: 'GET',
      url: `/api/v1/portfolios/${portfolioId}/export/pdf`,
      headers: bearer(firstUser.accessToken),
    });
    expect(firstExport.statusCode).toBe(200);
    expect(firstExport.headers['content-type']).toBe('application/pdf');
    expect(firstExport.rawPayload.subarray(0, 5).toString()).toBe('%PDF-');
    const firstText = await extractAllPdfText(firstExport.rawPayload);
    expect(firstText).toContain(firstProgram);
    expect(firstText).not.toContain(secondProgram);

    // 4. Seed documents for both users and test POST /api/v1/portfolios/export/pdf
    const storage = services!.storage;
    const doc1Key = `users/${firstUser.userId}/documents/first_owner_cert.png`;
    const doc2Key = `users/${secondUser.userId}/documents/second_owner_secret.png`;
    await storage.put(doc1Key, Readable.from([SAMPLE_1X1_PNG]));
    await storage.put(doc2Key, Readable.from([SAMPLE_1X1_PNG]));

    await disposable!.connection.db!.collection(COLLECTION_NAMES.documents).insertOne({
      ownerId: new Types.ObjectId(firstUser.userId),
      categoryKey: 'certificates',
      folderKey: 'certificate-of-attendance',
      title: 'FirstUser_AllowedDoc_Title',
      description: 'First user certificate',
      reflection: 'First user personal reflection',
      objectKey: doc1Key,
      originalFileName: 'first_cert.png',
      mimeType: 'image/png',
      fileKind: 'image',
      extension: 'png',
      sizeBytes: SAMPLE_1X1_PNG.length,
      sha256: 'hash1',
      documentDate: new Date(),
      createdAt: new Date(),
      updatedAt: new Date(),
    });

    await disposable!.connection.db!.collection(COLLECTION_NAMES.documents).insertOne({
      ownerId: new Types.ObjectId(secondUser.userId),
      categoryKey: 'certificates',
      folderKey: 'certificate-of-attendance',
      title: 'SecondUser_ForbiddenSecret_Title',
      description: 'Second user secret doc',
      reflection: 'Second user private reflection',
      objectKey: doc2Key,
      originalFileName: 'second_cert.png',
      mimeType: 'image/png',
      fileKind: 'image',
      extension: 'png',
      sizeBytes: SAMPLE_1X1_PNG.length,
      sha256: 'hash2',
      documentDate: new Date(),
      createdAt: new Date(),
      updatedAt: new Date(),
    });

    const postExport = await app!.inject({
      method: 'POST',
      url: '/api/v1/portfolios/export/pdf',
      headers: bearer(firstUser.accessToken),
      payload: portfolioInput,
    });
    expect(postExport.statusCode).toBe(200);
    expect(postExport.headers['content-type']).toBe('application/pdf');

    const pdfBuffer = postExport.rawPayload;
    const decompressed = await extractAllPdfText(pdfBuffer);
    expect(decompressed).toContain(firstProgram);
    expect(decompressed).not.toContain(secondProgram);
    expectError(await app!.inject({ method: 'POST', url: '/api/v1/portfolios/export/pdf',
      headers: bearer(firstUser.accessToken), payload: { ...portfolioInput, program: secondProgram },
    }), 400, 'VALIDATION_ERROR');

    // Verify first owner's documents are present
    expect(decompressed).toContain('FirstUser_AllowedDoc_Title');

    // Verify second owner's documents are NEVER included
    expect(decompressed).not.toContain('SecondUser_ForbiddenSecret_Title');
    expect(decompressed).not.toContain('Second user secret doc');
    expect(decompressed).not.toContain('Second user private reflection');

    // Verify raw storage keys / private URLs are not leaked
    expect(decompressed).not.toContain(doc1Key);
    expect(decompressed).not.toContain(doc2Key);
  });

  it('exports more than 100 owner documents via bounded batches without changing the ordinary list cap', async () => {
    const ownerId = new Types.ObjectId();
    const otherOwnerId = new Types.ObjectId();
    const key = `users/${ownerId.toHexString()}/documents/batch.png`;
    const records = Array.from({ length: 110 }, (_, i) => portfolioDocument({
      ownerId, objectKey: `${key}-${i}`, title: `OwnerBatch_${String(i).padStart(3, '0')}`,
    }));
    for (const record of records) await services!.storage.put(record.objectKey, Readable.from([SAMPLE_1X1_PNG]));
    await disposable!.connection.db!.collection(COLLECTION_NAMES.documents).insertMany([
      ...records, portfolioDocument({ ownerId: otherOwnerId, objectKey: `${key}-other`, title: 'Forbidden_Batch_Owner' }),
    ]);
    const repository = createRepositories(disposable!.connection).documents;
    expect(await repository.listForOwner(ownerId, 500)).toHaveLength(100);
    const firstBatch = await repository.listPortfolioBatchForOwner(ownerId);
    expect(firstBatch).toHaveLength(100);
    const secondBatch = await repository.listPortfolioBatchForOwner(ownerId, firstBatch.at(-1)!._id);
    expect(secondBatch).toHaveLength(10);
    expect(new Set([...firstBatch, ...secondBatch].map((d) => d._id.toHexString())).size).toBe(110);
    expect([...firstBatch, ...secondBatch].every((d) => d.ownerId.equals(ownerId))).toBe(true);
    const bytes = await new PortfolioGeneratorService(disposable!.database, services!.storage)
      .generate(ownerId, PORTFOLIO_TEST_INFO);
    const text = await extractAllPdfText(bytes);
    for (const record of records) expect(text).toContain(record.title);
    expect(text).not.toContain('Forbidden_Batch_Owner');
    expect((await PDFDocument.load(bytes)).getPageCount()).toBeGreaterThan(110);
  });

  it('DOCX requires authentication and uses only the authenticated owner profile/evidence', async () => {
    const url = '/api/v1/portfolios/export/docx';
    expectError(await app!.inject({ method: 'POST', url, payload: portfolioInput }), 401, 'UNAUTHORIZED');
    expectError(await app!.inject({ method: 'POST', url, headers: bearer(firstUser.accessToken),
      payload: { ...portfolioInput, ownerId: secondUser.userId } }), 400, 'VALIDATION_ERROR');
    for (const [owner, included, excluded] of [
      [firstUser, 'FirstUser_AllowedDoc_Title', 'SecondUser_ForbiddenSecret_Title'],
      [secondUser, 'SecondUser_ForbiddenSecret_Title', 'FirstUser_AllowedDoc_Title'],
    ] as const) {
      const result = await app!.inject({ method: 'POST', url, headers: bearer(owner.accessToken), payload: portfolioInput });
      expect(result.statusCode, result.body.slice(0, 100)).toBe(200);
      expect(result.headers['content-type']).toContain('wordprocessingml.document');
      const parts = docxParts(result.rawPayload), body = parts.get('word/document.xml')!.toString();
      expect(body).toContain('New Era University');
      expect(body).toContain(included);
      expect(body).not.toContain(excluded);
      expect(body).not.toContain(`users/${owner.userId}`);
      expect([...parts.keys()].filter((p) => p.startsWith('word/media/')).length).toBeGreaterThan(1);
    }
  });

  it('physical POST export retrieves persisted attachments and embeds images plus every PDF page in order', async () => {
    const source = await PDFDocument.create();
    source.addPage([612, 792]).drawText('EVIDENCE PAGE ALPHA');
    source.addPage([612, 792]).drawText('EVIDENCE PAGE BETA');
    const sourceBytes = Buffer.from(await source.save());
    const ownerId = new Types.ObjectId(firstUser.userId);
    const imageKey = `users/${ownerId}/documents/qa-image.png`;
    const pdfKey = `users/${ownerId}/documents/qa-source.pdf`;
    const attachment = (key: string, order: number, kind: 'image' | 'pdf', sizeBytes: number) => ({
      id: String(order), objectKey: key, order, fileKind: kind, originalFileName: kind === 'pdf' ? 'source.pdf' : 'source.png',
      mimeType: kind === 'pdf' ? 'application/pdf' : 'image/png', extension: kind === 'pdf' ? 'pdf' : 'png', sizeBytes, sha256: 'a'.repeat(64),
    });
    await services!.storage.put(imageKey, Readable.from([SAMPLE_1X1_PNG]));
    await services!.storage.put(pdfKey, Readable.from([sourceBytes]));
    const record = portfolioDocument({ ownerId, title: 'Stored multipage evidence', objectKey: imageKey,
      attachments: [attachment(pdfKey, 1, 'pdf', sourceBytes.length), attachment(imageKey, 0, 'image', SAMPLE_1X1_PNG.length)],
    });
    await disposable!.connection.db!.collection(COLLECTION_NAMES.documents).insertOne(record);
    const exported = await app!.inject({ method: 'POST', url: '/api/v1/portfolios/export/pdf', headers: bearer(firstUser.accessToken), payload: PORTFOLIO_TEST_INFO });
    expect(exported.statusCode).toBe(200);
    expect(exported.headers['content-type']).toBe('application/pdf');
    const task = getDocument({ data: new Uint8Array(exported.rawPayload), useSystemFonts: true });
    try {
      const pdf = await task.promise;
      const pages: { text: string; images: number }[] = [];
      for (let n = 1; n <= pdf.numPages; n++) {
        const page = await pdf.getPage(n);
        pages.push({ text: (await page.getTextContent()).items.filter((item) => 'str' in item).map((item) => item.str).join(' '),
          images: (await page.getOperatorList()).fnArray.filter((op) => op === OPS.paintImageXObject || op === OPS.paintInlineImageXObject).length });
      }
      expect(pages[1]!.text).toContain('Stored multipage evidence');
      // Chapter and folder pages have background artwork, which is not evidence.
      const imageIndex = pages.findIndex((page, i) => i > 1 && page.images > 0 && !/^\s*(CHAPTER|Chapter) \d/.test(page.text));
      const alpha = pages.findIndex((page) => page.text.includes('EVIDENCE PAGE ALPHA'));
      const beta = pages.findIndex((page) => page.text.includes('EVIDENCE PAGE BETA'));
      expect(imageIndex).toBeGreaterThan(0);
      expect(alpha).toBe(imageIndex + 1);
      expect(beta).toBe(alpha + 1);
      expect(pages.map((p) => p.text).join(' ')).not.toContain('not embedded');
    } finally { await task.destroy(); }
    // Missing storage must fail the whole export, never return metadata-only success.
    await services!.storage.delete(pdfKey);
    const missing = await app!.inject({ method: 'POST', url: '/api/v1/portfolios/export/pdf', headers: bearer(firstUser.accessToken), payload: PORTFOLIO_TEST_INFO });
    expect(missing.statusCode).toBeGreaterThanOrEqual(400);
    await services!.storage.put(pdfKey, Readable.from([sourceBytes]));
  });

  it('exposes the effective template only to authenticated users and never permits student activation', async () => {
    const url='/api/v1/portfolios/template';
    expectError(await app!.inject({method:'GET',url}),401,'UNAUTHORIZED');
    const result=await app!.inject({method:'GET',url,headers:bearer(firstUser.accessToken)});
    expect(result.statusCode).toBe(200);
    expect(result.json().data.template).toEqual(EFFECTIVE_PORTFOLIO_TEMPLATE);
    expect((await app!.inject({method:'POST',url,headers:bearer(firstUser.accessToken),payload:{status:'active'}})).statusCode).toBe(404);
    expectError(await app!.inject({method:'POST',url:'/api/v1/portfolios/export/pdf',headers:bearer(firstUser.accessToken),
      payload:{...portfolioInput,templateId:'student-choice'}}),400,'VALIDATION_ERROR');
  });

  it('persists owner section-title text without an uploaded cover, reopens and exports it; legacy records remain valid', async () => {
    const create=await app!.inject({method:'POST',url:'/api/v1/portfolios',headers:bearer(firstUser.accessToken),
      payload:{...portfolioInput,creativeTitles:{certificates:' My saved section title '}}});
    expect(create.statusCode).toBe(201);
    const saved=create.json().data.portfolio;
    expect(saved.creativeTitles).toEqual({certificates:'My saved section title'});
    const url=`/api/v1/portfolios/${saved.id}`;
    const raw=await disposable!.connection.db!.collection(COLLECTION_NAMES.portfolios).findOne({_id:new Types.ObjectId(saved.id)});
    expect(raw?.creativeTitles).toEqual(saved.creativeTitles);
    expect((await app!.inject({method:'GET',url,headers:bearer(firstUser.accessToken)})).json().data.portfolio.creativeTitles).toEqual(saved.creativeTitles);
    const pdf=await app!.inject({method:'GET',url:`${url}/export/pdf`,headers:bearer(firstUser.accessToken)});
    expect(pdf.statusCode).toBe(200);expect(await extractAllPdfText(pdf.rawPayload)).toContain('My saved section title');
    const word=await app!.inject({method:'POST',url:'/api/v1/portfolios/export/docx',headers:bearer(firstUser.accessToken),
      payload:{...portfolioInput,creativeTitles:saved.creativeTitles}});
    expect(word.statusCode).toBe(200);expect(docxParts(word.rawPayload).get('word/document.xml')!.toString()).toContain('My saved section title');
    expectError(await app!.inject({method:'PATCH',url,headers:bearer(secondUser.accessToken),payload:{creativeTitles:{}}}),404,'PORTFOLIO_NOT_FOUND');
    expectError(await app!.inject({method:'PATCH',url,headers:bearer(firstUser.accessToken),payload:{creativeTitles:{unknown:'Bad'}}}),400,'VALIDATION_ERROR');
    expect((await app!.inject({method:'PATCH',url,headers:bearer(firstUser.accessToken),payload:{creativeTitles:{}}})).statusCode).toBe(200);
    expect((await app!.inject({method:'GET',url,headers:bearer(firstUser.accessToken)})).json().data.portfolio.creativeTitles ?? {}).toEqual({});
  });

  it('persists the typed assessment list, exports it, clears it, and rejects invalid or foreign edits', async () => {
    const assessmentList = [{ yearLevel: 2, courses: [{ name: 'Human Computer Interaction', assessments: ['Case Study'] }] }];
    const headers = bearer(firstUser.accessToken);
    const create = await app!.inject({ method: 'POST', url: '/api/v1/portfolios', headers, payload: portfolioInput });
    expect(create.json().data.portfolio).not.toHaveProperty('assessmentList');
    const url = `/api/v1/portfolios/${create.json().data.portfolio.id}`;
    const saved = await app!.inject({ method: 'PATCH', url, headers, payload: { assessmentList } });
    expect(saved.statusCode).toBe(200);
    expect((await app!.inject({ method: 'GET', url, headers })).json().data.portfolio.assessmentList).toEqual(assessmentList);
    const listed = (await app!.inject({ method: 'GET', url: '/api/v1/portfolios', headers })).json().data.portfolios;
    expect(listed.find((p: { id: string }) => url.endsWith(p.id)).assessmentList).toEqual(assessmentList);
    // Editing the title page leaves the list alone.
    expect((await app!.inject({ method: 'PATCH', url, headers, payload: { course: 'Capstone' } })).json().data.portfolio.assessmentList).toEqual(assessmentList);
    const pdf = await app!.inject({ method: 'GET', url: `${url}/export/pdf`, headers });
    expect(pdf.statusCode).toBe(200);
    expect(await extractAllPdfText(pdf.rawPayload)).toContain('Second Year Assessment');
    const word = await app!.inject({ method: 'POST', url: '/api/v1/portfolios/export/docx', headers, payload: { ...portfolioInput, assessmentList } });
    expect(docxParts(word.rawPayload).get('word/document.xml')!.toString()).toContain('Second Year Assessment');
    expectError(await app!.inject({ method: 'PATCH', url, headers: bearer(secondUser.accessToken), payload: { assessmentList } }), 404, 'PORTFOLIO_NOT_FOUND');
    expectError(await app!.inject({ method: 'PATCH', url, headers, payload: { assessmentList: [{ yearLevel: 5, courses: [] }] } }), 400, 'VALIDATION_ERROR');
    const cleared = await app!.inject({ method: 'PATCH', url, headers, payload: { assessmentList: [] } });
    expect(cleared.json().data.portfolio).not.toHaveProperty('assessmentList');
  });

  it('persists, validates, and resets owner template overrides per portfolio, reflected in GET and export', async () => {
    const create = await app!.inject({
      method: 'POST',
      url: '/api/v1/portfolios',
      headers: bearer(firstUser.accessToken),
      payload: { ...portfolioInput, fullName: 'Override Student' },
    });
    expect(create.statusCode).toBe(201);
    const pId = create.json().data.portfolio.id;
    const url = `/api/v1/portfolios/${pId}`;

    const templateOverrides = {
      designVersion: 2,
      includeTableOfContents: false,
      sections: [
        { key: 'certificates', order: 0, label: 'Verified Certifications' },
        { key: 'curriculum-vitae', order: 1 },
      ],
    };

    // Owner saves templateOverrides
    const patch = await app!.inject({
      method: 'PATCH',
      url,
      headers: bearer(firstUser.accessToken),
      payload: { templateOverrides },
    });
    expect(patch.statusCode).toBe(200);
    expect(patch.json().data.portfolio.templateOverrides).toEqual(templateOverrides);

    // GET returns saved templateOverrides
    const getRes = await app!.inject({ method: 'GET', url, headers: bearer(firstUser.accessToken) });
    expect(getRes.statusCode).toBe(200);
    expect(getRes.json().data.portfolio.templateOverrides).toEqual(templateOverrides);

    // Owner scoping: secondUser cannot PATCH firstUser's portfolio overrides
    const unauthorizedPatch = await app!.inject({
      method: 'PATCH',
      url,
      headers: bearer(secondUser.accessToken),
      payload: { templateOverrides: null },
    });
    expectError(unauthorizedPatch, 404, 'PORTFOLIO_NOT_FOUND');

    // Validation: invalid overrides return 400 VALIDATION_ERROR
    const invalidPatch = await app!.inject({
      method: 'PATCH',
      url,
      headers: bearer(firstUser.accessToken),
      payload: { templateOverrides: { unknownField: 123 } },
    });
    expectError(invalidPatch, 400, 'VALIDATION_ERROR');

    // Export PDF respects templateOverrides (TOC omitted when false)
    const exportPdf = await app!.inject({
      method: 'GET',
      url: `${url}/export/pdf`,
      headers: bearer(firstUser.accessToken),
    });
    expect(exportPdf.statusCode).toBe(200);
    const pdfText = await extractAllPdfText(exportPdf.rawPayload);
    expect(pdfText).not.toContain('Table of Contents');

    // Reset overrides to null restores default institutional template
    const reset = await app!.inject({
      method: 'PATCH',
      url,
      headers: bearer(firstUser.accessToken),
      payload: { templateOverrides: null },
    });
    expect(reset.statusCode).toBe(200);
    expect(reset.json().data.portfolio.templateOverrides).toBeUndefined();

    // Verify DB record has templateOverrides unset
    const raw = await disposable!.connection.db!.collection(COLLECTION_NAMES.portfolios).findOne({
      _id: new Types.ObjectId(pId),
    });
    expect(raw?.templateOverrides).toBeUndefined();

    // Export PDF now has Table of Contents again
    const resetPdf = await app!.inject({
      method: 'GET',
      url: `${url}/export/pdf`,
      headers: bearer(firstUser.accessToken),
    });
    expect(resetPdf.statusCode).toBe(200);
    const resetPdfText = await extractAllPdfText(resetPdf.rawPayload);
    expect(resetPdfText).toContain('Table of Contents');
  });

  it('persists student title-page, font and College Report formats and applies them to export', async () => {
    const create = await app!.inject({ method: 'POST', url: '/api/v1/portfolios', headers: bearer(firstUser.accessToken),
      payload: { ...portfolioInput, fullName: 'Format Student' } });
    expect(create.statusCode).toBe(201);
    const url = `/api/v1/portfolios/${create.json().data.portfolio.id}`;
    const templateOverrides = {
      designVersion: 2,
      titlePage: { title: 'LEARNING PORTFOLIO', subtitle: '', showSeal: false, fields: [{ key: 'instructorName', label: 'Adviser', order: 1 }] },
      typography: { fontFamily: 'tinos', fontSize: 11, lineSpacing: 'single' },
      collegeReport: { sections: [{ id: 's02', enabled: false }], questions: [{ key: 's01-q01', text: 'Asked questions in class' }] },
    };
    const patch = await app!.inject({ method: 'PATCH', url, headers: bearer(firstUser.accessToken), payload: { templateOverrides } });
    expect(patch.statusCode).toBe(200);
    expect(patch.json().data.portfolio.templateOverrides).toEqual(templateOverrides);
    expect((await app!.inject({ method: 'GET', url, headers: bearer(firstUser.accessToken) })).json().data.portfolio.templateOverrides)
      .toEqual(templateOverrides);
    expectError(await app!.inject({ method: 'PATCH', url, headers: bearer(firstUser.accessToken),
      payload: { templateOverrides: { typography: { fontFamily: 'comic-sans' } } } }), 400, 'VALIDATION_ERROR');
    const exported = await app!.inject({ method: 'GET', url: `${url}/export/pdf`, headers: bearer(firstUser.accessToken) });
    expect(exported.statusCode).toBe(200);
    const text = await extractAllPdfText(exported.rawPayload);
    expect(text).toContain('LEARNING PORTFOLIO');
    expect(text).toContain('Adviser');
    expect(text).not.toContain('Standard Title Page');
  });

  it('deletes only the authenticated owner portfolio', async () => {
    const deleted = await app!.inject({
      method: 'DELETE',
      url: `/api/v1/portfolios/${portfolioId}`,
      headers: bearer(firstUser.accessToken),
    });
    expect(deleted.statusCode).toBe(200);
    expect(deleted.json()).toMatchObject({ data: { status: 'deleted', portfolioId } });

    const missing = await app!.inject({
      method: 'GET',
      url: `/api/v1/portfolios/${portfolioId}`,
      headers: bearer(firstUser.accessToken),
    });
    expectError(missing, 404, 'PORTFOLIO_NOT_FOUND');
  });
});
