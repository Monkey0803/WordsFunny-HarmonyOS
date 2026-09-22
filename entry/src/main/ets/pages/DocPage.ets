import { Doc, DocKind, DocSection, Documents } from '../common/Documents';

/**
 * Renders one legal document (privacy policy or user agreement) pushed onto the
 * main navigation stack. The content comes from Documents.ets.
 */
@Component
export struct DocPage {
  @Prop docKind: string = DocKind.PRIVACY as string;
  @State doc: Doc = new Doc();

  aboutToAppear(): void {
    this.doc = Documents.get(this.docKind);
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 14 }) {
          Text(this.doc.lead)
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
            .lineHeight(21)
            .width('100%')

          Text(`更新日期：${this.doc.updatedAt}`)
            .fontSize(12)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')

          ForEach(this.doc.sections, (section: DocSection) => {
            Column({ space: 8 }) {
              Text(section.heading)
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
                .width('100%')

              ForEach(section.paragraphs, (para: string, index: number) => {
                Text(para)
                  .fontSize(13)
                  .fontColor($r('app.color.text_secondary'))
                  .lineHeight(22)
                  .width('100%')
              }, (para: string, index: number) => `${section.heading}-${index}`)
            }
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .backgroundColor($r('app.color.surface_card'))
            .alignItems(HorizontalAlign.Start)
          }, (section: DocSection) => section.heading)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 32 })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.page_background'))
      .scrollBar(BarState.Off)
    }
    .title(this.doc.title)
  }
}
