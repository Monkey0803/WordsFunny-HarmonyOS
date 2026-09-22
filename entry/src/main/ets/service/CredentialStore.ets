import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { Logger } from '../common/Logger';

/**
 * Stores the Huawei account identity token in the system Asset Store
 * (hardware-backed, never plain text on disk).
 */
export class CredentialStore {
  private static readonly ALIAS: string = 'wordsfunny_huawei_token';

  private static encode(value: string): Uint8Array {
    return util.TextEncoder.create('utf-8').encode(value);
  }

  private static decode(value: Uint8Array): string {
    return util.TextDecoder.create('utf-8').decodeToString(value);
  }

  static async saveToken(token: string): Promise<boolean> {
    try {
      await CredentialStore.removeToken();
      const attributes: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      attributes.set(asset.Tag.ALIAS, CredentialStore.encode(CredentialStore.ALIAS));
      attributes.set(asset.Tag.SECRET, CredentialStore.encode(token));
      attributes.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      attributes.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      await asset.add(attributes);
      return true;
    } catch (err) {
      Logger.warn('WordsFunny', `asset store save failed: ${err}`);
      return false;
    }
  }

  static async readToken(): Promise<string> {
    try {
      const query: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      query.set(asset.Tag.ALIAS, CredentialStore.encode(CredentialStore.ALIAS));
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      const results: Array<asset.AssetMap> = await asset.query(query);
      if (results.length === 0) {
        return '';
      }
      const secret = results[0].get(asset.Tag.SECRET);
      if (secret === undefined) {
        return '';
      }
      return CredentialStore.decode(secret as Uint8Array);
    } catch (err) {
      Logger.warn('WordsFunny', `asset store read failed: ${err}`);
      return '';
    }
  }

  static async removeToken(): Promise<void> {
    try {
      const query: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      query.set(asset.Tag.ALIAS, CredentialStore.encode(CredentialStore.ALIAS));
      await asset.remove(query);
    } catch (err) {
      // nothing stored — nothing to remove
    }
  }
}
