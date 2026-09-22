import { relationalStore } from '@kit.ArkData';
import { DatabaseManager } from '../db/DatabaseManager';
import { Rows } from '../db/Rows';
import { BookItem, BookProgress, PackEntry } from '../model/Types';
import { PackManifestService } from '../service/PackManifestService';

const BOOK_COLUMNS: string = 'id, slug, name, coverLocal, wordsCount';

export class BookRepository {
  /**
   * The full book list, from the shipped manifest when it is available.
   *
   * The bundled database only holds the core books, so the list has to come from the
   * manifest and be annotated with what the store actually contains. Falls back to the
   * Book table when no manifest shipped (a build without `dataset.mjs packs`).
   */
  static async listBooks(): Promise<BookItem[]> {
    const entries: PackEntry[] = PackManifestService.all();
    if (entries.length === 0) {
      return BookRepository.booksInStore();
    }
    const installed: Set<string> = await BookRepository.installedSlugs();
    const books: BookItem[] = [];
    for (const entry of entries) {
      books.push({
        id: entry.id,
        slug: entry.slug,
        name: entry.name,
        coverLocal: entry.coverLocal,
        wordsCount: entry.wordsCount,
        installed: entry.bundled || installed.has(entry.slug),
        available: entry.available,
        packBytes: entry.packBytes,
      });
    }
    return books;
  }

  private static async installedSlugs(): Promise<Set<string>> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const resultSet: relationalStore.ResultSet = await store.querySql('SELECT slug FROM Book');
    const slugs: Set<string> = new Set<string>();
    try {
      while (resultSet.goToNextRow()) {
        slugs.add(resultSet.getString(resultSet.getColumnIndex('slug')));
      }
    } finally {
      resultSet.close();
    }
    return slugs;
  }

  private static async booksInStore(): Promise<BookItem[]> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const sql: string = `SELECT ${BOOK_COLUMNS} FROM Book ORDER BY id ASC`;
    const resultSet: relationalStore.ResultSet = await store.querySql(sql);
    const books: BookItem[] = [];
    try {
      while (resultSet.goToNextRow()) {
        books.push(Rows.book(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return books;
  }

  static async getBook(bookSlug: string): Promise<BookItem | undefined> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [bookSlug];
    const sql: string = `SELECT ${BOOK_COLUMNS} FROM Book WHERE slug = ? LIMIT 1`;
    const resultSet: relationalStore.ResultSet = await store.querySql(sql, args);
    let book: BookItem | undefined = undefined;
    try {
      if (resultSet.goToFirstRow()) {
        book = Rows.book(resultSet);
      }
    } finally {
      resultSet.close();
    }
    if (book !== undefined) {
      return book;
    }
    // Not downloaded yet: the manifest still knows the book's name and size.
    const entry: PackEntry | undefined = PackManifestService.find(bookSlug);
    if (entry === undefined) {
      return undefined;
    }
    const placeholder: BookItem = {
      id: entry.id,
      slug: entry.slug,
      name: entry.name,
      coverLocal: entry.coverLocal,
      wordsCount: entry.wordsCount,
      installed: false,
      available: entry.available,
      packBytes: entry.packBytes,
    };
    return placeholder;
  }

  /** Mastered-word count per book for one owner, in a single query. */
  static async doneCountsByBook(ownerKey: string): Promise<Map<string, number>> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [ownerKey];
    const sql: string = `SELECT w.bookSlug AS bookSlug, COUNT(*) AS n
      FROM WordProgress p INNER JOIN Word w ON w.slug = p.wordSlug
      WHERE p.ownerKey = ? GROUP BY w.bookSlug`;
    const resultSet: relationalStore.ResultSet = await store.querySql(sql, args);
    const counts: Map<string, number> = new Map<string, number>();
    try {
      while (resultSet.goToNextRow()) {
        counts.set(
          resultSet.getString(resultSet.getColumnIndex('bookSlug')),
          resultSet.getLong(resultSet.getColumnIndex('n')),
        );
      }
    } finally {
      resultSet.close();
    }
    return counts;
  }

  /** Mastered-vs-total counts for one book and one owner. */
  static async progressOfBook(ownerKey: string, bookSlug: string): Promise<BookProgress> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [bookSlug, ownerKey, bookSlug];
    const sql: string = `SELECT
        (SELECT COUNT(*) FROM Word WHERE bookSlug = ?) AS total,
        (SELECT COUNT(*) FROM Word w
           INNER JOIN WordProgress p ON p.wordSlug = w.slug AND p.ownerKey = ?
           WHERE w.bookSlug = ?) AS done`;
    const resultSet: relationalStore.ResultSet = await store.querySql(sql, args);
    let done: number = 0;
    let total: number = 0;
    try {
      if (resultSet.goToFirstRow()) {
        total = resultSet.getLong(resultSet.getColumnIndex('total'));
        done = resultSet.getLong(resultSet.getColumnIndex('done'));
      }
    } finally {
      resultSet.close();
    }
    const progress: BookProgress = { done: done, total: total };
    return progress;
  }
}
