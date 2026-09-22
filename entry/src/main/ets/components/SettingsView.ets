import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { Constants } from '../common/Constants';
import { DocKind } from '../common/Documents';
import { Logger } from '../common/Logger';
import { DocParams } from '../common/NavParams';
import { ThemeMode } from '../model/Types';
import { DatabaseManager, ImportMeta } from '../db/DatabaseManager';
import { PreferencesService } from '../service/PreferencesService';

@Component
export struct SettingsView {
  pathStack: NavPathStack = new NavPathStack();
  @State themeMode: string = ThemeMode.SYSTEM as string;
  @State onlineAudio: boolean = false;
  @State dataVersion: string = '-';
  @State corpusInfo: string = '-';
  @State confirmReset: boolean = false;

  aboutToAppear(): void {
    this.themeMode = PreferencesService.getString(Constants.KEY_THEME, ThemeMode.SYSTEM as string);
    this.onlineAudio = PreferencesService.getBoolean(Constants.KEY_ONLINE_AUDIO, false);
    this.loadCorpusInfo();
  }

  private loadCorpusInfo(): void {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const bytes: Uint8Array = context.resourceManager.getRawFileContentSync(Constants.RAW_META);
      const text: string = util.TextDecoder.create('utf-8').decodeToString(bytes);
      const meta = JSON.parse(text) as ImportMeta;
      this.dataVersion = meta.dataVersion;
      this.corpusInfo = `${meta.books} 本词书 · ${meta.words} 个单词`;
    } catch (err) {
      Logger.warn(Constants.TAG, `read meta failed: ${err}`);
    }
  }

  private applyTheme(mode: ThemeMode): void {
    this.themeMode = mode as string;
    PreferencesService.putString(Constants.KEY_THEME, mode as string);
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const application = context.getApplicationContext();
      if (mode === ThemeMode.DARK) {
        application.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      } else if (mode === ThemeMode.LIGHT) {
        application.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      } else {
        application.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
      }
    } catch (err) {
      Logger.warn(Constants.TAG, `apply theme failed: ${err}`);
    }
  }

  private async resetCorpus(): Promise<void> {
    if (!this.confirmReset) {
      this.confirmReset = true;
      this.getUIContext().getPromptAction().showToast({
        message: '再次点击即清除本地词库并重新导入',
        duration: 2500,
      });
      return;
    }
    this.confirmReset = false;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await DatabaseManager.resetImport(context);
      this.getUIContext().getPromptAction().showToast({
        message: '词库已清除，请重新启动应用以重新导入',
        duration: 2500,
      });
    } catch (err) {
      Logger.error(Constants.TAG, `reset corpus failed: ${err}`);
    }
  }

  @Builder
  themeChip(label: string, mode: ThemeMode) {
    Text(label)
      .fontSize(14)
      .fontColor(this.themeMode === mode as string
        ? $r('app.color.accent_primary')
        : $r('app.color.text_secondary'))
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .borderRadius(16)
      .backgroundColor(this.themeMode === mode as string
        ? $r('app.color.accent_soft')
        : $r('app.color.page_background'))
      .onClick(() => {
        this.applyTheme(mode);
      })
  }

  private openDoc(kind: DocKind): void {
    const params: DocParams = { docKind: kind as string };
    this.pathStack.pushPathByName('DocPage', params, false);
  }

  @Builder
  linkRow(label: string, kind: DocKind) {
    Row() {
      Text(label)
        .fontSize(14)
        .fontColor($r('app.color.text_primary'))
      Blank()
      Text('查看')
        .fontSize(14)
        .fontColor($r('app.color.text_tertiary'))
    }
    .width('100%')
    .padding({ top: 12, bottom: 12 })
    .onClick(() => {
      this.openDoc(kind);
    })
  }

  @Builder
  infoRow(label: string, value: string) {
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
        Text('设置')
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .width('100%')

        Column({ space: 12 }) {
          Text('外观')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          Row({ space: 10 }) {
            this.themeChip('跟随系统', ThemeMode.SYSTEM)
            this.themeChip('浅色', ThemeMode.LIGHT)
            this.themeChip('深色', ThemeMode.DARK)
          }
          .width('100%')
        }
        .width('100%')
        .padding(16)
        .borderRadius(16)
        .backgroundColor($r('app.color.surface_card'))
        .alignItems(HorizontalAlign.Start)

        Column({ space: 6 }) {
          Row() {
            Text('在线真人发音')
              .fontSize(15)
              .fontColor($r('app.color.text_primary'))
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.onlineAudio })
              .onChange((isOn: boolean) => {
                this.onlineAudio = isOn;
                PreferencesService.putBoolean(Constants.KEY_ONLINE_AUDIO, isOn);
              })
          }
          .width('100%')
          Text('关闭时仅使用系统离线发音，完全无需联网')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
        }
        .width('100%')
        .padding(16)
        .borderRadius(16)
        .backgroundColor($r('app.color.surface_card'))
        .alignItems(HorizontalAlign.Start)

        Column() {
          Text('离线词库')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
            .margin({ bottom: 4 })
          this.infoRow('数据版本', this.dataVersion)
          Divider().color($r('app.color.divider_line'))
          this.infoRow('内容规模', this.corpusInfo)
          Divider().color($r('app.color.divider_line'))
          Row() {
            Text(this.confirmReset ? '再次点击确认清除' : '清除并重新导入词库')
              .fontSize(14)
              .fontColor($r('app.color.danger'))
              .onClick(() => {
                this.resetCorpus();
              })
            Blank()
          }
          .width('100%')
          .padding({ top: 10, bottom: 10 })
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .borderRadius(16)
        .backgroundColor($r('app.color.surface_card'))
        .alignItems(HorizontalAlign.Start)

        Column({ space: 8 }) {
          Text('关于')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          Text('WordsFunny 单词（鸿蒙离线版）')
            .fontSize(13)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          Text('内容基于开源项目 SteveSuv/remix-words-funny（MIT），词库数据上游为 RealKai42/qwerty-learner（MIT）。本应用为其鸿蒙平台的离线衍生实现，学习进度与收藏保存在本机，并可通过华为账号同步。')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
        }
        .width('100%')
        .padding(16)
        .borderRadius(16)
        .backgroundColor($r('app.color.surface_card'))
        .alignItems(HorizontalAlign.Start)

        Column() {
          Text('法律条款')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
            .margin({ bottom: 4 })
          this.linkRow('隐私政策', DocKind.PRIVACY)
          Divider().color($r('app.color.divider_line'))
          this.linkRow('用户协议', DocKind.TERMS)
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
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
