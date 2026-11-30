import type { FastifyBaseLogger } from 'fastify';
import type { Types } from 'mongoose';
import { AppError } from '../../common/errors/app-error.js';
import { createRepositories } from '../../database/repositories/index.js';
import type { DatabaseConnection } from '../../infrastructure/database/database-connection.js';
import { registerModels } from '../../infrastructure/database/model-registry.js';
import type { ObjectStorage } from '../../infrastructure/storage/object-storage.js';
import { verifyPassword } from './auth.crypto.js';

export interface AccountDeletionResult {
  /** Stored files that could not be removed and were left for cleanup. */
  readonly storageFailures: number;
}

/**
 * Permanently deletes a student's account and everything it owns.
 *
 * The password is checked again so a stolen access token alone cannot erase
 * an account. Database records go first, in one transaction, so a failure
 * leaves the account intact and the student can retry. Stored files are
 * removed afterwards; the keys are collected first because the records that
 * point at them are gone by then.
 */
export class AccountDeletionService {
  constructor(
    private readonly database: DatabaseConnection,
    private readonly storage: ObjectStorage,
    private readonly logger: Pick<FastifyBaseLogger, 'warn' | 'info'>,
  ) {}

  async deleteAccount(
    userId: Types.ObjectId,
    sessionId: Types.ObjectId,
    password: string,
  ): Promise<AccountDeletionResult> {
    const connection = this.database.mongooseConnection;
    if (this.database.status !== 'connected' || connection === undefined) {
      throw new AppError(503, 'AUTH_UNAVAILABLE', 'Authentication is temporarily unavailable.');
    }
    const repositories = createRepositories(connection);
    const models = registerModels(connection);

    const user = await repositories.users.findByIdWithPassword(userId);
    if (user === null || user.status !== 'active' || !await verifyPassword(user.passwordHash, password)) {
      throw new AppError(400, 'INVALID_PASSWORD', 'Password is incorrect.');
    }

    const documents = await models.Document.find({ ownerId: userId })
      .select('objectKey attachments.objectKey')
      .lean()
      .exec();
    const objectKeys = new Set<string>();
    for (const document of documents) {
      objectKeys.add(document.objectKey);
      for (const attachment of document.attachments ?? []) {
        objectKeys.add(attachment.objectKey);
      }
    }
    if (user.avatarObjectKey !== undefined && user.avatarObjectKey.trim().length > 0) {
      objectKeys.add(user.avatarObjectKey);
    }

    const databaseSession = await connection.startSession();
    try {
      await databaseSession.withTransaction(async () => {
        const now = new Date();
        const session = await models.Session.exists({
          _id: sessionId, userId, revokedAt: { $exists: false }, expiresAt: { $gt: now },
        }).session(databaseSession);
        if (session === null) throw new AppError(401, 'UNAUTHORIZED', 'Authentication is required.');

        const options = { session: databaseSession };
        await models.Document.deleteMany({ ownerId: userId }, options).exec();
        await models.Portfolio.deleteMany({ ownerId: userId }, options).exec();
        await models.CollegeReport.deleteMany({ ownerId: userId }, options).exec();
        await models.OneTimeCode.deleteMany({ userId }, options).exec();
        await models.Session.deleteMany({ userId }, options).exec();
        await models.User.deleteOne({ _id: userId }, options).exec();
      });
    } finally {
      await databaseSession.endSession();
    }

    let storageFailures = 0;
    for (const key of objectKeys) {
      try {
        await this.storage.delete(key);
      } catch {
        storageFailures += 1;
      }
    }
    if (storageFailures > 0) {
      // Counts only: object keys are internal and the user no longer exists.
      this.logger.warn(
        { storageFailures, storedObjects: objectKeys.size },
        'Account deleted but some stored files could not be removed',
      );
    }
    this.logger.info({ storedObjects: objectKeys.size }, 'Account deleted');
    return { storageFailures };
  }
}
