import { Constants } from '../common/Constants';
import { ListDataSource } from '../common/ListDataSource';
import { Logger } from '../common/Logger';
import { WordDetailParams } from '../common/NavParams';
import { BookItem, WordItem } from '../model/Types';
import { BookRepository } from '../repository/BookRepository';
import { WordPage, WordRepository } from '../repository/WordRepository';

@Component
export struct SearchView {
  pathStack: NavPathStack = new NavPathStack();
  @State keyword: string = '';
  @State searching: boolean = false;
  @State searched: boolean = false;
  @State bookNames: Map<string, string> = new Map();
  private source: ListDataSource<WordItem> = new ListDataSource<WordItem>();
  private cursor: number = 0;
  private hasMore: boolean = true;
  private loadingMore: boolean = false;
  private timerId: number = -1;

  aboutToAppear(): void {
    this.loadBookNames();
  }

  private async loadBookNames(): Promise<void> {
    try {
      const books: BookItem[] = await BookRepository.listBooks();
      const names: Map<string, string> = new Map<string, string>();
      for (const book of books) {
        names.set(book.slug, book.name);
      }
      this.bookNames = names;
    } catch (err) {
      Logger.warn(Constants.TAG, `load book names failed: ${err}`);
    }
  }

  private onKeywordChange(value: string): void {
    this.keyword = value;
    if (this.timerId !== -1) {
      clearTimeout(this.timerId);
    }
    this.timerId = setTimeout(() => {
      this.runSearch();
    }, 300);
  }

  private async runSearch(): Promise<void> {
    const trimmed: string = this.keyword.trim();
    this.source.clear();
    this.cursor = 0;
    this.hasMore = true;
    if (trimmed.length === 0) {
      this.searched = false;
      return;
    }
    this.searching = true;
    try {
      const page: WordPage = await WordRepository.searchWords(trimmed, 0);
      this.source.replaceAll(page.words);
      const next: number | undefined = page.nextCursor;
      if (next !== undefined) {
        this.cursor = next;
        this.hasMore = true;
      } else {
        this.hasMore = false;
      }
      this.searched = true;
    } catch (err) {
      Logger.error(Constants.TAG, `search failed: ${err}`);
    } finally {
      this.searching = false;
    }
  }

  private async loadMore(): Promise<void> {
    if (this.loadingMore || !this.hasMore || this.keyword.trim().length === 0) {
      return;
    }
    this.loadingMore = true;
    try {
      const page: WordPage = await WordRepository.searchWords(this.keyword.trim(), this.cursor);
      this.source.append(page.words);
      const next: number | undefined = page.nextCursor;
      if (next !== undefined) {
        this.cursor = next;
      } else {
        this.hasMore = false;
      }
    } catch (err) {
      Logger.error(Constants.TAG, `search page failed: ${err}`);
      this.hasMore = false;
    } finally {
      this.loadingMore = false;
    }
  }

  private openWord(item: WordItem): void {
    const params: WordDetailParams = { wordSlug: item.slug, bookSlug: item.bookSlug };
    this.pathStack.pushPathByName('WordDetailPage', params, false);
  }

  @Builder
  resultRow(item: WordItem) {
    Column({ space: 4 }) {
      Text(item.word)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      Text(`${this.bookNames.get(item.bookSlug) ?? item.bookSlug}  ·  ${item.usPronounce}`)
        .fontSize(12)
        .fontColor($r('app.color.text_tertiary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .width('100%')
    .padding(12)
    .borderRadius(12)
    .backgroundColor($r('app.color.surface_card'))
    .alignItems(HorizontalAlign.Start)
    .onClick(() => {
      this.openWord(item);
    })
  }

  build() {
    Column() {
      Text('搜索')
        .fontSize(26)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 8 })

      TextInput({ placeholder: '输入单词，跨全部词书检索', text: this.keyword })
        .margin({ left: 16, right: 16, bottom: 8 })
        .onChange((value: string) => {
          this.onKeywordChange(value);
        })

      if (this.searching) {
        Column() {
          LoadingProgress().width(40).height(40)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (!this.searched) {
        Column() {
          Text('输入关键词开始搜索')
            .fontSize(15)
            .fontColor($r('app.color.text_secondary'))
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.source.totalCount() === 0) {
        Column() {
          Text('没有找到匹配的单词')
            .fontSize(15)
            .fontColor($r('app.color.text_secondary'))
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 8 }) {
          LazyForEach(this.source, (item: WordItem) => {
            ListItem() {
              this.resultRow(item)
            }
          }, (item: WordItem) => item.slug)
        }
        .cachedCount(6)
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16 })
        .scrollBar(BarState.Off)
        .onReachEnd(() => {
          this.loadMore();
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }
}
