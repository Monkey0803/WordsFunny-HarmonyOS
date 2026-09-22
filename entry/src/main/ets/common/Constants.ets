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
