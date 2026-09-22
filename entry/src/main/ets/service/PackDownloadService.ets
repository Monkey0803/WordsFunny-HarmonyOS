import { common } from '@kit.AbilityKit';
import { BusinessError, zlib } from '@kit.BasicServicesKit';
import { fileIo, ReadOptions, WriteOptions } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { AppEvents } from '../common/AppEvents';
import { Constants } from '../common/Constants';
import { Logger } from '../common/Logger';
import { PackEntry, PackState, PackStatus } from '../model/Types';
import { DatabaseManager } from '../db/DatabaseManager';
import { PackManifestService } from './PackManifestService';

/** One content table and the JSONL file inside a pack that feeds it. */
class PackTable {
  table: string = '';
  file: string = '';
  columns: string[] = [];

  static of(table: string, file: string, columns: string[]): PackTable {
    const descriptor = new PackTable();
    descriptor.table = table;
    descriptor.file = file;
    descriptor.columns = columns;
    return descriptor;
  }
}

/** Mirrors the content schema in tools/dataset/dataset.mjs. */
const PACK_TABLES: PackTable[] = [
  PackTable.of('Book', 'book.jsonl', ['id', 'slug', 'name', 'coverUrl', 'coverLocal', 'wordsCount']),
  PackTable.of('Word', 'word.jsonl', ['id', 'bookSlug', 'slug', 'word', 'usPronounce', 'ukPronounce', 'remember']),
  PackTable.of('Translation', 'translation.jsonl', ['wordSlug', 'pos', 'transCn', 'transEn']),
  PackTable.of('Phrase', 'phrase.jsonl', ['wordSlug', 'content', 'transCn']),
  PackTable.of('Sentence', 'sentence.jsonl', ['wordSlug', 'content', 'transCn']),
  PackTable.of('Synonym', 'synonym.jsonl', ['wordSlug', 'pos', 'content', 'transCn']),
  PackTable.of('Cognate', 'cognate.jsonl', ['wordSlug', 'pos', 'content', 'transCn']),
];

/** Keeps a multi-row INSERT under SQLite's bind-variable limit. */
const MAX_BIND_ARGS = 800;

/**
 * Downloads a book's pack and installs its rows into the app's single store.
 *
 * The http API delivers a whole response body at once — there is no chunk event — so a
 * pack is fetched as a sequence of ranged requests into `<slug>.zip.part`. That keeps
 * memory bounded, gives progress a natural unit, and makes pause/resume fall out of the
 * file's own size: pausing stops between chunks, resuming starts at the byte offset the
 * partial file already holds. Rows land in the same tables the bundled corpus uses, so
 * search, paging and progress keep spanning bundled and downloaded books.
 */
export class PackDownloadService {
  private static context: common.UIAbilityContext | undefined = undefined;
  private static statuses: Map<string, PackStatus> = new Map<string, PackStatus>();
  private static pauseRequests: Set<string> = new Set<string>();
  private static active: Set<string> = new Set<string>();

  static init(context: common.UIAbilityContext): void {
    PackDownloadService.context = context;
    const dir: string = PackDownloadService.dirOf();
    if (dir.length === 0) {
      return;
    }
    try {
      if (!fileIo.accessSync(dir)) {
        fileIo.mkdirSync(dir, true);
      }
    } catch (err) {
      Logger.warn(Constants.TAG, `pack dir unavailable: ${PackDownloadService.describe(err as BusinessError)}`);
    }
  }

  private static describe(err: BusinessError): string {
    return err.code === undefined ? err.message : `code=${err.code} message=${err.message}`;
  }

  private static dirOf(): string {
    const context = PackDownloadService.context;
    return context === undefined ? '' : `${context.cacheDir}/${Constants.PACK_CACHE_DIR}`;
  }

  private static partPath(slug: string): string {
    return `${PackDownloadService.dirOf()}/${slug}.zip.part`;
  }

  private static sizeOf(path: string): number {
    try {
      return fileIo.accessSync(path) ? fileIo.statSync(path).size : 0;
    } catch (err) {
      return 0;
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

  private static removeDir(path: string): void {
    try {
      fileIo.rmdirSync(path);
    } catch (err) {
      // best effort: the directory may not exist
    }
  }

  static statusOf(slug: string): PackStatus {
    const status: PackStatus | undefined = PackDownloadService.statuses.get(slug);
    if (status !== undefined) {
      return status;
    }
    const idle: PackStatus = { state: PackState.IDLE, received: 0, total: 0, message: '' };
    return idle;
  }

  private static setStatus(
    slug: string,
    state: PackState,
    received: number,
    total: number,
    message: string,
  ): void {
    const status: PackStatus = { state: state, received: received, total: total, message: message };
    PackDownloadService.statuses.set(slug, status);
    AppEvents.bumpRevision();
  }

  /** Remembers the task so an interrupted download re-surfaces on the next launch. */
  private static async persist(
    slug: string,
    state: PackState,
    received: number,
    total: number,
    message: string,
  ): Promise<void> {
    try {
      const store: relationalStore.RdbStore = DatabaseManager.getStore();
      const sql: string =
        'INSERT OR REPLACE INTO PackTask (bookSlug, state, received, total, message, updatedAt) VALUES (?,?,?,?,?,?)';
      await store.executeSql(sql, [slug, state as string, received, total, message, Date.now()]);
    } catch (err) {
      Logger.warn(Constants.TAG, `pack task persist failed: ${PackDownloadService.describe(err as BusinessError)}`);
    }
  }

  /**
   * Marks tasks that were mid-flight when the process ended as paused, so the book list
   * offers "继续下载" instead of pretending the download is still running.
   */
  static async restore(): Promise<void> {
    try {
      const store: relationalStore.RdbStore = DatabaseManager.getStore();
      const resultSet = await store.querySql(
        "SELECT bookSlug, received, total FROM PackTask WHERE state IN ('downloading','installing','failed')",
      );
      try {
        while (resultSet.goToNextRow()) {
          const slug: string = resultSet.getString(resultSet.getColumnIndex('bookSlug'));
          const received: number = resultSet.getLong(resultSet.getColumnIndex('received'));
          const total: number = resultSet.getLong(resultSet.getColumnIndex('total'));
          PackDownloadService.setStatus(slug, PackState.PAUSED, received, total, '已暂停');
        }
      } finally {
        resultSet.close();
      }
    } catch (err) {
      Logger.warn(Constants.TAG, `pack task restore failed: ${PackDownloadService.describe(err as BusinessError)}`);
    }
  }

  /** Asks a running download to stop after the current chunk. */
  static pause(slug: string): void {
    PackDownloadService.pauseRequests.add(slug);
  }

  /** Drops a partial download and forgets the task. */
  static async cancel(slug: string): Promise<void> {
    PackDownloadService.pauseRequests.add(slug);
    PackDownloadService.safeUnlink(PackDownloadService.partPath(slug));
    PackDownloadService.statuses.delete(slug);
    try {
      const store: relationalStore.RdbStore = DatabaseManager.getStore();
      await store.executeSql('DELETE FROM PackTask WHERE bookSlug = ?', [slug]);
    } catch (err) {
      Logger.warn(Constants.TAG, `pack task clear failed: ${PackDownloadService.describe(err as BusinessError)}`);
    }
    AppEvents.bumpRevision();
  }

  /** Starts or resumes the download, then installs the rows. Safe to call twice. */
  static async start(entry: PackEntry): Promise<void> {
    const slug: string = entry.slug;
    if (PackDownloadService.active.has(slug)) {
      return;
    }
    if (PackDownloadService.context === undefined) {
      return;
    }
    PackDownloadService.pauseRequests.delete(slug);
    PackDownloadService.active.add(slug);
    try {
      await PackDownloadService.fetch(entry);
      if (PackDownloadService.pauseRequests.has(slug)) {
        const received: number = PackDownloadService.sizeOf(PackDownloadService.partPath(slug));
        PackDownloadService.setStatus(slug, PackState.PAUSED, received, entry.packBytes, '已暂停');
        await PackDownloadService.persist(slug, PackState.PAUSED, received, entry.packBytes, '已暂停');
        return;
      }
      await PackDownloadService.install(entry);
    } catch (err) {
      const message: string = `下载失败：${PackDownloadService.describe(err as BusinessError)}`;
      Logger.error(Constants.TAG, `pack ${slug} ${message}`);
      const received: number = PackDownloadService.sizeOf(PackDownloadService.partPath(slug));
      PackDownloadService.setStatus(slug, PackState.FAILED, received, entry.packBytes, message);
      await PackDownloadService.persist(slug, PackState.FAILED, received, entry.packBytes, message);
    } finally {
      PackDownloadService.active.delete(slug);
    }
  }

  /** Fetches the pack into the partial file, chunk by chunk, honouring pause requests. */
  private static async fetch(entry: PackEntry): Promise<void> {
    const slug: string = entry.slug;
    const total: number = entry.packBytes;
    const part: string = PackDownloadService.partPath(slug);
    let received: number = PackDownloadService.sizeOf(part);
    if (received > total) {
      // A leftover longer than the pack cannot be resumed from.
      PackDownloadService.safeUnlink(part);
      received = 0;
    }
    PackDownloadService.setStatus(slug, PackState.DOWNLOADING, received, total, '下载中');

    const url: string = PackManifestService.urlOf(entry);
    const client = http.createHttp();
    try {
      while (received < total) {
        if (PackDownloadService.pauseRequests.has(slug)) {
          PackDownloadService.setStatus(slug, PackState.PAUSED, received, total, '已暂停');
          return;
        }
        const end: number = Math.min(received + Constants.PACK_CHUNK_BYTES, total) - 1;
        const rangeHeader: Record<string, string> = { 'Range': `bytes=${received}-${end}` };
        const options: http.HttpRequestOptions = {
          method: http.RequestMethod.GET,
          expectDataType: http.HttpDataType.ARRAY_BUFFER,
          header: rangeHeader,
          connectTimeout: 15000,
          readTimeout: 60000,
        };
        const response = await client.request(url, options);
        const body: ArrayBuffer = response.result as ArrayBuffer;
        if (response.responseCode === 206) {
          PackDownloadService.writeAt(part, received, body, false);
          received += body.byteLength;
        } else if (response.responseCode === 200) {
          // The server ignored Range and sent the whole pack: restart from scratch.
          PackDownloadService.writeAt(part, 0, body, true);
          received = body.byteLength;
        } else {
          throw new Error(`HTTP ${response.responseCode}`);
        }
        PackDownloadService.setStatus(slug, PackState.DOWNLOADING, received, total, '下载中');
      }
      PackDownloadService.setStatus(slug, PackState.DOWNLOADING, total, total, '下载完成');
    } finally {
      client.destroy();
    }
  }

  /** Writes a chunk at an absolute offset; `truncate` restarts the file. */
  private static writeAt(path: string, offset: number, data: ArrayBuffer, truncate: boolean): void {
    let fd: number = -1;
    try {
      const mode: number = truncate
        ? fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
        : fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE;
      fd = fileIo.openSync(path, mode).fd;
      const options: WriteOptions = { offset: offset, length: data.byteLength };
      fileIo.writeSync(fd, data, options);
    } catch (err) {
      throw new Error(`写入下载文件失败：${PackDownloadService.describe(err as BusinessError)}`);
    } finally {
      if (fd >= 0) {
        try {
          fileIo.closeSync(fd);
        } catch (err) {
          // ignore: the fd is going away either way
        }
      }
    }
  }

  /** Decompresses the pack and inserts every table inside one transaction. */
  private static async install(entry: PackEntry): Promise<void> {
    const slug: string = entry.slug;
    PackDownloadService.setStatus(slug, PackState.INSTALLING, entry.packBytes, entry.packBytes, '正在导入');
    await PackDownloadService.persist(slug, PackState.INSTALLING, entry.packBytes, entry.packBytes, '正在导入');

    const part: string = PackDownloadService.partPath(slug);
    const extractDir: string = `${PackDownloadService.dirOf()}/${slug}.d`;
    PackDownloadService.removeDir(extractDir);
    try {
      fileIo.mkdirSync(extractDir, true);
      await zlib.decompressFile(part, extractDir);
    } catch (err) {
      throw new Error(`解压失败：${PackDownloadService.describe(err as BusinessError)}`);
    }

    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    store.beginTransaction();
    try {
      for (const descriptor of PACK_TABLES) {
        await PackDownloadService.insertFile(store, `${extractDir}/${descriptor.file}`, descriptor);
      }
      store.commit();
    } catch (err) {
      store.rollBack();
      PackDownloadService.removeDir(extractDir);
      throw new Error(`导入失败：${PackDownloadService.describe(err as BusinessError)}`);
    }

    PackDownloadService.removeDir(extractDir);
    PackDownloadService.safeUnlink(part);
    PackDownloadService.setStatus(slug, PackState.INSTALLED, entry.packBytes, entry.packBytes, '已下载');
    await PackDownloadService.persist(slug, PackState.INSTALLED, entry.packBytes, entry.packBytes, '已下载');
    Logger.info(Constants.TAG, `pack ${slug} installed`);
  }

  /** Streams one JSONL file into its table with multi-row INSERTs. */
  private static async insertFile(
    store: relationalStore.RdbStore,
    filePath: string,
    descriptor: PackTable,
  ): Promise<void> {
    if (PackDownloadService.sizeOf(filePath) === 0) {
      return;
    }
    const text: string = PackDownloadService.readText(filePath);
    const lines: string[] = text.split('\n').filter((line: string) => line.trim().length > 0);
    if (lines.length === 0) {
      return;
    }

    const perStatement: number = Math.max(1, Math.floor(MAX_BIND_ARGS / descriptor.columns.length));
    const tuple: string = `(${descriptor.columns.map((column: string) => '?').join(',')})`;
    const columnList: string = descriptor.columns.join(',');

    for (let i = 0; i < lines.length; i += perStatement) {
      const slice: string[] = lines.slice(i, i + perStatement);
      const tuples: string[] = [];
      const args: relationalStore.ValueType[] = [];
      for (const line of slice) {
        const row = JSON.parse(line) as Record<string, relationalStore.ValueType>;
        tuples.push(tuple);
        for (const column of descriptor.columns) {
          args.push(row[column]);
        }
      }
      const sql: string =
        `INSERT OR REPLACE INTO ${descriptor.table} (${columnList}) VALUES ${tuples.join(',')}`;
      await store.executeSql(sql, args);
    }
  }

  private static readText(path: string): string {
    let fd: number = -1;
    try {
      const size: number = fileIo.statSync(path).size;
      fd = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY).fd;
      const buffer: ArrayBuffer = new ArrayBuffer(size);
      const options: ReadOptions = { offset: 0, length: size };
      fileIo.readSync(fd, buffer, options);
      return util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buffer));
    } catch (err) {
      throw new Error(`读取包内容失败：${PackDownloadService.describe(err as BusinessError)}`);
    } finally {
      if (fd >= 0) {
        try {
          fileIo.closeSync(fd);
        } catch (err) {
          // ignore
        }
      }
    }
  }
}
