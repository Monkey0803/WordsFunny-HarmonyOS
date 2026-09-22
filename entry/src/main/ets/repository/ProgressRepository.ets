import { relationalStore } from '@kit.ArkData';
import { DatabaseManager } from '../db/DatabaseManager';
import { PendingOpItem } from '../model/Types';

export interface ProgressRow {
  wordSlug: string;
  doneAt: number;
  updatedAt: number;
}

export interface StarRow {
  bookSlug: string;
  updatedAt: number;
}

/**
 * Local learning progress and starred books, plus the pending-operation queue
 * that AGC cloud sync drains later.
 *
 * Every write is recorded for exactly one ownerKey so that switching Huawei
 * accounts never mixes two users' data.
 */
export class ProgressRepository {
  static readonly ENTITY_PROGRESS: string = 'WordProgress';
  static readonly ENTITY_STAR: string = 'StarBook';
  static readonly OP_UPSERT: string = 'upsert';
  static readonly OP_DELETE: string = 'delete';

  private static async enqueue(
    store: relationalStore.RdbStore,
    ownerKey: string,
    entity: string,
    entityKey: string,
    op: string,
    now: number,
  ): Promise<void> {
    const delArgs: relationalStore.ValueType[] = [ownerKey, entity, entityKey];
    await store.executeSql(
      'DELETE FROM PendingOp WHERE ownerKey = ? AND entity = ? AND entityKey = ?',
      delArgs,
    );
    const args: relationalStore.ValueType[] = [ownerKey, entity, entityKey, op, now];
    await store.executeSql(
      'INSERT INTO PendingOp(ownerKey, entity, entityKey, op, updatedAt) VALUES(?,?,?,?,?)',
      args,
    );
  }

  static async markDone(ownerKey: string, wordSlug: string): Promise<void> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const now: number = Date.now();
    const args: relationalStore.ValueType[] = [wordSlug, ownerKey, now, now];
    await store.executeSql(
      `INSERT OR REPLACE INTO WordProgress(wordSlug, ownerKey, doneAt, updatedAt, dirty)
       VALUES(?,?,?,?,1)`,
      args,
    );
    await ProgressRepository.enqueue(
      store, ownerKey, ProgressRepository.ENTITY_PROGRESS, wordSlug, ProgressRepository.OP_UPSERT, now,
    );
  }

  static async unmarkDone(ownerKey: string, wordSlug: string): Promise<void> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const now: number = Date.now();
    const args: relationalStore.ValueType[] = [wordSlug, ownerKey];
    await store.executeSql('DELETE FROM WordProgress WHERE wordSlug = ? AND ownerKey = ?', args);
    await ProgressRepository.enqueue(
      store, ownerKey, ProgressRepository.ENTITY_PROGRESS, wordSlug, ProgressRepository.OP_DELETE, now,
    );
  }

  static async isDone(ownerKey: string, wordSlug: string): Promise<boolean> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [wordSlug, ownerKey];
    const resultSet: relationalStore.ResultSet = await store.querySql(
      'SELECT 1 FROM WordProgress WHERE wordSlug = ? AND ownerKey = ? LIMIT 1',
      args,
    );
    try {
      return resultSet.goToFirstRow();
    } finally {
      resultSet.close();
    }
  }

  /** Mastered word slugs inside one book, for row rendering. */
  static async doneSlugsOfBook(ownerKey: string, bookSlug: string): Promise<string[]> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [ownerKey, bookSlug];
    const resultSet: relationalStore.ResultSet = await store.querySql(
      `SELECT p.wordSlug AS wordSlug FROM WordProgress p
       INNER JOIN Word w ON w.slug = p.wordSlug
       WHERE p.ownerKey = ? AND w.bookSlug = ?`,
      args,
    );
    const slugs: string[] = [];
    try {
      while (resultSet.goToNextRow()) {
        slugs.push(resultSet.getString(resultSet.getColumnIndex('wordSlug')));
      }
    } finally {
      resultSet.close();
    }
    return slugs;
  }

  static async star(ownerKey: string, bookSlug: string): Promise<void> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const now: number = Date.now();
    const args: relationalStore.ValueType[] = [bookSlug, ownerKey, now, now];
    await store.executeSql(
      `INSERT OR REPLACE INTO StarBook(bookSlug, ownerKey, createdAt, updatedAt, dirty)
       VALUES(?,?,?,?,1)`,
      args,
    );
    await ProgressRepository.enqueue(
      store, ownerKey, ProgressRepository.ENTITY_STAR, bookSlug, ProgressRepository.OP_UPSERT, now,
    );
  }

  static async unstar(ownerKey: string, bookSlug: string): Promise<void> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const now: number = Date.now();
    const args: relationalStore.ValueType[] = [bookSlug, ownerKey];
    await store.executeSql('DELETE FROM StarBook WHERE bookSlug = ? AND ownerKey = ?', args);
    await ProgressRepository.enqueue(
      store, ownerKey, ProgressRepository.ENTITY_STAR, bookSlug, ProgressRepository.OP_DELETE, now,
    );
  }

  static async starredSlugs(ownerKey: string): Promise<string[]> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [ownerKey];
    const resultSet: relationalStore.ResultSet = await store.querySql(
      'SELECT bookSlug FROM StarBook WHERE ownerKey = ?',
      args,
    );
    const slugs: string[] = [];
    try {
      while (resultSet.goToNextRow()) {
        slugs.push(resultSet.getString(resultSet.getColumnIndex('bookSlug')));
      }
    } finally {
      resultSet.close();
    }
    return slugs;
  }

  static async pendingCount(ownerKey: string): Promise<number> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [ownerKey];
    const resultSet: relationalStore.ResultSet = await store.querySql(
      'SELECT COUNT(*) AS n FROM PendingOp WHERE ownerKey = ?',
      args,
    );
    try {
      if (resultSet.goToFirstRow()) {
        return resultSet.getLong(resultSet.getColumnIndex('n'));
      }
      return 0;
    } finally {
      resultSet.close();
    }
  }

  /** Clears the queue for an owner after a successful push. */
  static async clearPending(ownerKey: string): Promise<void> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [ownerKey];
    await store.executeSql('DELETE FROM PendingOp WHERE ownerKey = ?', args);
    await store.executeSql('UPDATE WordProgress SET dirty = 0 WHERE ownerKey = ?', args);
    await store.executeSql('UPDATE StarBook SET dirty = 0 WHERE ownerKey = ?', args);
  }

  /** Counts all mastered words for an owner across every book. */
  static async totalDone(ownerKey: string): Promise<number> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [ownerKey];
    const resultSet: relationalStore.ResultSet = await store.querySql(
      'SELECT COUNT(*) AS n FROM WordProgress WHERE ownerKey = ?',
      args,
    );
    try {
      if (resultSet.goToFirstRow()) {
        return resultSet.getLong(resultSet.getColumnIndex('n'));
      }
      return 0;
    } finally {
      resultSet.close();
    }
  }

  // ---------------------------------------------------------------- cloud sync

  static async allProgressRows(ownerKey: string): Promise<ProgressRow[]> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [ownerKey];
    const resultSet: relationalStore.ResultSet = await store.querySql(
      'SELECT wordSlug, doneAt, updatedAt FROM WordProgress WHERE ownerKey = ?',
      args,
    );
    const rows: ProgressRow[] = [];
    try {
      while (resultSet.goToNextRow()) {
        const row: ProgressRow = {
          wordSlug: resultSet.getString(resultSet.getColumnIndex('wordSlug')),
          doneAt: resultSet.getLong(resultSet.getColumnIndex('doneAt')),
          updatedAt: resultSet.getLong(resultSet.getColumnIndex('updatedAt')),
        };
        rows.push(row);
      }
    } finally {
      resultSet.close();
    }
    return rows;
  }

  static async allStarRows(ownerKey: string): Promise<StarRow[]> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [ownerKey];
    const resultSet: relationalStore.ResultSet = await store.querySql(
      'SELECT bookSlug, updatedAt FROM StarBook WHERE ownerKey = ?',
      args,
    );
    const rows: StarRow[] = [];
    try {
      while (resultSet.goToNextRow()) {
        const row: StarRow = {
          bookSlug: resultSet.getString(resultSet.getColumnIndex('bookSlug')),
          updatedAt: resultSet.getLong(resultSet.getColumnIndex('updatedAt')),
        };
        rows.push(row);
      }
    } finally {
      resultSet.close();
    }
    return rows;
  }

  /** Queued deletions, which travel to the cloud as tombstones. */
  static async pendingDeletes(ownerKey: string): Promise<PendingOpItem[]> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [ownerKey, ProgressRepository.OP_DELETE];
    const resultSet: relationalStore.ResultSet = await store.querySql(
      'SELECT entity, entityKey, op, updatedAt FROM PendingOp WHERE ownerKey = ? AND op = ?',
      args,
    );
    const rows: PendingOpItem[] = [];
    try {
      while (resultSet.goToNextRow()) {
        const row: PendingOpItem = {
          entity: resultSet.getString(resultSet.getColumnIndex('entity')),
          key: resultSet.getString(resultSet.getColumnIndex('entityKey')),
          op: resultSet.getString(resultSet.getColumnIndex('op')),
          updatedAt: resultSet.getLong(resultSet.getColumnIndex('updatedAt')),
        };
        rows.push(row);
      }
    } finally {
      resultSet.close();
    }
    return rows;
  }

  /** Applies a remote row without re-queueing it for upload. */
  static async applyRemoteDone(
    ownerKey: string,
    wordSlug: string,
    doneAt: number,
    updatedAt: number,
  ): Promise<void> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [wordSlug, ownerKey, doneAt, updatedAt];
    await store.executeSql(
      `INSERT OR REPLACE INTO WordProgress(wordSlug, ownerKey, doneAt, updatedAt, dirty)
       VALUES(?,?,?,?,0)`,
      args,
    );
  }

  static async applyRemoteStar(ownerKey: string, bookSlug: string, updatedAt: number): Promise<void> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [bookSlug, ownerKey, updatedAt, updatedAt];
    await store.executeSql(
      `INSERT OR REPLACE INTO StarBook(bookSlug, ownerKey, createdAt, updatedAt, dirty)
       VALUES(?,?,?,?,0)`,
      args,
    );
  }

  static async removeProgressRow(ownerKey: string, wordSlug: string): Promise<void> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [wordSlug, ownerKey];
    await store.executeSql('DELETE FROM WordProgress WHERE wordSlug = ? AND ownerKey = ?', args);
  }

  static async removeStarRow(ownerKey: string, bookSlug: string): Promise<void> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [bookSlug, ownerKey];
    await store.executeSql('DELETE FROM StarBook WHERE bookSlug = ? AND ownerKey = ?', args);
  }

  static async localUpdatedAt(ownerKey: string, wordSlug: string): Promise<number> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [wordSlug, ownerKey];
    const resultSet: relationalStore.ResultSet = await store.querySql(
      'SELECT updatedAt FROM WordProgress WHERE wordSlug = ? AND ownerKey = ? LIMIT 1',
      args,
    );
    try {
      if (resultSet.goToFirstRow()) {
        return resultSet.getLong(resultSet.getColumnIndex('updatedAt'));
      }
      return 0;
    } finally {
      resultSet.close();
    }
  }
}
