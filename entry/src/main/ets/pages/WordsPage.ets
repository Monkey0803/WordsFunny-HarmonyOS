import { AppEvents } from '../common/AppEvents';
import { Constants } from '../common/Constants';
import { ListDataSource } from '../common/ListDataSource';
import { Logger } from '../common/Logger';
import { WordDetailParams } from '../common/NavParams';
import { ListTabType, WordItem } from '../model/Types';
import { ProgressRepository } from '../repository/ProgressRepository';
import { WordPage, WordRepository } from '../repository/WordRepository';

@Component
export struct WordsPage {
  @Prop bookSlug: string = '';
  @Prop bookName: string = '';
  pathStack: NavPathStack = new NavPathStack();
  @StorageLink('ownerKey') ownerKey: string = Constants.OWNER_LOCAL;
  /** Word detail (or a sync) can write progress; refresh the derived state when it does. */
  @StorageLink('dataRevision') @Watch('onRevisionChanged') revision: number = 0;
  @State tab: ListTabType = ListTabType.ALL;
  @State loading: boolean = true;
  @State loadingMore: boolean = false;
  @State hasMore: boolean = true;
  @State emptyText: string = '';
  // @State, not a plain field: assigning a refreshed list must re-render the rows'
  // mastered chips.
  @State doneSlugs: string[] = [];
  private source: ListDataSource<WordItem> = new ListDataSource<WordItem>();
  private cursor: number = 0;

  aboutToAppear(): void {
    this.reload();
  }

  /**
   * Fired when progress is written elsewhere — most importantly by the word
   * detail page this list pushes. The "all" tab only draws the mastered chip from
   * doneSlugs, so refreshing that is enough; the filtered tabs list rows by
   * progress and need a full reload.
   */
  onRevisionChanged(): void {
    if (this.tab === ListTabType.ALL) {
      this.refreshDoneSlugs();
    } else {
      this.reload();
    }
  }

  private async refreshDoneSlugs(): Promise<void> {
    try {
      this.doneSlugs = await ProgressRepository.doneSlugsOfBook(this.ownerKey, this.bookSlug);
    } catch (err) {
      Logger.warn(Constants.TAG, `refresh done state failed: ${err}`);
    }
  }

  private async reload(): Promise<void> {
    this.loading = true;
    this.cursor = 0;
    this.hasMore = true;
    this.source.clear();
    try {
      this.doneSlugs = await ProgressRepository.doneSlugsOfBook(this.ownerKey, this.bookSlug);
      await this.loadPage();
    } catch (err) {
      Logger.error(Constants.TAG, `load words failed: ${err}`);
    } finally {
      this.loading = false;
    }
  }

  private async loadPage(): Promise<void> {
    if (this.loadingMore || !this.hasMore) {
      return;
    }
    this.loadingMore = true;
    try {
      const page: WordPage = await WordRepository.wordsOfBook(
        this.ownerKey, this.bookSlug, this.tab, this.cursor,
      );
      this.source.append(page.words);
      const next: number | undefined = page.nextCursor;
      if (next !== undefined) {
        this.cursor = next;
        this.hasMore = true;
      } else {
        this.hasMore = false;
      }
      if (this.tab === ListTabType.DONE && this.source.totalCount() === 0) {
        this.emptyText = '还没有已掌握的单词';
      } else {
        this.emptyText = '暂无单词';
      }
    } catch (err) {
      Logger.error(Constants.TAG, `load page failed: ${err}`);
      this.hasMore = false;
    } finally {
      this.loadingMore = false;
    }
  }

  private async switchTab(tab: ListTabType): Promise<void> {
    if (this.tab === tab) {
      return;
    }
    this.tab = tab;
    await this.reload();
  }

  private isDone(slug: string): boolean {
    return this.doneSlugs.includes(slug);
  }

  private async toggleDone(item: WordItem): Promise<void> {
    try {
      if (this.isDone(item.slug)) {
        await ProgressRepository.unmarkDone(this.ownerKey, item.slug);
      } else {
        await ProgressRepository.markDone(this.ownerKey, item.slug);
      }
      this.doneSlugs = await ProgressRepository.doneSlugsOfBook(this.ownerKey, this.bookSlug);
      AppEvents.bumpRevision();
      if (this.tab !== ListTabType.ALL) {
        await this.reload();
      }
    } catch (err) {
      Logger.error(Constants.TAG, `toggle done failed: ${err}`);
    }
  }

  private openWord(item: WordItem): void {
    const params: WordDetailParams = { wordSlug: item.slug, bookSlug: this.bookSlug };
    this.pathStack.pushPathByName('WordDetailPage', params, false);
  }

  @Builder
  tabChip(label: string, value: ListTabType) {
    Text(label)
      .fontSize(14)
      .fontColor(this.tab === value ? $r('app.color.accent_primary') : $r('app.color.text_secondary'))
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .borderRadius(15)
      .backgroundColor(this.tab === value ? $r('app.color.accent_soft') : Color.Transparent)
      .onClick(() => {
        this.switchTab(value);
      })
  }

  @Builder
  wordRow(item: WordItem) {
    Row({ space: 10 }) {
      Column({ space: 4 }) {
        Text(item.word)
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(item.usPronounce.length > 0 ? item.usPronounce : item.ukPronounce)
          .fontSize(12)
          .fontColor($r('app.color.text_tertiary'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text(this.isDone(item.slug) ? '✓ 已掌握' : '标记掌握')
        .fontSize(12)
        .fontColor(this.isDone(item.slug) ? $r('app.color.success') : $r('app.color.text_secondary'))
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .borderRadius(13)
        .backgroundColor(this.isDone(item.slug) ? $r('app.color.accent_soft') : $r('app.color.page_background'))
        .onClick(() => {
          this.toggleDone(item);
        })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .borderRadius(14)
    .backgroundColor($r('app.color.surface_card'))
    .onClick(() => {
      this.openWord(item);
    })
  }

  build() {
    NavDestination() {
      Column() {
        Row({ space: 6 }) {
          this.tabChip('全部', ListTabType.ALL)
          this.tabChip('已掌握', ListTabType.DONE)
          this.tabChip('未掌握', ListTabType.UNDONE)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 4, bottom: 8 })

        if (this.loading) {
          Column() {
            LoadingProgress().width(44).height(44)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.source.totalCount() === 0) {
          Column() {
            Text(this.emptyText)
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
                this.wordRow(item)
              }
            }, (item: WordItem) => item.slug)
            if (this.loadingMore) {
              ListItem() {
                Row() {
                  LoadingProgress().width(24).height(24)
                }
                .width('100%')
                .height(52)
                .justifyContent(FlexAlign.Center)
              }
            }
          }
          .cachedCount(6)
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 16, right: 16 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .onReachEnd(() => {
            this.loadPage();
          })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.page_background'))
    }
    .title(this.bookName)
  }
}
