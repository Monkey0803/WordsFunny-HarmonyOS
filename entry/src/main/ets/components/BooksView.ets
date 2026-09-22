import { uiMaterial } from '@kit.ArkUI';
import { AppEvents } from '../common/AppEvents';
import { BookCategories, BookCategory } from '../common/BookCategories';
import { Constants } from '../common/Constants';
import { ListDataSource } from '../common/ListDataSource';
import { Logger } from '../common/Logger';
import { BookStoreParams, WordsParams } from '../common/NavParams';
import { BookItem } from '../model/Types';
import { BookRepository } from '../repository/BookRepository';
import { ProgressRepository } from '../repository/ProgressRepository';

/**
 * The home book shelf: only books the user has favourited (★) appear here, so the list
 * is exactly "我的词书". Unstarring removes the row; everything else is browsed and
 * added in the 词书库 page the header links to.
 */
@Component
export struct BooksView {
  pathStack: NavPathStack = new NavPathStack();
  @StorageLink('ownerKey') ownerKey: string = Constants.OWNER_LOCAL;
  @StorageLink('dataRevision') @Watch('onRevisionChanged') revision: number = 0;
  @State books: BookItem[] = [];
  @State doneMap: Map<string, number> = new Map();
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

  /** Guards against overlapping reloads writing older snapshots over newer ones. */
  private reloadSeq: number = 0;

  private async reload(): Promise<void> {
    // Fired on every revision bump, so reloads overlap: without this guard a slow reload
    // can land after the one that followed a star toggle and restore a stale shelf.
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
      this.ensureCategory();
      this.applyFilter();
    } catch (err) {
      Logger.error(Constants.TAG, `load books failed: ${err}`);
    } finally {
      if (seq === this.reloadSeq) {
        this.loading = false;
      }
    }
  }

  /** @Builder bodies cannot declare locals, so every value here comes from a method. */
  private favoriteBooks(): BookItem[] {
    return this.books.filter((book: BookItem) => this.starred.includes(book.slug));
  }

  private hasFavorites(): boolean {
    return this.favoriteBooks().length > 0;
  }

  private isStarred(slug: string): boolean {
    return this.starred.includes(slug);
  }

  /**
   * Only buckets the shelf actually holds: a chip that can only lead to an empty list is
   * noise. `全部` is always present so the filter is always clearable.
   */
  private buckets(): BookCategory[] {
    const counts: Map<string, number> = new Map();
    for (const book of this.favoriteBooks()) {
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

  /**
   * The active chip disappears when its last book is unstarred; falling back to 全部
   * keeps the user from being parked on a filter that can never show anything again.
   */
  private ensureCategory(): void {
    if (this.activeCategory === BookCategories.ALL) {
      return;
    }
    const stillThere: boolean = this.favoriteBooks()
      .some((book: BookItem) => book.category === this.activeCategory);
    if (!stillThere) {
      this.activeCategory = BookCategories.ALL;
    }
  }

  private applyFilter(): void {
    const favorites: BookItem[] = this.favoriteBooks();
    if (this.activeCategory === BookCategories.ALL) {
      this.source.replaceAll(favorites);
    } else {
      this.source.replaceAll(
        favorites.filter((book: BookItem) => book.category === this.activeCategory),
      );
    }
  }

  private switchCategory(key: string): void {
    this.activeCategory = key;
    this.applyFilter();
  }

  private async removeFromShelf(slug: string): Promise<void> {
    try {
      await ProgressRepository.unstar(this.ownerKey, slug);
      this.toast('已移出我的词书');
      AppEvents.bumpRevision();
    } catch (err) {
      Logger.error(Constants.TAG, `unstar ${slug} failed: ${err}`);
    }
  }

  private openBook(item: BookItem): void {
    const params: WordsParams = { bookSlug: item.slug, bookName: item.name };
    this.pathStack.pushPathByName('WordsPage', params, false);
  }

  private openStore(): void {
    const params: BookStoreParams = { from: 'shelf' };
    this.pathStack.pushPathByName('BookStorePage', params, false);
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
  }

  private cardMaterial(): uiMaterial.ImmersiveMaterial {
    return new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.THIN,
      interactive: true,
      lightEffect: { color: Color.White },
    });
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
  shelfRow(item: BookItem) {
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
        Row({ space: 6 }) {
          Text(`${this.doneMap.get(item.slug) ?? 0} / ${item.wordsCount} 已掌握`)
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
          Text(BookCategories.labelOf(item.category))
            .fontSize(10)
            .fontColor($r('app.color.accent_primary'))
            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
            .borderRadius(6)
            .backgroundColor($r('app.color.accent_soft'))
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text(this.isStarred(item.slug) ? '★' : '☆')
        .fontSize(22)
        .fontColor($r('app.color.accent_primary'))
        .width(40)
        .height(40)
        .textAlign(TextAlign.Center)
        .onClick(() => {
          this.removeFromShelf(item.slug);
        })
    }
    .width('100%')
    .padding(12)
    .borderRadius(16)
    .backgroundColor($r('app.color.surface_card'))
    .systemMaterial(this.cardMaterial())
    .onClick(() => {
      this.openBook(item);
    })
  }

  @Builder
  emptyShelf() {
    Column({ space: 10 }) {
      Text('还没有添加词书')
        .fontSize(16)
        .fontColor($r('app.color.text_primary'))
      Text('去词书库挑一本，收藏后就会出现在这里')
        .fontSize(13)
        .fontColor($r('app.color.text_secondary'))
      Button('去词书库')
        .fontSize(14)
        .margin({ top: 6 })
        .onClick(() => {
          this.openStore();
        })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  emptyCategory() {
    Column() {
      Text('该分类下没有已收藏的词书')
        .fontSize(14)
        .fontColor($r('app.color.text_secondary'))
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  build() {
    Column() {
      Row() {
        Text('我的词书')
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text('词书库')
          .fontSize(13)
          .fontColor($r('app.color.accent_primary'))
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .borderRadius(14)
          .backgroundColor($r('app.color.accent_soft'))
          .onClick(() => {
            this.openStore();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })

      if (!this.loading && this.hasFavorites()) {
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
        .margin({ bottom: 8 })
      }

      if (this.loading) {
        Column() {
          LoadingProgress().width(48).height(48)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (!this.hasFavorites()) {
        this.emptyShelf()
      } else if (this.source.totalCount() === 0) {
        this.emptyCategory()
      } else {
        List({ space: 10 }) {
          LazyForEach(this.source, (item: BookItem) => {
            ListItem() {
              this.shelfRow(item)
            }
          }, (item: BookItem) => item.slug)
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
}
