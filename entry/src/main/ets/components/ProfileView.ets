import { Constants } from '../common/Constants';
import { Logger } from '../common/Logger';
import { ProgressRepository } from '../repository/ProgressRepository';

/**
 * "我的" tab: local learning data.
 *
 * This release is offline-only — no account, no cloud sync — so the screen reports
 * what is stored on this device. AccountService / SyncService / CredentialStore and
 * the AGC schema are still in the tree but unreferenced; wiring them back in is a
 * later release's job. If that happens, restore the login entry point here and the
 * account sections of the privacy policy together, so the policy keeps matching
 * what the app actually collects.
 */
@Component
export struct ProfileView {
  @StorageLink('ownerKey') ownerKey: string = Constants.OWNER_LOCAL;
  @StorageLink('dataRevision') @Watch('onRevisionChanged') revision: number = 0;
  @State doneTotal: number = 0;
  @State starredTotal: number = 0;

  aboutToAppear(): void {
    this.refreshStats();
  }

  onRevisionChanged(): void {
    this.refreshStats();
  }

  private async refreshStats(): Promise<void> {
    try {
      this.doneTotal = await ProgressRepository.totalDone(this.ownerKey);
      this.starredTotal = (await ProgressRepository.starredSlugs(this.ownerKey)).length;
    } catch (err) {
      Logger.warn(Constants.TAG, `profile stats failed: ${err}`);
    }
  }

  @Builder
  statRow(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(14)
        .fontColor($r('app.color.text_secondary'))
      Blank()
      Text(value)
        .fontSize(14)
        .fontColor($r('app.color.text_primary'))
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        Text('我的')
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .width('100%')

        Column() {
          Text('本机学习数据')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
            .margin({ bottom: 4 })
          this.statRow('已掌握单词', `${this.doneTotal}`)
          Divider().color($r('app.color.divider_line'))
          this.statRow('收藏词书', `${this.starredTotal}`)
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .borderRadius(16)
        .backgroundColor($r('app.color.surface_card'))

        Column({ space: 8 }) {
          Text('关于数据')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          Text('本版本完全离线使用：词库随安装包内置，学习进度与收藏只保存在本机，不上传任何服务器，也不需要登录。')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .lineHeight(20)
            .width('100%')
          Text('卸载应用或在系统设置中清除应用数据，会一并删除这些记录。')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .lineHeight(20)
            .width('100%')
        }
        .width('100%')
        .padding(16)
        .borderRadius(16)
        .backgroundColor($r('app.color.surface_card'))
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 24 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
    .scrollBar(BarState.Off)
  }
}
