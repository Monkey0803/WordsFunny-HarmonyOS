import { AppEvents } from '../common/AppEvents';
import { Constants } from '../common/Constants';
import { Logger } from '../common/Logger';
import { AccentType, AudioService } from '../service/AudioService';
import { ProgressRepository } from '../repository/ProgressRepository';
import { WordRepository } from '../repository/WordRepository';
import {
  CognateItem,
  PhraseItem,
  SentenceItem,
  SynonymItem,
  TranslationItem,
  WordDetail,
} from '../model/Types';

@Component
export struct WordDetailPage {
  @Prop wordSlug: string = '';
  @Prop bookSlug: string = '';
  @StorageLink('ownerKey') ownerKey: string = Constants.OWNER_LOCAL;
  @State wordText: string = '';
  @State usPronounce: string = '';
  @State ukPronounce: string = '';
  @State remember: string = '';
  @State translations: TranslationItem[] = [];
  @State phrases: PhraseItem[] = [];
  @State sentences: SentenceItem[] = [];
  @State synonyms: SynonymItem[] = [];
  @State cognates: CognateItem[] = [];
  @State isDone: boolean = false;
  @State loading: boolean = true;

  aboutToAppear(): void {
    this.load();
  }

  private async load(): Promise<void> {
    try {
      const detail: WordDetail | undefined = await WordRepository.wordDetail(this.wordSlug);
      if (detail !== undefined) {
        this.wordText = detail.word.word;
        this.usPronounce = detail.word.usPronounce;
        this.ukPronounce = detail.word.ukPronounce;
        this.remember = detail.word.remember;
        this.translations = detail.translations;
        this.phrases = detail.phrases;
        this.sentences = detail.sentences;
        this.synonyms = detail.synonyms;
        this.cognates = detail.cognates;
      }
      this.isDone = await ProgressRepository.isDone(this.ownerKey, this.wordSlug);
    } catch (err) {
      Logger.error(Constants.TAG, `load word detail failed: ${err}`);
    } finally {
      this.loading = false;
    }
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
  }

  private async play(accent: AccentType): Promise<void> {
    const played: boolean = await AudioService.speak(this.wordText, accent);
    if (!played) {
      this.toast('离线发音不可用，可在设置中开启在线发音');
    }
  }

  private async toggleDone(): Promise<void> {
    try {
      if (this.isDone) {
        await ProgressRepository.unmarkDone(this.ownerKey, this.wordSlug);
        this.isDone = false;
      } else {
        await ProgressRepository.markDone(this.ownerKey, this.wordSlug);
        this.isDone = true;
      }
      AppEvents.bumpRevision();
    } catch (err) {
      Logger.error(Constants.TAG, `toggle done failed: ${err}`);
    }
  }

  @Builder
  sectionTitle(title: string) {
    Text(title)
      .fontSize(15)
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.text_secondary'))
      .width('100%')
      .margin({ top: 18, bottom: 8 })
  }

  @Builder
  emptyHint(label: string) {
    Text(label)
      .fontSize(13)
      .fontColor($r('app.color.text_tertiary'))
      .width('100%')
  }

  @Builder
  rowCard(primary: string, secondary: string) {
    Column({ space: 4 }) {
      Text(primary)
        .fontSize(15)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      if (secondary.length > 0) {
        Text(secondary)
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
      }
    }
    .width('100%')
    .padding(12)
    .borderRadius(12)
    .backgroundColor($r('app.color.surface_card'))
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    NavDestination() {
      if (this.loading) {
        Column() {
          LoadingProgress().width(44).height(44)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor($r('app.color.page_background'))
      } else {
        Scroll() {
          Column() {
            Text(this.wordText)
              .fontSize(32)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
              .width('100%')

            Row({ space: 8 }) {
              Text(`美 ${this.usPronounce}`)
                .fontSize(14)
                .fontColor($r('app.color.text_secondary'))
                .onClick(() => {
                  this.play(AccentType.US);
                })
              Text(`英 ${this.ukPronounce}`)
                .fontSize(14)
                .fontColor($r('app.color.text_secondary'))
                .onClick(() => {
                  this.play(AccentType.UK);
                })
            }
            .width('100%')
            .margin({ top: 6 })

            Row({ space: 10 }) {
              Text('▶ 美音')
                .fontSize(13)
                .fontColor($r('app.color.accent_primary'))
                .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                .borderRadius(16)
                .backgroundColor($r('app.color.accent_soft'))
                .onClick(() => {
                  this.play(AccentType.US);
                })
              Text('▶ 英音')
                .fontSize(13)
                .fontColor($r('app.color.accent_primary'))
                .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                .borderRadius(16)
                .backgroundColor($r('app.color.accent_soft'))
                .onClick(() => {
                  this.play(AccentType.UK);
                })
              Blank()
              Text(this.isDone ? '✓ 已掌握' : '标记掌握')
                .fontSize(13)
                .fontColor(this.isDone ? $r('app.color.success') : $r('app.color.text_secondary'))
                .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                .borderRadius(16)
                .backgroundColor($r('app.color.surface_card'))
                .onClick(() => {
                  this.toggleDone();
                })
            }
            .width('100%')
            .margin({ top: 12 })

            if (this.remember.length > 0) {
              this.sectionTitle('记忆提示')
              this.rowCard(this.remember, '')
            }

            this.sectionTitle('释义')
            if (this.translations.length === 0) {
              this.emptyHint('暂无释义')
            } else {
              ForEach(this.translations, (item: TranslationItem) => {
                Column({ space: 4 }) {
                  Text(item.pos.length > 0 ? `【${item.pos}】${item.transCn}` : item.transCn)
                    .fontSize(15)
                    .fontColor($r('app.color.text_primary'))
                    .width('100%')
                  if (item.transEn.length > 0) {
                    Text(item.transEn)
                      .fontSize(13)
                      .fontColor($r('app.color.text_secondary'))
                      .width('100%')
                  }
                }
                .width('100%')
                .padding(12)
                .borderRadius(12)
                .backgroundColor($r('app.color.surface_card'))
                .alignItems(HorizontalAlign.Start)
                .margin({ bottom: 8 })
              }, (item: TranslationItem, index: number) => `${index}-${item.transCn}`)
            }

            this.sectionTitle('短语')
            if (this.phrases.length === 0) {
              this.emptyHint('暂无短语')
            } else {
              ForEach(this.phrases, (item: PhraseItem) => {
                this.rowCard(item.content, item.transCn)
              }, (item: PhraseItem, index: number) => `${index}-${item.content}`)
            }

            this.sectionTitle('例句')
            if (this.sentences.length === 0) {
              this.emptyHint('暂无例句')
            } else {
              ForEach(this.sentences, (item: SentenceItem) => {
                this.rowCard(item.content, item.transCn)
              }, (item: SentenceItem, index: number) => `${index}-${item.content}`)
            }

            this.sectionTitle('同义词')
            if (this.synonyms.length === 0) {
              this.emptyHint('暂无同义词')
            } else {
              ForEach(this.synonyms, (item: SynonymItem) => {
                this.rowCard(`${item.content}  ${item.pos}`, item.transCn)
              }, (item: SynonymItem, index: number) => `${index}-${item.content}`)
            }

            this.sectionTitle('同根词')
            if (this.cognates.length === 0) {
              this.emptyHint('暂无同根词')
            } else {
              ForEach(this.cognates, (item: CognateItem) => {
                this.rowCard(`${item.content}  ${item.pos}`, item.transCn)
              }, (item: CognateItem, index: number) => `${index}-${item.content}`)
            }

            Blank().height(32)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 8 })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.page_background'))
        .edgeEffect(EdgeEffect.Spring)
        .scrollBar(BarState.Off)
      }
    }
    .title(this.wordText)
  }
}
