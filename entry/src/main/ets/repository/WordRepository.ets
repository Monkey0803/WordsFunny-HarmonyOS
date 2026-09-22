import { relationalStore } from '@kit.ArkData';
import { DatabaseManager } from '../db/DatabaseManager';
import { Rows } from '../db/Rows';
import { Constants } from '../common/Constants';
import {
  CognateItem,
  ListTabType,
  PhraseItem,
  SentenceItem,
  SynonymItem,
  TranslationItem,
  WordDetail,
  WordItem,
} from '../model/Types';

const WORD_COLUMNS: string =
  'w.id AS id, w.bookSlug AS bookSlug, w.slug AS slug, w.word AS word, ' +
  'w.usPronounce AS usPronounce, w.ukPronounce AS ukPronounce, w.remember AS remember';

export interface WordPage {
  words: WordItem[];
  nextCursor: number | undefined;
}

export class WordRepository {
  private static async collectWords(
    sql: string,
    args: relationalStore.ValueType[],
  ): Promise<WordItem[]> {
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const resultSet: relationalStore.ResultSet = await store.querySql(sql, args);
    const words: WordItem[] = [];
    try {
      while (resultSet.goToNextRow()) {
        words.push(Rows.word(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return words;
  }

  /**
   * Mirrors upstream loader/getWordsOfBook, getDoneWordsOfBook and
   * getUnDoneWordsOfBook: PAGE_SIZE rows per page, ordered by Word.id,
   * nextCursor present only while the page was full.
   */
  static async wordsOfBook(
    ownerKey: string,
    bookSlug: string,
    tab: ListTabType,
    cursor: number,
  ): Promise<WordPage> {
    const limit: number = Constants.PAGE_SIZE;
    const offset: number = Constants.PAGE_SIZE * cursor;
    let sql: string = '';
    let args: relationalStore.ValueType[] = [];

    if (tab === ListTabType.DONE) {
      sql = `SELECT ${WORD_COLUMNS} FROM Word w
        INNER JOIN WordProgress p ON p.wordSlug = w.slug AND p.ownerKey = ?
        WHERE w.bookSlug = ? ORDER BY w.id ASC LIMIT ? OFFSET ?`;
      args = [ownerKey, bookSlug, limit, offset];
    } else if (tab === ListTabType.UNDONE) {
      sql = `SELECT ${WORD_COLUMNS} FROM Word w
        WHERE w.bookSlug = ?
          AND NOT EXISTS (
            SELECT 1 FROM WordProgress p WHERE p.wordSlug = w.slug AND p.ownerKey = ?
          )
        ORDER BY w.id ASC LIMIT ? OFFSET ?`;
      args = [bookSlug, ownerKey, limit, offset];
    } else {
      sql = `SELECT ${WORD_COLUMNS} FROM Word w
        WHERE w.bookSlug = ? ORDER BY w.id ASC LIMIT ? OFFSET ?`;
      args = [bookSlug, limit, offset];
    }

    const words: WordItem[] = await WordRepository.collectWords(sql, args);
    const page: WordPage = {
      words: words,
      nextCursor: words.length > 0 ? cursor + 1 : undefined,
    };
    return page;
  }

  /** Mirrors upstream loader/getWordsOfKeyword (contains match, joined with Book). */
  static async searchWords(keyword: string, cursor: number): Promise<WordPage> {
    const limit: number = Constants.PAGE_SIZE;
    const offset: number = Constants.PAGE_SIZE * cursor;
    const needle: string = `%${keyword.trim().toLowerCase()}%`;
    const sql: string = `SELECT DISTINCT ${WORD_COLUMNS} FROM Word w
      INNER JOIN Book b ON b.slug = w.bookSlug
      WHERE w.word LIKE ?
      ORDER BY w.id ASC LIMIT ? OFFSET ?`;
    const args: relationalStore.ValueType[] = [needle, limit, offset];
    const words: WordItem[] = await WordRepository.collectWords(sql, args);
    const page: WordPage = {
      words: words,
      nextCursor: words.length > 0 ? cursor + 1 : undefined,
    };
    return page;
  }

  static async word(slug: string): Promise<WordItem | undefined> {
    const args: relationalStore.ValueType[] = [slug];
    const words: WordItem[] = await WordRepository.collectWords(
      `SELECT ${WORD_COLUMNS} FROM Word w WHERE w.slug = ? LIMIT 1`,
      args,
    );
    return words.length > 0 ? words[0] : undefined;
  }

  static async wordDetail(slug: string): Promise<WordDetail | undefined> {
    const word: WordItem | undefined = await WordRepository.word(slug);
    if (word === undefined) {
      return undefined;
    }
    const store: relationalStore.RdbStore = DatabaseManager.getStore();
    const args: relationalStore.ValueType[] = [slug];

    const translations: TranslationItem[] = [];
    const translationSet: relationalStore.ResultSet = await store.querySql(
      'SELECT pos, transCn, transEn FROM Translation WHERE wordSlug = ?',
      args,
    );
    try {
      while (translationSet.goToNextRow()) {
        translations.push(Rows.translation(translationSet));
      }
    } finally {
      translationSet.close();
    }

    const phrases: PhraseItem[] = [];
    const phraseSet: relationalStore.ResultSet = await store.querySql(
      'SELECT content, transCn FROM Phrase WHERE wordSlug = ?',
      args,
    );
    try {
      while (phraseSet.goToNextRow()) {
        phrases.push(Rows.phrase(phraseSet));
      }
    } finally {
      phraseSet.close();
    }

    const sentences: SentenceItem[] = [];
    const sentenceSet: relationalStore.ResultSet = await store.querySql(
      'SELECT content, transCn FROM Sentence WHERE wordSlug = ?',
      args,
    );
    try {
      while (sentenceSet.goToNextRow()) {
        sentences.push(Rows.sentence(sentenceSet));
      }
    } finally {
      sentenceSet.close();
    }

    const synonyms: SynonymItem[] = [];
    const synonymSet: relationalStore.ResultSet = await store.querySql(
      'SELECT pos, content, transCn FROM Synonym WHERE wordSlug = ?',
      args,
    );
    try {
      while (synonymSet.goToNextRow()) {
        synonyms.push(Rows.synonym(synonymSet));
      }
    } finally {
      synonymSet.close();
    }

    const cognates: CognateItem[] = [];
    const cognateSet: relationalStore.ResultSet = await store.querySql(
      'SELECT pos, content, transCn FROM Cognate WHERE wordSlug = ?',
      args,
    );
    try {
      while (cognateSet.goToNextRow()) {
        cognates.push(Rows.cognate(cognateSet));
      }
    } finally {
      cognateSet.close();
    }

    const detail: WordDetail = {
      word: word,
      translations: translations,
      phrases: phrases,
      sentences: sentences,
      synonyms: synonyms,
      cognates: cognates,
    };
    return detail;
  }
}
