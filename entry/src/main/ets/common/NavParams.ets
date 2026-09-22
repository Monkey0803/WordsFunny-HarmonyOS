/**
 * Navigation payload types. Declared once and imported by the pages that
 * receive them through the NavPathStack.
 */
export interface WordsParams {
  bookSlug: string;
  bookName: string;
}

export interface WordDetailParams {
  wordSlug: string;
  bookSlug: string;
}
