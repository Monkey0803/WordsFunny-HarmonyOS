import { cloudCommon, cloudDatabase } from '@kit.CloudFoundationKit';
import { Constants } from '../common/Constants';
import { Logger } from '../common/Logger';
import { AppEvents } from '../common/AppEvents';
import { ProgressRepository } from '../repository/ProgressRepository';
import { CredentialStore } from './CredentialStore';

export enum SyncState {
  IDLE = 'idle',
  SYNCING = 'syncing',
  DONE = 'done',
  SKIPPED = 'skipped',
  FAILED = 'failed',
}

export interface SyncResult {
  state: SyncState;
  pushed: number;
  pulled: number;
  message: string;
}

/**
 * Cloud object types. The class names must match the object types created in
 * AppGallery Connect and exported into rawfile/app-schema.json.
 */
class WordProgressEntity extends cloudDatabase.DatabaseObject {
  unionId: string = '';
  wordSlug: string = '';
  doneAt: number = 0;
  updatedAt: number = 0;
  deleted: number = 0;
}

class StarBookEntity extends cloudDatabase.DatabaseObject {
  unionId: string = '';
  bookSlug: string = '';
  updatedAt: number = 0;
  deleted: number = 0;
}

/** Supplies the AGC credential that Cloud Foundation attaches to each call. */
class TokenAuthProvider implements cloudCommon.AuthProvider {
  private token: string = '';

  constructor(token: string) {
    this.token = token;
  }

  async getAccessToken(isForceRefresh: boolean): Promise<string> {
    return this.token;
  }
}

/**
 * Local-first cloud sync.
 *
 * The local database is always the source of truth for reading and writing;
 * this service only reconciles it with AGC Cloud Database. Conflicts resolve by
 * last-write-wins on `updatedAt`, and deletions travel as tombstones so a row
 * deleted on one device is not resurrected by another.
 */
export class SyncService {
  private static initialised: boolean = false;

  private static finish(state: SyncState, pushed: number, pulled: number, message: string): SyncResult {
    const result: SyncResult = { state: state, pushed: pushed, pulled: pulled, message: message };
    AppStorage.setOrCreate<string>('syncState', state as string);
    AppStorage.setOrCreate<string>('syncMessage', message);
    return result;
  }

  private static ensureInit(token: string): void {
    if (SyncService.initialised) {
      return;
    }
    const provider: TokenAuthProvider = new TokenAuthProvider(token);
    const databaseOptions: cloudCommon.DatabaseOptions = { schema: Constants.CLOUD_SCHEMA };
    const options: cloudCommon.CloudOptions = {
      region: cloudCommon.CloudRegion.CHINA,
      authProvider: provider,
      databaseOptions: databaseOptions,
    };
    cloudCommon.init(options);
    SyncService.initialised = true;
  }

  static async sync(ownerKey: string): Promise<SyncResult> {
    if (ownerKey === Constants.OWNER_LOCAL) {
      return SyncService.finish(SyncState.SKIPPED, 0, 0, '登录华为账号后可云同步');
    }
    const token: string = await CredentialStore.readToken();
    if (token.length === 0) {
      return SyncService.finish(SyncState.SKIPPED, 0, 0, '缺少账号凭据，请重新登录');
    }
    SyncService.finish(SyncState.SYNCING, 0, 0, '正在同步…');

    try {
      SyncService.ensureInit(token);
      const progressZone: cloudDatabase.DatabaseZone = cloudDatabase.zone(Constants.CLOUD_ZONE);
      const starZone: cloudDatabase.DatabaseZone = cloudDatabase.zone(Constants.CLOUD_ZONE);

      const progressObjects: WordProgressEntity[] = [];
      for (const row of await ProgressRepository.allProgressRows(ownerKey)) {
        const entity: WordProgressEntity = new WordProgressEntity();
        entity.unionId = ownerKey;
        entity.wordSlug = row.wordSlug;
        entity.doneAt = row.doneAt;
        entity.updatedAt = row.updatedAt;
        entity.deleted = 0;
        progressObjects.push(entity);
      }
      const starObjects: StarBookEntity[] = [];
      for (const row of await ProgressRepository.allStarRows(ownerKey)) {
        const entity: StarBookEntity = new StarBookEntity();
        entity.unionId = ownerKey;
        entity.bookSlug = row.bookSlug;
        entity.updatedAt = row.updatedAt;
        entity.deleted = 0;
        starObjects.push(entity);
      }
      for (const op of await ProgressRepository.pendingDeletes(ownerKey)) {
        if (op.entity === ProgressRepository.ENTITY_PROGRESS) {
          const entity: WordProgressEntity = new WordProgressEntity();
          entity.unionId = ownerKey;
          entity.wordSlug = op.key;
          entity.doneAt = 0;
          entity.updatedAt = op.updatedAt;
          entity.deleted = 1;
          progressObjects.push(entity);
        } else if (op.entity === ProgressRepository.ENTITY_STAR) {
          const entity: StarBookEntity = new StarBookEntity();
          entity.unionId = ownerKey;
          entity.bookSlug = op.key;
          entity.updatedAt = op.updatedAt;
          entity.deleted = 1;
          starObjects.push(entity);
        }
      }

      let pushed: number = 0;
      if (progressObjects.length > 0) {
        pushed += await progressZone.upsert(progressObjects);
      }
      if (starObjects.length > 0) {
        pushed += await starZone.upsert(starObjects);
      }

      let pulled: number = 0;
      const progressQuery: cloudDatabase.DatabaseQuery<WordProgressEntity> =
        new cloudDatabase.DatabaseQuery<WordProgressEntity>(WordProgressEntity);
      progressQuery.equalTo('unionId', ownerKey);
      const remoteProgress: WordProgressEntity[] = await progressZone.query(progressQuery);
      for (const remote of remoteProgress) {
        const localUpdatedAt: number = await ProgressRepository.localUpdatedAt(ownerKey, remote.wordSlug);
        if (remote.updatedAt <= localUpdatedAt) {
          continue;
        }
        if (remote.deleted === 1) {
          await ProgressRepository.removeProgressRow(ownerKey, remote.wordSlug);
        } else {
          await ProgressRepository.applyRemoteDone(ownerKey, remote.wordSlug, remote.doneAt, remote.updatedAt);
        }
        pulled += 1;
      }

      const starQuery: cloudDatabase.DatabaseQuery<StarBookEntity> =
        new cloudDatabase.DatabaseQuery<StarBookEntity>(StarBookEntity);
      starQuery.equalTo('unionId', ownerKey);
      const remoteStars: StarBookEntity[] = await starZone.query(starQuery);
      for (const remote of remoteStars) {
        if (remote.deleted === 1) {
          await ProgressRepository.removeStarRow(ownerKey, remote.bookSlug);
        } else {
          await ProgressRepository.applyRemoteStar(ownerKey, remote.bookSlug, remote.updatedAt);
        }
        pulled += 1;
      }

      await ProgressRepository.clearPending(ownerKey);
      AppEvents.bumpRevision();
      Logger.info(Constants.TAG, `sync done: pushed ${pushed}, merged ${pulled}`);
      return SyncService.finish(
        SyncState.DONE, pushed, pulled, `同步完成：上传 ${pushed} 条，合并 ${pulled} 条`,
      );
    } catch (err) {
      Logger.error(Constants.TAG, `sync failed: ${err}`);
      return SyncService.finish(SyncState.FAILED, 0, 0, `同步失败：${err}`);
    }
  }
}
