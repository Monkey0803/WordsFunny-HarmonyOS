/**
 * Shared domain types. Declared once here and imported everywhere else.
 */

export interface BookItem {
  id: number;
  slug: string;
  name: string;
  coverLocal: string;
  wordsCount: number;
  /** Rows are present in the store: bundled in the HAP or downloaded already. */
  installed: boolean;
  /** A pack for this book exists on the server. */
  available: boolean;
  /** Pack size in bytes, 0 when bundled or unavailable. */
  packBytes: number;
}

/** One entry of rawfile/wordsfunny/packs.json — the full book list the app ships. */
export interface PackEntry {
  id: number;
  slug: string;
  name: string;
  coverLocal: string;
  wordsCount: number;
  bundled: boolean;
  available: boolean;
  packFile: string;
  packBytes: number;
  packSha256: string;
}

export interface PackManifest {
  manifestVersion: number;
  baseUrl: string;
  coreDataVersion: string;
  books: PackEntry[];
}

export enum PackState {
  IDLE = 'idle',
  DOWNLOADING = 'downloading',
  PAUSED = 'paused',
  INSTALLING = 'installing',
  INSTALLED = 'installed',
  FAILED = 'failed',
}

export interface PackStatus {
  state: PackState;
  received: number;
  total: number;
  message: string;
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
