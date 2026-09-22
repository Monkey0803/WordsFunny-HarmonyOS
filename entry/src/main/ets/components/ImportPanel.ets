import { uiMaterial } from '@kit.ArkUI';

/**
 * First-launch corpus import screen. Uses the immersive material so it reads as
 * a system surface rather than a plain blank page.
 */
@Component
export struct ImportPanel {
  @Prop message: string = '正在准备离线词库…';
  @Prop percent: number = 0;
  @Prop failed: boolean = false;
  @Prop errorText: string = '';
  onRetry?: () => void;

  private immersive(): uiMaterial.ImmersiveMaterial {
    return new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.REGULAR,
      interactive: true,
      lightEffect: { color: Color.White },
    });
  }

  build() {
    Column({ space: 20 }) {
      Text('WordsFunny')
        .fontSize(30)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))

      Text('离线单词学习')
        .fontSize(15)
        .fontColor($r('app.color.text_secondary'))

      if (this.failed) {
        Text(this.errorText)
          .fontSize(14)
          .fontColor($r('app.color.danger'))
          .textAlign(TextAlign.Center)
          .padding({ left: 24, right: 24 })
        Button('重试')
          .onClick(() => {
            const handler = this.onRetry;
            if (handler !== undefined) {
              handler();
            }
          })
      } else {
        Progress({ value: this.percent, total: 100, type: ProgressType.Linear })
          .width(240)
        Text(this.message)
          .fontSize(14)
          .fontColor($r('app.color.text_secondary'))
        Text(`${Math.round(this.percent)}%`)
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.page_background'))
    .systemMaterial(this.immersive())
  }
}
