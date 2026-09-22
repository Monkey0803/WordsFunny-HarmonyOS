import { common } from '@kit.AbilityKit';
import { uiMaterial } from '@kit.ArkUI';
import { Constants } from '../common/Constants';
import { Logger } from '../common/Logger';
import { DatabaseManager, ImportStage } from '../db/DatabaseManager';
import { PreferencesService } from '../service/PreferencesService';
import { AudioService } from '../service/AudioService';
import { ShelfService } from '../service/ShelfService';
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
      // Read the import marker before `init` overwrites it: it is the only signal that
      // tells a genuinely fresh install from an upgrade with a shelf of its own.
      PreferencesService.init(context);
      const hadCorpus: boolean = PreferencesService.getString(Constants.KEY_DATA_VERSION, '').length > 0;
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
      await ShelfService.seedIfFirstRun(storedOwner, !hadCorpus);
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

  /** The import screen should read as a system surface, so it gets its own material. */
  private panelMaterial(): uiMaterial.ImmersiveMaterial {
    return new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.REGULAR,
      interactive: true,
      lightEffect: { color: Color.White },
    });
  }

  /**
   * First-launch corpus import screen. A @Builder rather than a component: it is a
   * pure UI fragment driven by this page's state, with no state or lifecycle of its
   * own, and ArkUI treats custom components as heavier.
   */
  @Builder
  importPanel() {
    Column({ space: 20 }) {
      Text('WordsFunny')
        .fontSize(30)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))

      Text('离线单词学习')
        .fontSize(15)
        .fontColor($r('app.color.text_secondary'))

      if (this.phase === BootPhase.FAILED) {
        Text(this.errorText)
          .fontSize(14)
          .fontColor($r('app.color.danger'))
          .textAlign(TextAlign.Center)
          .padding({ left: 24, right: 24 })
        Button('重试')
          .onClick(() => {
            this.boot();
          })
      } else {
        Progress({ value: this.percent, total: 100, type: ProgressType.Linear })
          .width(240)
        Text(this.stageText)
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
    .systemMaterial(this.panelMaterial())
  }

  build() {
    Stack() {
      if (this.phase === BootPhase.READY) {
        MainShell()
      } else {
        this.importPanel()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
    .systemMaterial(this.backgroundMaterial())
  }
}
