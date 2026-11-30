import type { FastifyInstance } from 'fastify';
import { Types } from 'mongoose';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { buildApp } from '../../src/app.js';
import { loadConfig } from '../../src/config/env.js';
import { COLLECTION_NAMES } from '../../src/database/collection-names.js';
import { runMigrations } from '../../src/database/migrations/migration-runner.js';
import type { ObjectStorage } from '../../src/infrastructure/storage/object-storage.js';
import { createTestServices } from '../helpers/build-test-app.js';
import { createDisposableMongoDatabase, type DisposableMongoDatabase } from '../helpers/disposable-mongodb.js';

interface SessionBody { data: { user: { id: string }; tokens: { accessToken: string; refreshToken: string } } }

class RecordingStorage implements ObjectStorage {
  readonly deleted: string[] = [];
  async put(key: string) { return { key, sizeBytes: 1 }; }
  async get(): Promise<never> { throw new Error('not used'); }
  async delete(key: string) { this.deleted.push(key); }
  async exists() { return true; }
  async healthCheck() { return { status: 'local' as const }; }
}

describe.sequential('Account deletion (disposable MongoDB only)', () => {
  let database: DisposableMongoDatabase;
  let app: FastifyInstance;
  let latestCode = '';
  let requestNumber = 0;
  const storage = new RecordingStorage();
  const email = 'delete-me@example.test';
  const otherEmail = 'keep-me@example.test';
  const password = 'DeleteMePassword9';

  const post = (path: string, payload: Record<string, string>, token?: string) => app.inject({
    method: 'POST', url: `/api/v1/auth/${path}`, payload,
    remoteAddress: `127.0.1.${++requestNumber}`,
    ...(token === undefined ? {} : { headers: { authorization: `Bearer ${token}` } }),
  });

  async function signUp(address: string): Promise<SessionBody['data']> {
    expect((await post('register', { email: address, firstName: 'Grad', lastName: 'Student', password })).statusCode).toBe(201);
    const verified = await post('email-verification/verify', { email: address, code: latestCode });
    expect(verified.statusCode).toBe(200);
    return verified.json<SessionBody>().data;
  }

  function documentFor(ownerId: Types.ObjectId, key: string, attachmentKey?: string) {
    return {
      ownerId, categoryKey: 'certificates', folderKey: 'seminars', title: 'Seminar',
      originalFileName: 'seminar.pdf', mimeType: 'application/pdf', fileKind: 'pdf',
      extension: 'pdf', sizeBytes: 10, sha256: 'a'.repeat(64), objectKey: key,
      attachments: attachmentKey === undefined ? [] : [{
        id: 'page-2', originalFileName: 'page2.jpg', objectKey: attachmentKey,
      }],
      createdAt: new Date(), updatedAt: new Date(),
    };
  }

  beforeAll(async () => {
    database = await createDisposableMongoDatabase();
    await runMigrations(database.connection.db!);
    app = await buildApp({ config: loadConfig({ NODE_ENV: 'test', LOG_LEVEL: 'silent' }), connectDatabase: false,
      services: { ...createTestServices(), database: database.database, storage, email: {
        async send(message) {
          latestCode = message.text?.match(/code is ([0-9]{6})\./)?.[1] ?? '';
          return { messageId: 'test-only' };
        },
        async healthCheck() { return { status: 'console' as const }; },
      } },
    });
    await app.ready();
  });
  afterAll(async () => { await database?.stop(); await app?.close(); });

  it('requires a token and the correct password, then removes only that account and its files', async () => {
    const session = await signUp(email);
    const other = await signUp(otherEmail);
    const ownerId = new Types.ObjectId(session.user.id);
    const otherId = new Types.ObjectId(other.user.id);
    const db = database.connection.db!;
    await db.collection(COLLECTION_NAMES.users).updateOne({ _id: ownerId }, { $set: { avatarObjectKey: 'users/me/avatar.png' } });
    await db.collection(COLLECTION_NAMES.documents).insertMany([
      documentFor(ownerId, 'documents/mine-1.pdf', 'documents/mine-1-page2.jpg'),
      documentFor(otherId, 'documents/theirs-1.pdf'),
    ]);
    await db.collection(COLLECTION_NAMES.portfolios).insertMany([{ ownerId }, { ownerId: otherId }]);

    expect((await post('account/delete', { password })).statusCode).toBe(401);
    const wrong = await post('account/delete', { password: 'WrongPassword9' }, session.tokens.accessToken);
    expect(wrong.statusCode).toBe(400);
    expect(wrong.json()).toMatchObject({ error: { code: 'INVALID_PASSWORD' } });
    expect(await db.collection(COLLECTION_NAMES.users).countDocuments({ _id: ownerId })).toBe(1);
    expect(storage.deleted).toEqual([]);

    const deleted = await post('account/delete', { password }, session.tokens.accessToken);
    expect(deleted.statusCode).toBe(200);
    expect(deleted.json()).toMatchObject({ data: { status: 'accountDeleted' } });

    expect(await db.collection(COLLECTION_NAMES.users).countDocuments({ _id: ownerId })).toBe(0);
    expect(await db.collection(COLLECTION_NAMES.documents).countDocuments({ ownerId })).toBe(0);
    expect(await db.collection(COLLECTION_NAMES.portfolios).countDocuments({ ownerId })).toBe(0);
    expect(await db.collection(COLLECTION_NAMES.sessions).countDocuments({ userId: ownerId })).toBe(0);
    expect(await db.collection(COLLECTION_NAMES.oneTimeCodes).countDocuments({ userId: ownerId })).toBe(0);
    expect(storage.deleted.sort()).toEqual(
      ['documents/mine-1-page2.jpg', 'documents/mine-1.pdf', 'users/me/avatar.png'],
    );

    // The other student is untouched.
    expect(await db.collection(COLLECTION_NAMES.users).countDocuments({ _id: otherId })).toBe(1);
    expect(await db.collection(COLLECTION_NAMES.documents).countDocuments({ ownerId: otherId })).toBe(1);
    expect(await db.collection(COLLECTION_NAMES.portfolios).countDocuments({ ownerId: otherId })).toBe(1);

    // The old tokens no longer work and the email can be registered again.
    expect((await post('refresh', { refreshToken: session.tokens.refreshToken })).statusCode).toBe(401);
    expect((await post('login', { email, password })).statusCode).toBe(401);
    expect((await post('register', { email, firstName: 'Grad', lastName: 'Student', password })).statusCode).toBe(201);
  });
});
