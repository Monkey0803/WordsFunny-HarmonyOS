import { BusinessError } from '@kit.BasicServicesKit';
import { AppEvents } from '../common/AppEvents';
import { Constants } from '../common/Constants';
import { Logger } from '../common/Logger';
import { AccountProfile, AccountService } from '../service/AccountService';
import { PreferencesService } from '../service/PreferencesService';
import { ProgressRepository } from '../repository/ProgressRepository';
import { SyncResult, SyncService, SyncState } from '../service/SyncService';

/**
 * "我的" tab: Huawei account identity, cloud sync status and manual sync.
 *
 * NOTE (release checklist): Huawei requires the official
 * `LoginWithHuaweiIDButton` component to host the privacy-agreement UI before
 * shipping to AppGallery. This screen currently drives the same Account Kit
 * authorization API from a normal button.
 */
@Component
export struct ProfileView {
  @StorageLink('ownerKey') ownerKey: string = Constants.OWNER_LOCAL;
  @StorageLink('ownerName') ownerName: string = '';
  @StorageLink('syncState') syncState: string = SyncState.IDLE;
  @StorageLink('syncMessage') syncMessage: string = '尚未同步';
  @StorageLink('dataRevision') @Watch('onRevisionChanged') revision: number = 0;
  @State busy: boolean = false;
  @State pending: number = 0;
  @State doneTotal: number = 0;

  aboutToAppear(): void {
    this.refreshStats();
  }

  onRevisionChanged(): void {
    this.refreshStats();
  }

  private async refreshStats(): Promise<void> {
    try {
      this.pending = await ProgressRepository.pendingCount(this.ownerKey);
      this.doneTotal = await ProgressRepository.totalDone(this.ownerKey);
    } catch (err) {
      Logger.warn(Constants.TAG, `profile stats failed: ${err}`);
    }
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message, duration: 2200 });
  }

  private async signIn(): Promise<void> {
    this.busy = true;
    try {
      const profile: AccountProfile = await AccountService.signIn();
      AccountService.persistProfile(this.getUIContext().getHostContext() as object, profile);
      AppEvents.setOwner(profile.unionId, profile.nickName);
      this.toast(profile.nickName.length > 0 ? `已登录：${profile.nickName}` : '华为账号登录成功');
      await this.syncNow();
    } catch (err) {
      const failure = err as BusinessError;
      const message: string = failure.code !== undefined
        ? AccountService.describeError(failure.code)
        : '华为账号登录失败，请稍后重试';
      Logger.error(Constants.TAG, `sign in failed: ${message}`);
      this.toast(message);
    } finally {
      this.busy = false;
    }
  }

  private async signOut(): Promise<void> {
    await AccountService.signOut();
    AppEvents.setOwner(Constants.OWNER_LOCAL, '');
    AppStorage.setOrCreate<string>('syncState', SyncState.IDLE as string);
    AppStorage.setOrCreate<string>('syncMessage', '已退出登录，本机进度仍保留');
    this.toast('已退出登录');
  }

  private async syncNow(): Promise<void> {
    this.busy = true;
    AppStorage.setOrCreate<string>('syncState', SyncState.SYNCING as string);
    AppStorage.setOrCreate<string>('syncMessage', '正在同步…');
    try {
      const result: SyncResult = await SyncService.sync(this.ownerKey);
      this.toast(result.message);
      await this.refreshStats();
    } catch (err) {
      Logger.error(Constants.TAG, `sync failed: ${err}`);
    } finally {
      this.busy = false;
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

        Column({ space: 10 }) {
          Row({ space: 12 }) {
            Text(this.ownerKey === Constants.OWNER_LOCAL ? '未' : this.ownerName.substring(0, 1))
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor(Color.White)
              .width(56)
              .height(56)
              .borderRadius(28)
              .textAlign(TextAlign.Center)
              .backgroundColor($r('app.color.accent_primary'))

            Column({ space: 4 }) {
              Text(this.ownerKey === Constants.OWNER_LOCAL ? '未登录华为账号' : this.ownerName)
                .fontSize(17)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
              Text(this.ownerKey === Constants.OWNER_LOCAL
                ? '登录后可跨设备同步学习进度'
                : '学习进度将通过华为账号同步')
                .fontSize(12)
                .fontColor($r('app.color.text_secondary'))
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')

          if (this.ownerKey === Constants.OWNER_LOCAL) {
            Button('华为账号登录')
              .width('100%')
              .enabled(!this.busy)
              .onClick(() => {
                this.signIn();
              })
          } else {
            Row({ space: 10 }) {
              Button('立即同步')
                .layoutWeight(1)
                .enabled(!this.busy)
                .onClick(() => {
                  this.syncNow();
                })
              Button('退出登录')
                .layoutWeight(1)
                .backgroundColor($r('app.color.surface_card'))
                .fontColor($r('app.color.danger'))
                .enabled(!this.busy)
                .onClick(() => {
                  this.signOut();
                })
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding(16)
        .borderRadius(16)
        .backgroundColor($r('app.color.surface_card'))

        Column() {
          this.statRow('已掌握单词', `${this.doneTotal}`)
          Divider().color($r('app.color.divider_line'))
          this.statRow('待同步变更', `${this.pending}`)
          Divider().color($r('app.color.divider_line'))
          this.statRow('同步状态', this.syncState)
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .borderRadius(16)
        .backgroundColor($r('app.color.surface_card'))

        Text(this.syncMessage)
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ left: 4 })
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
