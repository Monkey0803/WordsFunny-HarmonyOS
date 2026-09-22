/**
 * DDL owned by the app for on-demand pack downloads.
 *
 * The partial file itself lives in the cache directory, so this table only has to
 * re-surface an interrupted task to the UI on the next launch. Resume always trusts
 * the file's size rather than `received`, because the file is the thing that actually
 * survived a process death.
 */
export class PackSchema {
  static readonly DDL: string[] = [
    `CREATE TABLE IF NOT EXISTS PackTask(
       bookSlug TEXT NOT NULL PRIMARY KEY,
       state TEXT NOT NULL,
       received INTEGER NOT NULL,
       total INTEGER NOT NULL,
       message TEXT NOT NULL,
       updatedAt INTEGER NOT NULL
     )`,
    `CREATE INDEX IF NOT EXISTS idx_pack_task_state ON PackTask(state)`,
  ];
}
