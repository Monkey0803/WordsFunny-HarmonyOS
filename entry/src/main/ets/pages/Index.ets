import { common } from '@kit.AbilityKit';
import { uiMaterial } from '@kit.ArkUI';
import { Constants } from '../common/Constants';
import { Logger } from '../common/Logger';
import { ImportPanel } from '../components/ImportPanel';
import { DatabaseManager, ImportStage } from '../db/DatabaseManager';
import { PreferencesService } from '../service/PreferencesService';
import { AudioService } from '../service/AudioService';
import { MainShell } from './MainShell';

enum BootPhase {
  LOADING = 0,
  IMPORTING = 1,
  READY = 2,
  FAILED = 3,
}

@Entry
@Component
struct Index {
  @StorageLink('ownerKey') ownerKey: string = Constants.OWNER_LOCAL;
  @StorageLink('ownerName') ownerName: string = '';
  @StorageLink('dataRevision') dataRevision: number = 0;
  @StorageLink('syncState') syncState: string = 'idle';
  @StorageLink('syncMessage') syncMessage: string = '尚未同步';
  @State phase: BootPhase = BootPhase.LOADING;
  @State stageText: string = '正在准备离线词库…';
  @State percent: number = 0;
  @State errorText: string = '';

  aboutToAppear(): void {
    this.boot();
  }

  private hostContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private async boot(): Promise<void> {
    this.phase = BootPhase.IMPORTING;
    this.errorText = '';
    try {
      const context: common.UIAbilityContext = this.hostContext();
      await DatabaseManager.init(context, (stage: ImportStage, percent: number, message: string) => {
        this.stageText = message;
        this.percent = percent;
      });
      PreferencesService.init(context);
      AudioService.init(context);
      const storedOwner: string = PreferencesService.getString(Constants.KEY_OWNER, Constants.OWNER_LOCAL);
      const storedName: string = PreferencesService.getString(Constants.KEY_OWNER_NAME, '');
      AppStorage.setOrCreate<string>('ownerKey', storedOwner);
      AppStorage.setOrCreate<string>('ownerName', storedName);
      this.phase = BootPhase.READY;
      Logger.info(Constants.TAG, `boot ready (owner=${storedOwner})`);
    } catch (err) {
      this.errorText = `${err}`;
      this.phase = BootPhase.FAILED;
      Logger.error(Constants.TAG, `boot failed: ${this.errorText}`);
    }
  }

  private backgroundMaterial(): uiMaterial.ImmersiveMaterial {
    return new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.REGULAR,
      interactive: false,
    });
  }

  build() {
    Stack() {
      if (this.phase === BootPhase.READY) {
        MainShell()
      } else {
        Column() {
          ImportPanel({
            message: this.stageText,
            percent: this.percent,
            failed: this.phase === BootPhase.FAILED,
            errorText: this.errorText,
            onRetry: () => {
              this.boot();
            },
          })
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
    .systemMaterial(this.backgroundMaterial())
  }
}
