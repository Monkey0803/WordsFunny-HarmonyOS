/**
 * Application-wide constants.
 */
export class Constants {
  // ---- offline corpus (rawfile assets) ----
  static readonly RAW_DB_ZIP: string = 'wordsfunny/db/wordsfunny.db.zip';
  static readonly RAW_META: string = 'wordsfunny/meta.json';
  static readonly RAW_COVER_DIR: string = 'wordsfunny/covers';

  // ---- downloadable packs ----
  static readonly RAW_PACKS: string = 'wordsfunny/packs.json';
  /** Directory under cacheDir holding <slug>.zip and its .part while downloading. */
  static readonly PACK_CACHE_DIR: string = 'packs';
  /**
   * Bytes per ranged request. The http API delivers a whole response body at once
   * (there is no chunk event), so a pack is fetched as a sequence of ranged reads:
   * that keeps memory bounded and gives pause/resume a natural boundary.
   */
  static readonly PACK_CHUNK_BYTES: number = 1024 * 1024;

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

  // ---- domain ----
  static readonly PAGE_SIZE: number = 20;
  static readonly OWNER_LOCAL: string = 'local';
  static readonly AUDIO_DICT_BASE: string = 'https://dict.youdao.com/dictvoice';

  // ---- AGC Cloud Foundation ----
  static readonly CLOUD_ZONE: string = 'wordsfunny';
  static readonly CLOUD_SCHEMA: string = 'app-schema.json';

  static readonly TAG: string = 'WordsFunny';
}
