import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo, ReadOptions } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { media } from '@kit.MediaKit';
import { textToSpeech } from '@kit.CoreSpeechKit';
import { util } from '@kit.ArkTS';
import { Constants } from '../common/Constants';
import { Logger } from '../common/Logger';
import { PreferencesService } from './PreferencesService';

export enum AccentType {
  US = 0,
  UK = 1,
}

/**
 * Word pronunciation.
 *
 * Offline first: the system Text-to-Speech engine synthesises the word locally,
 * so pronunciation keeps working in flight mode. Only if no offline English
 * voice exists (and the user opted in) do we stream/cache the dictionary MP3.
 */
export class AudioService {
  private static context: common.UIAbilityContext | undefined = undefined;
  private static engine: textToSpeech.TextToSpeechEngine | undefined = undefined;
  private static engineReady: boolean = false;
  private static engineProbed: boolean = false;
  private static persona: number = 0;

  static init(context: common.UIAbilityContext): void {
    AudioService.context = context;
  }

  static isOfflineVoiceAvailable(): boolean {
    return AudioService.engineReady;
  }

  static setPlayingListener(_listener: (playing: boolean) => void): void {
    // Reserved for a richer playback indicator; the UI uses its own timer today.
  }

  private static async ensureEngine(): Promise<boolean> {
    if (AudioService.engineReady) {
      return true;
    }
    if (AudioService.engineProbed) {
      return false;
    }
    AudioService.engineProbed = true;
    try {
      const query: textToSpeech.VoiceQuery = {
        requestId: util.generateRandomUUID(),
        online: 1,
      };
      const voices: textToSpeech.VoiceInfo[] = await textToSpeech.listVoices(query);
      let persona: number = -1;
      for (const voice of voices) {
        const language: string = voice.language.toLowerCase();
        if (language.startsWith('en')) {
          persona = voice.person;
          break;
        }
      }
      if (persona < 0) {
        Logger.warn(Constants.TAG, 'no offline English TTS voice on this device');
        return false;
      }
      const params: textToSpeech.CreateEngineParams = {
        language: 'en-US',
        person: persona,
        online: 1,
      };
      AudioService.engine = await textToSpeech.createEngine(params);
      AudioService.persona = persona;
      AudioService.engineReady = true;
      Logger.info(Constants.TAG, `offline TTS ready (person=${persona})`);
      return true;
    } catch (err) {
      // A BusinessError interpolates as "[object Object]", which says nothing about
      // why the engine is unavailable; log its code and message instead.
      const failure = err as BusinessError;
      Logger.warn(Constants.TAG, `offline TTS unavailable: code=${failure.code} message=${failure.message}`);
      return false;
    }
  }

  /**
   * Pronounces a word. Returns true when something was actually played.
   */
  static async speak(word: string, accent: AccentType): Promise<boolean> {
    const text: string = word.trim();
    if (text.length === 0) {
      return false;
    }
    if (await AudioService.ensureEngine()) {
      try {
        const engine = AudioService.engine;
        if (engine !== undefined) {
          const speakParams: textToSpeech.SpeakParams = { requestId: util.generateRandomUUID() };
          engine.speak(text, speakParams);
          return true;
        }
      } catch (err) {
        const failure = err as BusinessError;
        Logger.warn(Constants.TAG, `TTS speak failed: code=${failure.code} message=${failure.message}`);
      }
    }
    if (!PreferencesService.getBoolean(Constants.KEY_ONLINE_AUDIO, false)) {
      return false;
    }
    return AudioService.playOnline(text, accent);
  }

  static stop(): void {
    const engine = AudioService.engine;
    if (engine !== undefined) {
      try {
        engine.stop();
      } catch (err) {
        // ignore
      }
    }
  }

  private static cachePath(word: string, accent: AccentType): string {
    const context = AudioService.context;
    if (context === undefined) {
      return '';
    }
    const safe: string = word.replace(new RegExp('[^a-zA-Z0-9_-]', 'g'), '_');
    return `${context.cacheDir}/audio/${safe}_${accent === AccentType.UK ? 'uk' : 'us'}.mp3`;
  }

  /** A BusinessError prints as "[object Object]"; its code is the actionable part. */
  private static describe(err: BusinessError): string {
    return err.code === undefined ? err.message : `code=${err.code} message=${err.message}`;
  }

  private static async download(word: string, accent: AccentType, destPath: string): Promise<void> {
    const type: number = accent === AccentType.UK ? 1 : 0;
    const url: string = `${Constants.AUDIO_DICT_BASE}?type=${type}&audio=${encodeURIComponent(word.toLowerCase())}`;
    const client = http.createHttp();
    let fd: number = -1;
    try {
      const response = await client.request(url, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 10000,
        readTimeout: 15000,
      });
      if (response.responseCode !== 200) {
        throw new Error(`audio HTTP ${response.responseCode}`);
      }
      const buffer: ArrayBuffer = response.result as ArrayBuffer;
      fd = fileIo.openSync(
        destPath,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC,
      ).fd;
      fileIo.writeSync(fd, buffer);
    } catch (err) {
      // A bare try/finally is not "handling": the exception still escapes, so the
      // failure needs a catch that says which step went wrong.
      throw new Error(`下载发音失败：${AudioService.describe(err as BusinessError)}`);
    } finally {
      if (fd >= 0) {
        try {
          fileIo.closeSync(fd);
        } catch (err) {
          Logger.warn(Constants.TAG, `close audio cache failed: ${AudioService.describe(err as BusinessError)}`);
        }
      }
      client.destroy();
    }
  }

  /** Creates the player; closes the cache fd if that fails so it cannot leak. */
  private static async openPlayer(fd: number): Promise<media.AVPlayer> {
    try {
      return await media.createAVPlayer();
    } catch (err) {
      try {
        fileIo.closeSync(fd);
      } catch (closeErr) {
        // ignore: the fd is already unusable
      }
      throw new Error(`创建播放器失败：${AudioService.describe(err as BusinessError)}`);
    }
  }

  private static async playFile(path: string): Promise<void> {
    // Only primitives survive the try, because the descriptor and the release path
    // both need them after it.
    let size: number = 0;
    let fd: number = -1;
    try {
      size = fileIo.statSync(path).size;
      fd = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY).fd;
    } catch (err) {
      throw new Error(`打开发音缓存失败：${AudioService.describe(err as BusinessError)}`);
    }

    const player: media.AVPlayer = await AudioService.openPlayer(fd);
    let released: boolean = false;
    const releaseOnce = (): void => {
      if (released) {
        return;
      }
      released = true;
      try {
        player.release();
      } catch (err) {
        // ignore
      }
      try {
        fileIo.closeSync(fd);
      } catch (err) {
        // ignore
      }
    };
    player.on('stateChange', (state: media.AVPlayerState) => {
      if (state === 'initialized') {
        player.prepare();
      } else if (state === 'prepared') {
        player.play();
      } else if (state === 'completed') {
        releaseOnce();
      } else if (state === 'error') {
        releaseOnce();
      }
    });
    const descriptor: media.AVFileDescriptor = { fd: fd, offset: 0, length: size };
    player.fdSrc = descriptor;
  }

  private static async playOnline(word: string, accent: AccentType): Promise<boolean> {
    const destPath: string = AudioService.cachePath(word, accent);
    if (destPath.length === 0) {
      return false;
    }
    try {
      if (!fileIo.accessSync(destPath)) {
        const dir: string = destPath.substring(0, destPath.lastIndexOf('/'));
        if (!fileIo.accessSync(dir)) {
          fileIo.mkdirSync(dir, true);
        }
        await AudioService.download(word, accent, destPath);
      }
      await AudioService.playFile(destPath);
      return true;
    } catch (err) {
      const failure = err as BusinessError;
      Logger.warn(Constants.TAG, `online pronunciation failed: code=${failure.code} message=${failure.message}`);
      return false;
    }
  }

  static shutdown(): void {
    const engine = AudioService.engine;
    if (engine !== undefined) {
      try {
        engine.shutdown();
      } catch (err) {
        // ignore
      }
      AudioService.engine = undefined;
      AudioService.engineReady = false;
      AudioService.engineProbed = false;
    }
  }
}
