import { uiMaterial } from '@kit.ArkUI';
import { AppEvents } from '../common/AppEvents';
import { Constants } from '../common/Constants';
import { ListDataSource } from '../common/ListDataSource';
import { Logger } from '../common/Logger';
import { WordsParams } from '../common/NavParams';
import { BookItem } from '../model/Types';
import { BookRepository } from '../repository/BookRepository';
import { ProgressRepository } from '../repository/ProgressRepository';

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

  private async reload(): Promise<void> {
    try {
      const books: BookItem[] = await BookRepository.listBooks();
      const doneMap: Map<string, number> = await BookRepository.doneCountsByBook(this.ownerKey);
      const starred: string[] = await ProgressRepository.starredSlugs(this.ownerKey);
      this.books = books;
      this.doneMap = doneMap;
      this.starred = starred;
      this.applyFilter();
    } catch (err) {
      Logger.error(Constants.TAG, `load books failed: ${err}`);
    } finally {
      this.loading = false;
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
        Text(`${this.doneMap.get(item.slug) ?? 0} / ${item.wordsCount} 已掌握`)
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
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
      this.openBook(item);
    })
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
          }, (item: BookItem) => item.slug)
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
