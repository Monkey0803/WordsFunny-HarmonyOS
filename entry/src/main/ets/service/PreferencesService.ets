import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { Constants } from '../common/Constants';
import { Logger } from '../common/Logger';

/**
 * Thin wrapper over the app preference store (synchronous, so it is usable
 * during startup before the UI is built).
 */
export class PreferencesService {
  private static store: preferences.Preferences | undefined = undefined;

  static init(context: common.UIAbilityContext): void {
    if (PreferencesService.store === undefined) {
      const options: preferences.Options = { name: Constants.PREF_STORE };
      PreferencesService.store = preferences.getPreferencesSync(context, options);
    }
  }

  static getString(key: string, defValue: string): string {
    const store = PreferencesService.store;
    if (store === undefined) {
      return defValue;
    }
    const value = store.getSync(key, defValue) as string;
    return value === undefined ? defValue : value;
  }

  static putString(key: string, value: string): void {
    const store = PreferencesService.store;
    if (store === undefined) {
      return;
    }
    store.putSync(key, value);
    store.flush();
  }

  static getBoolean(key: string, defValue: boolean): boolean {
    const store = PreferencesService.store;
    if (store === undefined) {
      return defValue;
    }
    const value = store.getSync(key, defValue) as boolean;
    return value === undefined ? defValue : value;
  }

  static putBoolean(key: string, value: boolean): void {
    const store = PreferencesService.store;
    if (store === undefined) {
      return;
    }
    store.putSync(key, value);
    store.flush();
  }

  static getNumber(key: string, defValue: number): number {
    const store = PreferencesService.store;
    if (store === undefined) {
      return defValue;
    }
    const value = store.getSync(key, defValue) as number;
    return value === undefined ? defValue : value;
  }

  static putNumber(key: string, value: number): void {
    const store = PreferencesService.store;
    if (store === undefined) {
      return;
    }
    store.putSync(key, value);
    store.flush();
  }

  static remove(key: string): void {
    const store = PreferencesService.store;
    if (store === undefined) {
      return;
    }
    store.deleteSync(key);
    store.flush();
  }

  static logMissing(key: string): void {
    Logger.warn(Constants.TAG, `preference store not initialised while reading ${key}`);
  }
}
