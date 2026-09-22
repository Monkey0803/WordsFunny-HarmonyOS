import { AppEvents } from '../common/AppEvents';
import { Constants } from '../common/Constants';
import { Logger } from '../common/Logger';
import { BookItem } from '../model/Types';
import { BookRepository } from '../repository/BookRepository';
import { ProgressRepository } from '../repository/ProgressRepository';
import { PreferencesService } from './PreferencesService';

/**
 * Seeds the home shelf on a brand-new install.
 *
 * 首页只显示收藏，所以全新安装进来会是一块空白；这里先替用户收藏几本常见词书，
 * 让第一个画面是可用的书架而不是空态引导。
 *
 * It runs at most once per install. The marker is written after a successful seed, and
 * `freshInstall` is derived from whether the corpus had already been imported — so an
 * upgrade never has defaults injected into a shelf its owner already curated, and a user
 * who later empties the shelf on purpose is never overruled.
 */
export class ShelfService {
  static async seedIfFirstRun(ownerKey: string, freshInstall: boolean): Promise<void> {
    if (PreferencesService.getBoolean(Constants.KEY_SHELF_SEEDED, false)) {
      return;
    }
    if (!freshInstall) {
      // Upgraded install: its owner already has a shelf, so only record that the seed
      // question is settled and leave their books alone.
      PreferencesService.putBoolean(Constants.KEY_SHELF_SEEDED, true);
      Logger.info(Constants.TAG, 'existing install — default shelf skipped');
      return;
    }
    try {
      const books: BookItem[] = await BookRepository.listBooks();
      const known: Set<string> = new Set<string>();
      for (const book of books) {
        known.add(book.slug);
      }
      let seeded: number = 0;
      for (const slug of Constants.DEFAULT_SHELF_SLUGS) {
        // A trimmed corpus must only shrink the seed, never fail the boot.
        if (!known.has(slug)) {
          Logger.warn(Constants.TAG, `default shelf: ${slug} is not in the store, skipped`);
          continue;
        }
        await ProgressRepository.star(ownerKey, slug);
        seeded += 1;
      }
      // Written only after the seed succeeded: star() is idempotent (INSERT OR REPLACE
      // plus a merged PendingOp), so a crash halfway through just redoes the rest next launch.
      PreferencesService.putBoolean(Constants.KEY_SHELF_SEEDED, true);
      AppEvents.bumpRevision();
      Logger.info(Constants.TAG, `default shelf seeded: ${seeded}/${Constants.DEFAULT_SHELF_SLUGS.length}`);
    } catch (err) {
      // A failed seed must not block boot: the shelf simply stays empty and the marker is
      // left unset, so the next launch tries again.
      Logger.warn(Constants.TAG, `default shelf seed failed: ${err}`);
    }
  }
}
