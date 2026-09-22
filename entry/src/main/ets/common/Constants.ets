/**
 * Application-wide constants.
 */
export class Constants {
  // ---- offline corpus (rawfile assets) ----
  static readonly RAW_DB_ZIP: string = 'wordsfunny/db/wordsfunny.db.zip';
  static readonly RAW_META: string = 'wordsfunny/meta.json';
  static readonly RAW_COVER_DIR: string = 'wordsfunny/covers';

  // ---- relational store ----
  static readonly DB_NAME: string = 'wordsfunny.db';
  static readonly DB_CUSTOM_DIR: string = 'wordsfunny';
  /**
   * relationalStore resolves `customDir` under `<databaseDir>/rdb/`, although the
   * SDK only says "relative to the database directory". Verified on the HarmonyOS
   * 7.0.0 emulator: with customDir='wordsfunny' the store opened
   * <databaseDir>/rdb/wordsfunny/wordsfunny.db and created an empty one there,
   * while the extracted corpus sat unused in <databaseDir>/wordsfunny/. The corpus
   * must therefore be extracted under this root for the store to open it.
   */
  static readonly DB_STORE_ROOT: string = 'rdb';

  // ---- preferences ----
  static readonly PREF_STORE: string = 'wordsfunny_prefs';
  static readonly KEY_DATA_VERSION: string = 'dataVersion';
  static readonly KEY_OWNER: string = 'ownerKey';
  static readonly KEY_OWNER_NAME: string = 'ownerName';
  static readonly KEY_THEME: string = 'themeMode';
  static readonly KEY_ONLINE_AUDIO: string = 'onlineAudio';
  /** Set once the starter shelf has been considered; keeps it from ever re-seeding. */
  static readonly KEY_SHELF_SEEDED: string = 'shelfSeeded';

  // ---- domain ----
  static readonly PAGE_SIZE: number = 20;
  static readonly OWNER_LOCAL: string = 'local';
  static readonly AUDIO_DICT_BASE: string = 'https://dict.youdao.com/dictvoice';
  /**
   * Books a brand-new install starts with, so the home shelf is not an empty screen.
   * 首页只显示收藏，所以全新安装必须有点东西。All three ship in the corpus; a slug missing
   * from the store is skipped at seed time, so trimming the corpus only shrinks this list.
   */
  static readonly DEFAULT_SHELF_SLUGS: string[] = ['CET4_1', 'CET6_1', 'KaoYan_1'];

  // ---- AGC Cloud Foundation ----
  static readonly CLOUD_ZONE: string = 'wordsfunny';
  static readonly CLOUD_SCHEMA: string = 'app-schema.json';

  static readonly TAG: string = 'WordsFunny';
}
