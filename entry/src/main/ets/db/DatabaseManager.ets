import { preferences, relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { fileIo, ReadOptions, statfs, WriteOptions } from '@kit.CoreFileKit';
import { BusinessError, zlib } from '@kit.BasicServicesKit';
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

  /** A BusinessError prints as "[object Object]"; its code is the actionable part. */
  private static describe(err: BusinessError): string {
    return err.code === undefined ? err.message : `code=${err.code} message=${err.message}`;
  }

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
    const store: relationalStore.RdbStore =
      await DatabaseManager.openOrRebuild(context, config, dbDir, dbPath, meta, onProgress);
    DatabaseManager.store = store;
    await DatabaseManager.ensureLocalTables(store);
    await DatabaseManager.assertCorpus(store, meta);
    DatabaseManager.report(onProgress, ImportStage.READY, 100, '就绪');
    Logger.info(Constants.TAG, 'corpus ready');
  }

  /**
   * Opens the store, rebuilding the corpus once if it cannot be opened.
   *
   * A store left behind by an interrupted import — or by an import that extracted over an
   * older corpus while stale `-wal`/`-shm` sidecars were still on disk — fails to open as
   * "database corrupted" forever, because the dataVersion marker was already written and
   * the next launch therefore skips the import. Re-importing here is what actually recovers
   * the install instead of leaving it bricked until the user clears app data.
   */
  private static async openOrRebuild(
    context: common.UIAbilityContext,
    config: relationalStore.StoreConfig,
    dbDir: string,
    dbPath: string,
    meta: ImportMeta,
    onProgress?: ImportProgress,
  ): Promise<relationalStore.RdbStore> {
    try {
      return await DatabaseManager.openStore(context, config);
    } catch (err) {
      Logger.warn(
        Constants.TAG,
        `open failed, rebuilding corpus: ${DatabaseManager.describe(err as BusinessError)}`,
      );
    }
    DatabaseManager.report(onProgress, ImportStage.EXTRACTING, 80, '词库损坏，正在重建');
    await DatabaseManager.importCorpus(context, dbDir, dbPath, meta, onProgress);
    PreferencesService.putString(Constants.KEY_DATA_VERSION, meta.dataVersion);
    return DatabaseManager.openStore(context, config);
  }

  /** Opens the corpus store, naming the step when it fails. */
  private static async openStore(
    context: common.UIAbilityContext,
    config: relationalStore.StoreConfig,
  ): Promise<relationalStore.RdbStore> {
    try {
      return await relationalStore.getRdbStore(context, config);
    } catch (err) {
      throw new Error(`打开词库失败：${DatabaseManager.describe(err as BusinessError)}`);
    }
  }

  /** Verifies the opened store really carries the corpus; fails loudly if not. */
  private static async assertCorpus(store: relationalStore.RdbStore, meta: ImportMeta): Promise<void> {
    let count: number = 0;
    try {
      const resultSet: relationalStore.ResultSet = await store.querySql('SELECT COUNT(*) AS n FROM Word');
      try {
        if (resultSet.goToFirstRow()) {
          count = resultSet.getLong(resultSet.getColumnIndex('n'));
        }
      } finally {
        resultSet.close();
      }
    } catch (err) {
      throw new Error(`词库校验失败：无法查询 Word 表（${DatabaseManager.describe(err as BusinessError)}）`);
    }
    if (count !== meta.words) {
      throw new Error(`词库校验失败：本地 ${count} 个单词，期望 ${meta.words} 个。请清除应用数据后重试。`);
    }
  }

  private static async ensureLocalTables(store: relationalStore.RdbStore): Promise<void> {
    for (const ddl of LocalSchema.DDL) {
      try {
        await store.executeSql(ddl);
      } catch (err) {
        throw new Error(`创建本地表失败：${DatabaseManager.describe(err as BusinessError)}`);
      }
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
    let free: number = 0;
    try {
      free = statfs.getFreeSizeSync(context.databaseDir);
    } catch (err) {
      throw new Error(`读取可用空间失败：${DatabaseManager.describe(err as BusinessError)}`);
    }
    if (free < required) {
      const needMb: number = Math.ceil(required / 1048576);
      const freeMb: number = Math.floor(free / 1048576);
      throw new Error(`存储空间不足：需要约 ${needMb} MB，可用 ${freeMb} MB`);
    }

    if (!DatabaseManager.exists(dbDir)) {
      try {
        fileIo.mkdirSync(dbDir, true);
      } catch (err) {
        throw new Error(`创建词库目录失败：${DatabaseManager.describe(err as BusinessError)}`);
      }
    }
    // Drop stale artefacts so a failed earlier attempt cannot be picked up. The store's
    // sidecars must go too: re-extracting over an install from an older `dataVersion`
    // leaves a stale -wal/-shm beside the fresh database, and SQLite then reports the
    // whole store as corrupted (14800011) on open.
    DatabaseManager.removeStoreFiles(dbPath);
    const zipPath: string = `${context.cacheDir}/wordsfunny-corpus.zip`;
    DatabaseManager.safeUnlink(zipPath);

    DatabaseManager.report(onProgress, ImportStage.COPYING, 0, '释放词库安装包');
    await DatabaseManager.copyRawFile(context, Constants.RAW_DB_ZIP, zipPath, (ratio: number) => {
      DatabaseManager.report(onProgress, ImportStage.COPYING, ratio * 78, '释放词库安装包');
    });

    DatabaseManager.report(onProgress, ImportStage.EXTRACTING, 80, '解压词库');
    try {
      await zlib.decompressFile(zipPath, dbDir);
    } catch (err) {
      throw new Error(`解压词库失败：${DatabaseManager.describe(err as BusinessError)}`);
    }
    DatabaseManager.safeUnlink(zipPath);

    let size: number = 0;
    try {
      size = fileIo.statSync(dbPath).size;
    } catch (err) {
      throw new Error(`读取解压结果失败：${DatabaseManager.describe(err as BusinessError)}`);
    }
    if (size !== meta.dbBytes) {
      DatabaseManager.safeUnlink(dbPath);
      throw new Error(`词库解压校验失败：得到 ${size} 字节，期望 ${meta.dbBytes} 字节`);
    }
  }

  /** Streams a rawfile asset to disk in chunks to keep memory bounded. */
  private static async copyRawFile(
    context: common.UIAbilityContext,
    rawPath: string,
    destPath: string,
    onRatio?: (ratio: number) => void,
  ): Promise<void> {
    // Keep only primitives out of the RawFileDescriptor so this stays typed without
    // pulling in the resourceManager namespace.
    let rawFd: number = -1;
    let rawLength: number = 0;
    let rawOffset: number = 0;
    try {
      const raw = await context.resourceManager.getRawFd(rawPath);
      rawFd = raw.fd;
      rawLength = raw.length;
      rawOffset = raw.offset;
    } catch (err) {
      throw new Error(`读取内置词库资源失败：${DatabaseManager.describe(err as BusinessError)}`);
    }

    const chunkSize: number = 1024 * 1024;
    const buffer: ArrayBuffer = new ArrayBuffer(chunkSize);
    let destFd: number = -1;
    let position: number = 0;
    try {
      const destFile: fileIo.File = await fileIo.open(
        destPath,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC,
      );
      destFd = destFile.fd;
      while (position < rawLength) {
        const want: number = Math.min(chunkSize, rawLength - position);
        const readOptions: ReadOptions = { offset: rawOffset + position, length: want };
        const readLength: number = await fileIo.read(rawFd, buffer, readOptions);
        if (readLength <= 0) {
          break;
        }
        const writeOptions: WriteOptions = { length: readLength };
        const written: number = await fileIo.write(destFd, buffer, writeOptions);
        if (written !== readLength) {
          throw new Error(`写入不完整：${written} / ${readLength}`);
        }
        position += readLength;
        if (onRatio !== undefined) {
          onRatio(position / rawLength);
        }
      }
    } catch (err) {
      throw new Error(`释放词库安装包失败：${DatabaseManager.describe(err as BusinessError)}`);
    } finally {
      if (destFd >= 0) {
        try {
          await fileIo.close(destFd);
        } catch (err) {
          Logger.warn(Constants.TAG, `close cache file failed: ${DatabaseManager.describe(err as BusinessError)}`);
        }
      }
    }
    if (position !== rawLength) {
      throw new Error(`rawfile 复制不完整：${position} / ${rawLength}`);
    }
  }

  private static loadMeta(context: common.UIAbilityContext): ImportMeta {
    try {
      const bytes: Uint8Array = context.resourceManager.getRawFileContentSync(Constants.RAW_META);
      const text: string = util.TextDecoder.create('utf-8').decodeToString(bytes);
      const meta = JSON.parse(text) as ImportMeta;
      return meta;
    } catch (err) {
      throw new Error(`读取词库元信息失败：${DatabaseManager.describe(err as BusinessError)}`);
    }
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

  /**
   * Deletes the store and every sidecar relationalStore keeps beside it.
   *
   * `-wal`/`-shm` are SQLite's; `-dwr`/`-compare` are relationalStore's own double-write
   * and comparison files. Leaving any of them behind next to a freshly extracted database
   * makes the next open fail as "database corrupted".
   */
  private static removeStoreFiles(dbPath: string): void {
    DatabaseManager.safeUnlink(`${dbPath}-wal`);
    DatabaseManager.safeUnlink(`${dbPath}-shm`);
    DatabaseManager.safeUnlink(`${dbPath}-dwr`);
    DatabaseManager.safeUnlink(`${dbPath}-compare`);
    DatabaseManager.safeUnlink(dbPath);
  }

  /** Removes the imported corpus so the next init re-imports it. */
  static async resetImport(context: common.UIAbilityContext): Promise<void> {
    const store: relationalStore.RdbStore | undefined = DatabaseManager.store;
    DatabaseManager.store = undefined;
    if (store !== undefined) {
      // Close before deleting: otherwise the store keeps writing to the unlinked
      // file and the deletion can appear to have no effect.
      try {
        await store.close();
      } catch (err) {
        Logger.warn(Constants.TAG, `closing the store failed: ${DatabaseManager.describe(err as BusinessError)}`);
      }
    }
    DatabaseManager.removeStoreFiles(DatabaseManager.databasePathOf(context));
    PreferencesService.remove(Constants.KEY_DATA_VERSION);
    Logger.info(Constants.TAG, 'corpus import reset');
  }
}
