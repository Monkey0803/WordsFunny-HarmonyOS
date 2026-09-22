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

/** Payload for the in-app legal documents (privacy policy / user agreement). */
export interface DocParams {
  docKind: string;
}

/** 词书库 takes no real payload, but the stack requires a typed param object. */
export interface BookStoreParams {
  from: string;
}
