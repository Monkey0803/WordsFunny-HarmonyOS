/**
 * DDL owned by the app (not by the shipped content database).
 * Every statement is idempotent so it can run on every launch.
 *
 * ownerKey isolates data per signed-in Huawei account ('local' when signed out)
 * so switching accounts never leaks another account's progress.
 */
export class LocalSchema {
  static readonly DDL: string[] = [
    `CREATE TABLE IF NOT EXISTS StarBook(
       bookSlug TEXT NOT NULL,
       ownerKey TEXT NOT NULL,
       createdAt INTEGER NOT NULL,
       updatedAt INTEGER NOT NULL,
       dirty INTEGER NOT NULL DEFAULT 1,
       PRIMARY KEY (bookSlug, ownerKey)
     )`,
    `CREATE TABLE IF NOT EXISTS WordProgress(
       wordSlug TEXT NOT NULL,
       ownerKey TEXT NOT NULL,
       doneAt INTEGER NOT NULL,
       updatedAt INTEGER NOT NULL,
       dirty INTEGER NOT NULL DEFAULT 1,
       PRIMARY KEY (wordSlug, ownerKey)
     )`,
    `CREATE TABLE IF NOT EXISTS PendingOp(
       id INTEGER PRIMARY KEY AUTOINCREMENT,
       ownerKey TEXT NOT NULL,
       entity TEXT NOT NULL,
       entityKey TEXT NOT NULL,
       op TEXT NOT NULL,
       updatedAt INTEGER NOT NULL
     )`,
    `CREATE INDEX IF NOT EXISTS idx_star_owner ON StarBook(ownerKey)`,
    `CREATE INDEX IF NOT EXISTS idx_progress_owner ON WordProgress(ownerKey)`,
    `CREATE INDEX IF NOT EXISTS idx_progress_book ON WordProgress(ownerKey, wordSlug)`,
    `CREATE INDEX IF NOT EXISTS idx_pending_owner ON PendingOp(ownerKey)`,
  ];
}
