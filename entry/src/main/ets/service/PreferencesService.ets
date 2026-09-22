import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { Constants } from '../common/Constants';
import { Logger } from '../common/Logger';

/**
 * Thin wrapper over the app preference store (synchronous, so it is usable
 * during startup before the UI is built).
 *
 * Preferences hold the theme, the online-audio switch and the imported-corpus
 * version, so every operation here is best-effort: a store failure must degrade to
 * the caller's default rather than break boot. Failures are logged with their
 * BusinessError code, because the code is what distinguishes a store-level problem
 * from a bad call.
 */
export class PreferencesService {
  private static store: preferences.Preferences | undefined = undefined;

  private static describe(err: BusinessError): string {
    return err.code === undefined ? err.message : `code=${err.code} message=${err.message}`;
  }

  static init(context: common.UIAbilityContext): void {
    if (PreferencesService.store !== undefined) {
      return;
    }
    try {
      const options: preferences.Options = { name: Constants.PREF_STORE };
      PreferencesService.store = preferences.getPreferencesSync(context, options);
    } catch (err) {
      // Stay uninitialised: reads fall back to defaults and writes no-op, so the
      // app remains usable for this launch instead of failing at the boot screen.
      Logger.error(
        Constants.TAG,
        `preference store unavailable: ${PreferencesService.describe(err as BusinessError)}`,
      );
    }
  }

  static getString(key: string, defValue: string): string {
    const store = PreferencesService.store;
    if (store === undefined) {
      return defValue;
    }
    try {
      const value = store.getSync(key, defValue) as string;
      return value === undefined ? defValue : value;
    } catch (err) {
      Logger.warn(Constants.TAG, `read ${key} failed: ${PreferencesService.describe(err as BusinessError)}`);
      return defValue;
    }
  }

  static putString(key: string, value: string): void {
    const store = PreferencesService.store;
    if (store === undefined) {
      return;
    }
    try {
      store.putSync(key, value);
      store.flush();
    } catch (err) {
      Logger.warn(Constants.TAG, `write ${key} failed: ${PreferencesService.describe(err as BusinessError)}`);
    }
  }

  static getBoolean(key: string, defValue: boolean): boolean {
    const store = PreferencesService.store;
    if (store === undefined) {
      return defValue;
    }
    try {
      const value = store.getSync(key, defValue) as boolean;
      return value === undefined ? defValue : value;
    } catch (err) {
      Logger.warn(Constants.TAG, `read ${key} failed: ${PreferencesService.describe(err as BusinessError)}`);
      return defValue;
    }
  }

  static putBoolean(key: string, value: boolean): void {
    const store = PreferencesService.store;
    if (store === undefined) {
      return;
    }
    try {
      store.putSync(key, value);
      store.flush();
    } catch (err) {
      Logger.warn(Constants.TAG, `write ${key} failed: ${PreferencesService.describe(err as BusinessError)}`);
    }
  }

  static getNumber(key: string, defValue: number): number {
    const store = PreferencesService.store;
    if (store === undefined) {
      return defValue;
    }
    try {
      const value = store.getSync(key, defValue) as number;
      return value === undefined ? defValue : value;
    } catch (err) {
      Logger.warn(Constants.TAG, `read ${key} failed: ${PreferencesService.describe(err as BusinessError)}`);
      return defValue;
    }
  }

  static putNumber(key: string, value: number): void {
    const store = PreferencesService.store;
    if (store === undefined) {
      return;
    }
    try {
      store.putSync(key, value);
      store.flush();
    } catch (err) {
      Logger.warn(Constants.TAG, `write ${key} failed: ${PreferencesService.describe(err as BusinessError)}`);
    }
  }

  static remove(key: string): void {
    const store = PreferencesService.store;
    if (store === undefined) {
      return;
    }
    try {
      store.deleteSync(key);
      store.flush();
    } catch (err) {
      Logger.warn(Constants.TAG, `delete ${key} failed: ${PreferencesService.describe(err as BusinessError)}`);
    }
  }

  static logMissing(key: string): void {
    Logger.warn(Constants.TAG, `preference store not initialised while reading ${key}`);
  }
}
