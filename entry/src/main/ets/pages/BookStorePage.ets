import { AppEvents } from '../common/AppEvents';
import { BookCategories, BookCategory } from '../common/BookCategories';
import { Constants } from '../common/Constants';
import { ListDataSource } from '../common/ListDataSource';
import { Logger } from '../common/Logger';
import { WordsParams } from '../common/NavParams';
import { BookItem } from '../model/Types';
import { BookRepository } from '../repository/BookRepository';
import { ProgressRepository } from '../repository/ProgressRepository';

/**
 * 词书库: browse every bundled book by type and pick which ones live on the home shelf.
 *
 * Starring is the only way a book reaches 我的词书, and it is explicit here — tapping a
 * row opens the word list without adding it, so a look around never changes the shelf.
 */
@Component
export struct BookStorePage {
  pathStack: NavPathStack = new NavPathStack();
  @StorageLink('ownerKey') ownerKey: string = Constants.OWNER_LOCAL;
  @StorageLink('dataRevision') @Watch('onRevisionChanged') revision: number = 0;
  @State books: BookItem[] = [];
  @State starred: string[] = [];
  @State activeCategory: string = BookCategories.ALL;
  @State loading: boolean = true;
  private source: ListDataSource<BookItem> = new ListDataSource<BookItem>();

  aboutToAppear(): void {
    this.reload();
  }

  onRevisionChanged(): void {
    this.reload();
  }

  private reloadSeq: number = 0;

  private async reload(): Promise<void> {
    const seq: number = this.reloadSeq + 1;
    this.reloadSeq = seq;
    try {
      const books: BookItem[] = await BookRepository.listBooks();
      const starred: string[] = await ProgressRepository.starredSlugs(this.ownerKey);
      if (seq !== this.reloadSeq) {
        return;
      }
      this.books = books;
      this.starred = starred;
      this.applyFilter();
    } catch (err) {
      Logger.error(Constants.TAG, `load store books failed: ${err}`);
    } finally {
      if (seq === this.reloadSeq) {
        this.loading = false;
      }
    }
  }

  private isStarred(slug: string): boolean {
    return this.starred.includes(slug);
  }

  /** Unlike the shelf, the store lists every type it actually carries. */
  private buckets(): BookCategory[] {
    const counts: Map<string, number> = new Map();
    for (const book of this.books) {
      counts.set(book.category, (counts.get(book.category) ?? 0) + 1);
    }
    const buckets: BookCategory[] = [];
    for (const bucket of BookCategories.ordered()) {
      if (bucket.key === BookCategories.ALL || (counts.get(bucket.key) ?? 0) > 0) {
        buckets.push(bucket);
      }
    }
    return buckets;
  }

  private applyFilter(): void {
    if (this.activeCategory === BookCategories.ALL) {
      this.source.replaceAll(this.books);
    } else {
      this.source.replaceAll(
        this.books.filter((book: BookItem) => book.category === this.activeCategory),
      );
    }
  }

  private switchCategory(key: string): void {
    this.activeCategory = key;
    this.applyFilter();
  }

  private async toggleStar(item: BookItem): Promise<void> {
    const starred: boolean = this.isStarred(item.slug);
    try {
      if (starred) {
        await ProgressRepository.unstar(this.ownerKey, item.slug);
        this.toast('已移出我的词书');
      } else {
        await ProgressRepository.star(this.ownerKey, item.slug);
        this.toast('已添加到我的词书');
      }
      AppEvents.bumpRevision();
    } catch (err) {
      Logger.error(Constants.TAG, `toggle star ${item.slug} failed: ${err}`);
    }
  }

  private openBook(item: BookItem): void {
    const params: WordsParams = { bookSlug: item.slug, bookName: item.name };
    this.pathStack.pushPathByName('WordsPage', params, false);
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
  }

  @Builder
  categoryChip(bucket: BookCategory) {
    Text(bucket.label)
      .fontSize(14)
      .fontColor(this.activeCategory === bucket.key
        ? $r('app.color.accent_primary')
        : $r('app.color.text_secondary'))
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .borderRadius(15)
      .backgroundColor(this.activeCategory === bucket.key
        ? $r('app.color.accent_soft')
        : $r('app.color.surface_card'))
      .onClick(() => {
        this.switchCategory(bucket.key);
      })
  }

  @Builder
  storeRow(item: BookItem) {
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
        Text(`${item.wordsCount} 词`)
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text(this.isStarred(item.slug) ? '★' : '☆')
        .fontSize(22)
        .fontColor(this.isStarred(item.slug)
          ? $r('app.color.accent_primary')
          : $r('app.color.text_tertiary'))
        .width(40)
        .height(40)
        .textAlign(TextAlign.Center)
        .onClick(() => {
          this.toggleStar(item);
        })
    }
    .width('100%')
    .padding(12)
    .borderRadius(16)
    .backgroundColor($r('app.color.surface_card'))
    .onClick(() => {
      this.openBook(item);
    })
  }

  build() {
    NavDestination() {
      Column() {
        if (!this.loading) {
          Scroll() {
            Row({ space: 8 }) {
              ForEach(this.buckets(), (bucket: BookCategory) => {
                this.categoryChip(bucket)
              }, (bucket: BookCategory) => bucket.key)
            }
            .padding({ left: 16, right: 16 })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .margin({ top: 8, bottom: 8 })
        }

        if (this.loading) {
          Column() {
            LoadingProgress().width(48).height(48)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.source.totalCount() === 0) {
          Column() {
            Text('该分类下暂无词书')
              .fontSize(14)
              .fontColor($r('app.color.text_secondary'))
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 10 }) {
            // The star is part of the key on purpose: LazyForEach reuses the view of an
            // unchanged key, so without it a toggled row keeps the old icon.
            LazyForEach(this.source, (item: BookItem) => {
              ListItem() {
                this.storeRow(item)
              }
            }, (item: BookItem) => `${item.slug}#${this.isStarred(item.slug) ? 1 : 0}`)
          }
          .cachedCount(4)
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 16, right: 16 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.page_background'))
    }
    .title('词书库')
  }
}
