import { preferences, relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { fileIo, ReadOptions, statfs, WriteOptions } from '@kit.CoreFileKit';
import { zlib } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { Constants } from '../common/Constants';
import { Logger } from '../common/Logger';
import { LocalSchema } from './LocalSchema';
import { PreferencesService } from '../service/PreferencesService';

/** Shape of rawfile/wordsfunny/meta.json produced by tools/dataset. */
export interface ImportMeta {
  dataVersion: string;
  source: string;
  generatedAt: string;
  books: number;
  words: number;
  detailRows: number;
  dbBytes: number;
  zipBytes: number;
  dbEntry: string;
}

export enum ImportStage {
  CHECKING = 'checking',
  COPYING = 'copying',
  EXTRACTING = 'extracting',
  OPENING = 'opening',
  READY = 'ready',
}

export type ImportProgress = (stage: ImportStage, percent: number, message: string) => void;

/**
 * Owns the offline corpus database.
 *
 * The corpus is shipped as a pre-built SQLite file inside a zip in rawfile.
 * On first launch (or when meta.json's dataVersion changes) the zip is copied
 * out of the HAP into the cache, extracted into the directory relationalStore
 * resolves `customDir` to, and then opened through that same `customDir` — so the
 * store path is explicit rather than relying on relationalStore's default layout.
 *
 * That directory is `<databaseDir>/rdb/<customDir>/`: relationalStore appends
 * `customDir` under its own `rdb` root, which is not what the SDK wording suggests.
 * Extracting one level too high makes the store silently create an empty database
 * instead of opening the corpus; assertCorpus() is what catches it.
 */
export class DatabaseManager {
  private static store: relationalStore.RdbStore | undefined = undefined;

  static getStore(): relationalStore.RdbStore {
    const store = DatabaseManager.store;
    if (store === undefined) {
      throw new Error('DatabaseManager.init() has not completed yet');
    }
    return store;
  }

  static isReady(): boolean {
    return DatabaseManager.store !== undefined;
  }

  /** Directory that holds the imported corpus, matching where the store looks. */
  static databaseDirOf(context: common.UIAbilityContext): string {
    return `${context.databaseDir}/${Constants.DB_STORE_ROOT}/${Constants.DB_CUSTOM_DIR}`;
  }

  static databasePathOf(context: common.UIAbilityContext): string {
    return `${DatabaseManager.databaseDirOf(context)}/${Constants.DB_NAME}`;
  }

  static async init(context: common.UIAbilityContext, onProgress?: ImportProgress): Promise<void> {
    PreferencesService.init(context);
    const meta: ImportMeta = DatabaseManager.loadMeta(context);
    const dbDir: string = DatabaseManager.databaseDirOf(context);
    const dbPath: string = DatabaseManager.databasePathOf(context);
    const currentVersion: string = PreferencesService.getString(Constants.KEY_DATA_VERSION, '');

    const needsImport: boolean = currentVersion !== meta.dataVersion
      || !DatabaseManager.exists(dbPath);
    if (needsImport) {
      Logger.info(Constants.TAG, `importing corpus ${meta.dataVersion} (${meta.books} books, ${meta.words} words)`);
      await DatabaseManager.importCorpus(context, dbDir, dbPath, meta, onProgress);
      PreferencesService.putString(Constants.KEY_DATA_VERSION, meta.dataVersion);
    }

    DatabaseManager.report(onProgress, ImportStage.OPENING, 100, '打开词库');
    const config: relationalStore.StoreConfig = {
      name: Constants.DB_NAME,
      securityLevel: relationalStore.SecurityLevel.S1,
      customDir: Constants.DB_CUSTOM_DIR,
    };
    const store: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
    DatabaseManager.store = store;
    await DatabaseManager.ensureLocalTables(store);
    await DatabaseManager.assertCorpus(store, meta);
    DatabaseManager.report(onProgress, ImportStage.READY, 100, '就绪');
    Logger.info(Constants.TAG, 'corpus ready');
  }

  /** Verifies the opened store really carries the corpus; fails loudly if not. */
  private static async assertCorpus(store: relationalStore.RdbStore, meta: ImportMeta): Promise<void> {
    const resultSet: relationalStore.ResultSet = await store.querySql('SELECT COUNT(*) AS n FROM Word');
    let count: number = 0;
    try {
      if (resultSet.goToFirstRow()) {
        count = resultSet.getLong(resultSet.getColumnIndex('n'));
      }
    } finally {
      resultSet.close();
    }
    if (count !== meta.words) {
      throw new Error(`词库校验失败：本地 ${count} 个单词，期望 ${meta.words} 个。请清除应用数据后重试。`);
    }
  }

  private static async ensureLocalTables(store: relationalStore.RdbStore): Promise<void> {
    for (const ddl of LocalSchema.DDL) {
      await store.executeSql(ddl);
    }
  }

  private static async importCorpus(
    context: common.UIAbilityContext,
    dbDir: string,
    dbPath: string,
    meta: ImportMeta,
    onProgress?: ImportProgress,
  ): Promise<void> {
    DatabaseManager.report(onProgress, ImportStage.CHECKING, 0, '检查存储空间');
    const required: number = meta.dbBytes + meta.zipBytes + 32 * 1024 * 1024;
    const free: number = statfs.getFreeSizeSync(context.databaseDir);
    if (free < required) {
      const needMb: number = Math.ceil(required / 1048576);
      const freeMb: number = Math.floor(free / 1048576);
      throw new Error(`存储空间不足：需要约 ${needMb} MB，可用 ${freeMb} MB`);
    }

    if (!DatabaseManager.exists(dbDir)) {
      fileIo.mkdirSync(dbDir, true);
    }
    // Drop stale artefacts so a failed earlier attempt cannot be picked up.
    DatabaseManager.safeUnlink(dbPath);
    const zipPath: string = `${context.cacheDir}/wordsfunny-corpus.zip`;
    DatabaseManager.safeUnlink(zipPath);

    DatabaseManager.report(onProgress, ImportStage.COPYING, 0, '释放词库安装包');
    await DatabaseManager.copyRawFile(context, Constants.RAW_DB_ZIP, zipPath, (ratio: number) => {
      DatabaseManager.report(onProgress, ImportStage.COPYING, ratio * 78, '释放词库安装包');
    });

    DatabaseManager.report(onProgress, ImportStage.EXTRACTING, 80, '解压词库');
    await zlib.decompressFile(zipPath, dbDir);
    DatabaseManager.safeUnlink(zipPath);

    const stat = fileIo.statSync(dbPath);
    if (stat.size !== meta.dbBytes) {
      DatabaseManager.safeUnlink(dbPath);
      throw new Error(`词库解压校验失败：得到 ${stat.size} 字节，期望 ${meta.dbBytes} 字节`);
    }
  }

  /** Streams a rawfile asset to disk in chunks to keep memory bounded. */
  private static async copyRawFile(
    context: common.UIAbilityContext,
    rawPath: string,
    destPath: string,
    onRatio?: (ratio: number) => void,
  ): Promise<void> {
    const raw = await context.resourceManager.getRawFd(rawPath);
    const dest = fileIo.openSync(
      destPath,
      fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC,
    );
    const chunkSize: number = 1024 * 1024;
    const buffer: ArrayBuffer = new ArrayBuffer(chunkSize);
    let position: number = 0;
    try {
      while (position < raw.length) {
        const want: number = Math.min(chunkSize, raw.length - position);
        const readOptions: ReadOptions = { offset: raw.offset + position, length: want };
        const readLength: number = fileIo.readSync(raw.fd, buffer, readOptions);
        if (readLength <= 0) {
          break;
        }
        const writeOptions: WriteOptions = { length: readLength };
        fileIo.writeSync(dest.fd, buffer, writeOptions);
        position += readLength;
        if (onRatio !== undefined) {
          onRatio(position / raw.length);
        }
      }
    } finally {
      fileIo.closeSync(dest);
    }
    if (position !== raw.length) {
      throw new Error(`rawfile 复制不完整：${position} / ${raw.length}`);
    }
  }

  private static loadMeta(context: common.UIAbilityContext): ImportMeta {
    const bytes: Uint8Array = context.resourceManager.getRawFileContentSync(Constants.RAW_META);
    const text: string = util.TextDecoder.create('utf-8').decodeToString(bytes);
    const meta = JSON.parse(text) as ImportMeta;
    return meta;
  }

  private static exists(path: string): boolean {
    try {
      return fileIo.accessSync(path);
    } catch (err) {
      return false;
    }
  }

  private static safeUnlink(path: string): void {
    try {
      if (fileIo.accessSync(path)) {
        fileIo.unlinkSync(path);
      }
    } catch (err) {
      // best effort
    }
  }

  private static report(
    onProgress: ImportProgress | undefined,
    stage: ImportStage,
    percent: number,
    message: string,
  ): void {
    if (onProgress !== undefined) {
      onProgress(stage, percent, message);
    }
  }

  /** Removes the imported corpus so the next init re-imports it. */
  static async resetImport(context: common.UIAbilityContext): Promise<void> {
    const store: relationalStore.RdbStore | undefined = DatabaseManager.store;
    DatabaseManager.store = undefined;
    if (store !== undefined) {
      // Close before deleting: otherwise the store keeps writing to the unlinked
      // file and the deletion can appear to have no effect.
      await store.close();
    }
    const dbPath: string = DatabaseManager.databasePathOf(context);
    DatabaseManager.safeUnlink(`${dbPath}-wal`);
    DatabaseManager.safeUnlink(`${dbPath}-shm`);
    // relationalStore also keeps double-write and comparison sidecars next to the
    // store file; leaving them behind leaves stale pages for the next import.
    DatabaseManager.safeUnlink(`${dbPath}-dwr`);
    DatabaseManager.safeUnlink(`${dbPath}-compare`);
    DatabaseManager.safeUnlink(dbPath);
    PreferencesService.remove(Constants.KEY_DATA_VERSION);
    Logger.info(Constants.TAG, 'corpus import reset');
  }
}
