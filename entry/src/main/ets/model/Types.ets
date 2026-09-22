/**
 * Shared domain types. Declared once here and imported everywhere else.
 */

export interface BookItem {
  id: number;
  slug: string;
  name: string;
  coverLocal: string;
  wordsCount: number;
  /** Browse bucket key (see BookCategories); derived from the slug, not stored. */
  category: string;
}

export interface WordItem {
  id: number;
  bookSlug: string;
  slug: string;
  word: string;
  usPronounce: string;
  ukPronounce: string;
  remember: string;
}

export interface TranslationItem {
  pos: string;
  transCn: string;
  transEn: string;
}

export interface PhraseItem {
  content: string;
  transCn: string;
}

export interface SentenceItem {
  content: string;
  transCn: string;
}

export interface SynonymItem {
  pos: string;
  content: string;
  transCn: string;
}

export interface CognateItem {
  pos: string;
  content: string;
  transCn: string;
}

export interface WordDetail {
  word: WordItem;
  translations: TranslationItem[];
  phrases: PhraseItem[];
  sentences: SentenceItem[];
  synonyms: SynonymItem[];
  cognates: CognateItem[];
}

export interface BookProgress {
  done: number;
  total: number;
}

export interface PendingOpItem {
  entity: string;
  key: string;
  op: string;
  updatedAt: number;
}

export enum ListTabType {
  ALL = 'ALL',
  DONE = 'DONE',
  UNDONE = 'UNDONE',
}

export enum ThemeMode {
  SYSTEM = 'system',
  LIGHT = 'light',
  DARK = 'dark',
}
