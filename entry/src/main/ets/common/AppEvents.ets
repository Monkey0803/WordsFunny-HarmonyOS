/**
 * Cross-component reactive signals stored in AppStorage.
 */
export class AppEvents {
  static readonly KEY_OWNER: string = 'ownerKey';
  static readonly KEY_OWNER_NAME: string = 'ownerName';
  static readonly KEY_REVISION: string = 'dataRevision';
  static readonly KEY_SYNC_STATE: string = 'syncState';

  static bumpRevision(): void {
    const current: number = AppStorage.get<number>(AppEvents.KEY_REVISION) ?? 0;
    AppStorage.setOrCreate<number>(AppEvents.KEY_REVISION, current + 1);
  }

  static setOwner(ownerKey: string, ownerName: string): void {
    AppStorage.setOrCreate<string>(AppEvents.KEY_OWNER, ownerKey);
    AppStorage.setOrCreate<string>(AppEvents.KEY_OWNER_NAME, ownerName);
    AppEvents.bumpRevision();
  }
}
