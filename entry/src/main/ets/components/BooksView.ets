import { uiMaterial } from '@kit.ArkUI';
import { AppEvents } from '../common/AppEvents';
import { Constants } from '../common/Constants';
import { ListDataSource } from '../common/ListDataSource';
import { Logger } from '../common/Logger';
import { WordsParams } from '../common/NavParams';
import { BookItem, PackEntry, PackState, PackStatus } from '../model/Types';
import { BookRepository } from '../repository/BookRepository';
import { ProgressRepository } from '../repository/ProgressRepository';
import { PackDownloadService } from '../service/PackDownloadService';
import { PackManifestService } from '../service/PackManifestService';

@Component
export struct BooksView {
  pathStack: NavPathStack = new NavPathStack();
  @StorageLink('ownerKey') ownerKey: string = Constants.OWNER_LOCAL;
  @StorageLink('dataRevision') @Watch('onRevisionChanged') revision: number = 0;
  @State books: BookItem[] = [];
  @State doneMap: Map<string, number> = new Map();
  @State starred: string[] = [];
  @State starredOnly: boolean = false;
  @State loading: boolean = true;
  private source: ListDataSource<BookItem> = new ListDataSource<BookItem>();

  aboutToAppear(): void {
    this.reload();
  }

  onRevisionChanged(): void {
    this.reload();
  }

  /** Guards against overlapping reloads writing older snapshots over newer ones. */
  private reloadSeq: number = 0;

  private async reload(): Promise<void> {
    // Fired on every revision bump, so reloads overlap: without this guard a slow
    // pre-install reload can land after the post-install one and restore stale rows.
    const seq: number = this.reloadSeq + 1;
    this.reloadSeq = seq;
    try {
      const books: BookItem[] = await BookRepository.listBooks();
      const doneMap: Map<string, number> = await BookRepository.doneCountsByBook(this.ownerKey);
      const starred: string[] = await ProgressRepository.starredSlugs(this.ownerKey);
      if (seq !== this.reloadSeq) {
        return;
      }
      this.books = books;
      this.doneMap = doneMap;
      this.starred = starred;
      this.applyFilter();
      let installedCount: number = 0;
      for (const book of books) {
        if (book.installed) {
          installedCount += 1;
        }
      }
      Logger.info(Constants.TAG, `books reloaded: ${books.length} listed, ${installedCount} installed`);
    } catch (err) {
      Logger.error(Constants.TAG, `load books failed: ${err}`);
    } finally {
      if (seq === this.reloadSeq) {
        this.loading = false;
      }
    }
  }

  private applyFilter(): void {
    if (this.starredOnly) {
      const filtered: BookItem[] = this.books.filter((book: BookItem) => this.starred.includes(book.slug));
      this.source.replaceAll(filtered);
    } else {
      this.source.replaceAll(this.books);
    }
  }

  private isStarred(slug: string): boolean {
    return this.starred.includes(slug);
  }

  /**
   * LazyForEach reuses the view of an unchanged key, so the key has to carry the state
   * the row renders: whether the book is installed, its download state, and progress in
   * coarse steps. Without this a finished download keeps showing "点按下载" until the
   * list is rebuilt from scratch, and the progress bar never moves.
   */
  private rowKey(item: BookItem): string {
    const status: PackStatus = PackDownloadService.statusOf(item.slug);
    const step: number = status.total > 0
      ? Math.floor(((status.received * 100) / status.total) / 10)
      : 0;
    return `${item.slug}#${item.installed ? 1 : 0}#${status.state as string}#${step}`;
  }

  private async toggleStar(slug: string): Promise<void> {
    try {
      if (this.isStarred(slug)) {
        await ProgressRepository.unstar(this.ownerKey, slug);
      } else {
        await ProgressRepository.star(this.ownerKey, slug);
      }
      AppEvents.bumpRevision();
    } catch (err) {
      Logger.error(Constants.TAG, `toggle star failed: ${err}`);
    }
  }

  private openBook(item: BookItem): void {
    const params: WordsParams = { bookSlug: item.slug, bookName: item.name };
    this.pathStack.pushPathByName('WordsPage', params, false);
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
  }

  /**
   * Tapping a book that is not installed drives its download instead of opening an
   * empty word list: start, pause while it runs, or resume when it is paused.
   */
  private onRowTap(item: BookItem): void {
    if (item.installed) {
      this.openBook(item);
      return;
    }
    const status: PackStatus = PackDownloadService.statusOf(item.slug);
    if (status.state === PackState.DOWNLOADING) {
      PackDownloadService.pause(item.slug);
      return;
    }
    const entry: PackEntry | undefined = PackManifestService.find(item.slug);
    if (entry === undefined || !entry.available || entry.packFile.length === 0) {
      this.toast('该词书暂未提供下载');
      return;
    }
    PackDownloadService.start(entry);
  }

  private isBusy(slug: string): boolean {
    const state: PackState = PackDownloadService.statusOf(slug).state;
    return state === PackState.DOWNLOADING || state === PackState.INSTALLING;
  }

  private progressValue(slug: string): number {
    const status: PackStatus = PackDownloadService.statusOf(slug);
    if (status.total <= 0) {
      return 0;
    }
    return Math.floor((status.received * 100) / status.total);
  }

  private progressLabel(slug: string): string {
    const status: PackStatus = PackDownloadService.statusOf(slug);
    if (status.state === PackState.INSTALLING) {
      return '导入中';
    }
    return `${this.progressValue(slug)}%`;
  }

  private downloadHint(slug: string, packBytes: number): string {
    const status: PackStatus = PackDownloadService.statusOf(slug);
    if (status.state === PackState.PAUSED) {
      return `已暂停 ${this.progressValue(slug)}% · 点按继续`;
    }
    if (status.state === PackState.FAILED) {
      return `${status.message} · 点按重试`;
    }
    return `点按下载 · ${(packBytes / 1048576).toFixed(1)} MB`;
  }

  private cardMaterial(): uiMaterial.ImmersiveMaterial {
    return new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.THIN,
      interactive: true,
      lightEffect: { color: Color.White },
    });
  }

  @Builder
  bookRow(item: BookItem) {
    Row({ space: 12 }) {
      Image($rawfile(`wordsfunny/covers/${item.coverLocal}`))
        .width(52)
        .height(68)
        .borderRadius(6)
        .objectFit(ImageFit.Cover)
        .backgroundColor($r('app.color.divider_line'))

      Column({ space: 6 }) {
        Text(item.name)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if (item.installed) {
          Text(`${this.doneMap.get(item.slug) ?? 0} / ${item.wordsCount} 已掌握`)
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
        } else {
          this.downloadLine(item)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Text(this.isStarred(item.slug) ? '★' : '☆')
        .fontSize(22)
        .fontColor(this.isStarred(item.slug) ? $r('app.color.accent_primary') : $r('app.color.text_tertiary'))
        .width(40)
        .height(40)
        .textAlign(TextAlign.Center)
        .onClick(() => {
          this.toggleStar(item.slug);
        })
    }
    .width('100%')
    .padding(12)
    .borderRadius(16)
    .backgroundColor($r('app.color.surface_card'))
    .systemMaterial(this.cardMaterial())
    .onClick(() => {
      this.onRowTap(item);
    })
  }

  /**
   * Subtitle for a book that is not in the store yet: its download state, or a
   * progress bar while it runs. @Builder bodies cannot declare locals, so every
   * value here comes from a method.
   */
  @Builder
  downloadLine(item: BookItem) {
    if (!item.available) {
      Text('暂未提供下载')
        .fontSize(12)
        .fontColor($r('app.color.text_tertiary'))
    } else if (this.isBusy(item.slug)) {
      Row({ space: 8 }) {
        Progress({ value: this.progressValue(item.slug), total: 100, type: ProgressType.Linear })
          .layoutWeight(1)
        Text(this.progressLabel(item.slug))
          .fontSize(11)
          .fontColor($r('app.color.accent_primary'))
      }
      .width('100%')
    } else {
      Text(this.downloadHint(item.slug, item.packBytes))
        .fontSize(12)
        .fontColor($r('app.color.accent_primary'))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
  }

  build() {
    Column() {
      Row() {
        Text('词书')
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text(this.starredOnly ? '只看收藏' : '全部词书')
          .fontSize(13)
          .fontColor(this.starredOnly ? $r('app.color.accent_primary') : $r('app.color.text_secondary'))
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .borderRadius(14)
          .backgroundColor(this.starredOnly ? $r('app.color.accent_soft') : $r('app.color.surface_card'))
          .onClick(() => {
            this.starredOnly = !this.starredOnly;
            this.applyFilter();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })

      if (this.loading) {
        Column() {
          LoadingProgress().width(48).height(48)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 10 }) {
          LazyForEach(this.source, (item: BookItem) => {
            ListItem() {
              this.bookRow(item)
            }
          }, (item: BookItem) => this.rowKey(item))
        }
        .cachedCount(4)
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16 })
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }
}
