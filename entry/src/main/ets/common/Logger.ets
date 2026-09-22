import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x5753;

/**
 * Thin hilog wrapper so every module logs through one place.
 */
export class Logger {
  static info(tag: string, message: string): void {
    hilog.info(DOMAIN, tag, '%{public}s', message);
  }

  static warn(tag: string, message: string): void {
    hilog.warn(DOMAIN, tag, '%{public}s', message);
  }

  static error(tag: string, message: string): void {
    hilog.error(DOMAIN, tag, '%{public}s', message);
  }
}
