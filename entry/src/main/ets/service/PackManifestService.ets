import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { Constants } from '../common/Constants';
import { Logger } from '../common/Logger';
import { PackEntry, PackManifest } from '../model/Types';

/**
 * The book list the app ships in rawfile/wordsfunny/packs.json.
 *
 * The bundled database only carries the core books, so this manifest — not the Book
 * table — is the source of truth for which books the list shows. Bundled books are
 * installed by definition; the rest carry the pack the app fetches on demand.
 */
export class PackManifestService {
  private static entries: PackEntry[] = [];
  private static baseUrl: string = '';
  private static loaded: boolean = false;

  static load(context: common.UIAbilityContext): void {
    if (PackManifestService.loaded) {
      return;
    }
    PackManifestService.loaded = true;
    try {
      const bytes: Uint8Array = context.resourceManager.getRawFileContentSync(Constants.RAW_PACKS);
      const text: string = util.TextDecoder.create('utf-8').decodeToString(bytes);
      const manifest = JSON.parse(text) as PackManifest;
      PackManifestService.entries = manifest.books;
      PackManifestService.baseUrl = manifest.baseUrl;
      Logger.info(
        Constants.TAG,
        `pack manifest: ${PackManifestService.entries.length} books, base ${PackManifestService.baseUrl}`,
      );
    } catch (err) {
      const failure = err as BusinessError;
      Logger.error(
        Constants.TAG,
        `pack manifest unavailable: code=${failure.code} message=${failure.message}`,
      );
    }
  }

  static isLoaded(): boolean {
    return PackManifestService.loaded;
  }

  static all(): PackEntry[] {
    return PackManifestService.entries;
  }

  static find(slug: string): PackEntry | undefined {
    for (const entry of PackManifestService.entries) {
      if (entry.slug === slug) {
        return entry;
      }
    }
    return undefined;
  }

  static urlOf(entry: PackEntry): string {
    return `${PackManifestService.baseUrl}/${entry.packFile}`;
  }
}
