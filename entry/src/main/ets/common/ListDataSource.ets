/**
 * Minimal LazyForEach data source.
 *
 * `replaceAll` reloads the list, which is cheap enough for the page sizes this
 * app accumulates (20 rows per page) and keeps incremental-update bookkeeping
 * out of the UI code.
 */
export class ListDataSource<T> implements IDataSource {
  private items: T[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): T {
    return this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const index: number = this.listeners.indexOf(listener);
    if (index >= 0) {
      this.listeners.splice(index, 1);
    }
  }

  replaceAll(items: T[]): void {
    this.items = items;
    this.notifyReload();
  }

  append(items: T[]): void {
    for (let i = 0; i < items.length; i += 1) {
      this.items.push(items[i]);
    }
    this.notifyReload();
  }

  getItems(): T[] {
    return this.items;
  }

  clear(): void {
    this.items = [];
    this.notifyReload();
  }

  private notifyReload(): void {
    for (let i = 0; i < this.listeners.length; i += 1) {
      this.listeners[i].onDataReloaded();
    }
  }
}
