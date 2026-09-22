import { loginComponentManager, LoginWithHuaweiIDButton } from '@kit.AccountKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppEvents } from '../common/AppEvents';
import { Constants } from '../common/Constants';
import { DocKind } from '../common/Documents';
import { Logger } from '../common/Logger';
import { DocParams } from '../common/NavParams';
import { AccountProfile, AccountService } from '../service/AccountService';
import { ProgressRepository } from '../repository/ProgressRepository';
import { SyncResult, SyncService, SyncState } from '../service/SyncService';

/**
 * "我的" tab: Huawei account identity, cloud sync status and manual sync.
 *
 * The sign-in entry point is the official `LoginWithHuaweiIDButton` component, so
 * the privacy-agreement UI is hosted by Account Kit as AppGallery requires. That
 * component cannot request the `profile` scope, so the nickname and avatar are
 * fetched afterwards on a best-effort basis and the screen falls back to a local
 * display name when the user declines.
 */
@Component
export struct ProfileView {
  pathStack: NavPathStack = new NavPathStack();
  @StorageLink('ownerKey') ownerKey: string = Constants.OWNER_LOCAL;
  @StorageLink('ownerName') ownerName: string = '';
  @StorageLink('syncState') syncState: string = SyncState.IDLE;
  @StorageLink('syncMessage') syncMessage: string = '尚未同步';
  @StorageLink('dataRevision') @Watch('onRevisionChanged') revision: number = 0;
  @State busy: boolean = false;
  @State pending: number = 0;
  @State doneTotal: number = 0;

  private loginParams: loginComponentManager.LoginWithHuaweiIDButtonParams = {
    style: loginComponentManager.Style.BUTTON_RED,
    borderRadius: 20,
    loginType: loginComponentManager.LoginType.ID,
    textAndIconStyle: true,
  };
  private loginController: loginComponentManager.LoginWithHuaweiIDButtonController =
    new loginComponentManager.LoginWithHuaweiIDButtonController();

  aboutToAppear(): void {
    this.refreshStats();
    // NOT_ACCEPTED lets Account Kit host the agreement dialog on first tap,
    // which is the compliance requirement for the sign-in entry point.
    this.loginController
      .setAgreementStatus(loginComponentManager.AgreementStatus.NOT_ACCEPTED)
      .onClickLoginWithHuaweiIDButton((err: BusinessError, data: loginComponentManager.HuaweiIDCredential) => {
        if (err) {
          const message: string = err.code !== undefined
            ? AccountService.describeError(err.code)
            : '华为账号登录失败，请稍后重试';
          // Log the raw code: the user-facing text intentionally hides it, but the
          // code is what says whether AGC config, the account, or the network is at fault.
          Logger.error(Constants.TAG, `sign in failed (code=${err.code}): ${message}`);
          this.toast(message);
          return;
        }
        this.completeSignIn(data);
      });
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

  private openDoc(kind: DocKind): void {
    const params: DocParams = { docKind: kind as string };
    this.pathStack.pushPathByName('DocPage', params, false);
  }

  private avatarChar(): string {
    if (this.ownerKey === Constants.OWNER_LOCAL) {
      return '未';
    }
    return this.ownerName.length > 0 ? this.ownerName.substring(0, 1) : '华';
  }

  private applyProfile(profile: AccountProfile): void {
    AccountService.persistProfile(this.getUIContext().getHostContext() as object, profile);
    AppEvents.setOwner(profile.unionId, AccountService.displayName(profile));
  }

  /**
   * Runs after the official button has returned a credential: sign in with what
   * the button provides, then enrich the profile without blocking the sign-in.
   */
  private async completeSignIn(credential: loginComponentManager.HuaweiIDCredential): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const idToken: string = credential.idToken ?? '';
      const base: AccountProfile = await AccountService.signInWithCredential(
        credential.unionID, credential.openID, idToken,
      );
      this.applyProfile(base);
      this.toast('华为账号登录成功');

      const enriched: AccountProfile = await AccountService.enrichProfile(base);
      this.applyProfile(enriched);
      await this.syncNow();
    } catch (err) {
      Logger.error(Constants.TAG, `sign in failed: ${err}`);
      this.toast('华为账号登录失败，请稍后重试');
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

  /** Compliance notice that sits under the official sign-in button. */
  @Builder
  agreementNotice() {
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center, alignItems: ItemAlign.Center }) {
      Text('登录即表示你已阅读并同意')
        .fontSize(11)
        .fontColor($r('app.color.text_tertiary'))
      Text('《用户协议》')
        .fontSize(11)
        .fontColor($r('app.color.accent_primary'))
        .onClick(() => {
          this.openDoc(DocKind.TERMS);
        })
      Text('与')
        .fontSize(11)
        .fontColor($r('app.color.text_tertiary'))
      Text('《隐私政策》')
        .fontSize(11)
        .fontColor($r('app.color.accent_primary'))
        .onClick(() => {
          this.openDoc(DocKind.PRIVACY);
        })
    }
    .width('100%')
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
            Text(this.avatarChar())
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
            Column({ space: 8 }) {
              Row() {
                LoginWithHuaweiIDButton({ params: this.loginParams, controller: this.loginController })
              }
              .width('100%')
              .height(44)

              this.agreementNotice()
            }
            .width('100%')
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
