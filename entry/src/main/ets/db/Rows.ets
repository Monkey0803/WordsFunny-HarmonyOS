import { relationalStore } from '@kit.ArkData';
import { BookCategories } from '../common/BookCategories';
import {
  BookItem,
  CognateItem,
  PhraseItem,
  SentenceItem,
  SynonymItem,
  TranslationItem,
  WordItem,
} from '../model/Types';

/**
 * ResultSet -> model mappers. Column lookup is by name so the SQL
 * projection order cannot silently drift.
 */
export class Rows {
  static book(rs: relationalStore.ResultSet): BookItem {
    const slug: string = rs.getString(rs.getColumnIndex('slug'));
    const item: BookItem = {
      id: rs.getLong(rs.getColumnIndex('id')),
      slug: slug,
      name: rs.getString(rs.getColumnIndex('name')),
      coverLocal: rs.getString(rs.getColumnIndex('coverLocal')),
      wordsCount: rs.getLong(rs.getColumnIndex('wordsCount')),
      // The corpus has no category column, so the bucket is derived from the slug here
      // rather than stored. Every BookItem comes through this mapper.
      category: BookCategories.keyOf(slug),
    };
    return item;
  }

  static word(rs: relationalStore.ResultSet): WordItem {
    const item: WordItem = {
      id: rs.getLong(rs.getColumnIndex('id')),
      bookSlug: rs.getString(rs.getColumnIndex('bookSlug')),
      slug: rs.getString(rs.getColumnIndex('slug')),
      word: rs.getString(rs.getColumnIndex('word')),
      usPronounce: rs.getString(rs.getColumnIndex('usPronounce')),
      ukPronounce: rs.getString(rs.getColumnIndex('ukPronounce')),
      remember: rs.getString(rs.getColumnIndex('remember')),
    };
    return item;
  }

  static translation(rs: relationalStore.ResultSet): TranslationItem {
    const item: TranslationItem = {
      pos: rs.getString(rs.getColumnIndex('pos')),
      transCn: rs.getString(rs.getColumnIndex('transCn')),
      transEn: rs.getString(rs.getColumnIndex('transEn')),
    };
    return item;
  }

  static phrase(rs: relationalStore.ResultSet): PhraseItem {
    const item: PhraseItem = {
      content: rs.getString(rs.getColumnIndex('content')),
      transCn: rs.getString(rs.getColumnIndex('transCn')),
    };
    return item;
  }

  static sentence(rs: relationalStore.ResultSet): SentenceItem {
    const item: SentenceItem = {
      content: rs.getString(rs.getColumnIndex('content')),
      transCn: rs.getString(rs.getColumnIndex('transCn')),
    };
    return item;
  }

  static synonym(rs: relationalStore.ResultSet): SynonymItem {
    const item: SynonymItem = {
      pos: rs.getString(rs.getColumnIndex('pos')),
      content: rs.getString(rs.getColumnIndex('content')),
      transCn: rs.getString(rs.getColumnIndex('transCn')),
    };
    return item;
  }

  static cognate(rs: relationalStore.ResultSet): CognateItem {
    const item: CognateItem = {
      pos: rs.getString(rs.getColumnIndex('pos')),
      content: rs.getString(rs.getColumnIndex('content')),
      transCn: rs.getString(rs.getColumnIndex('transCn')),
    };
    return item;
  }
}
