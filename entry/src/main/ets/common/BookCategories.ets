/**
 * Book browse buckets for 我的词书 / 词书库.
 *
 * The corpus has no category column: the upstream loader only ships
 * id/slug/name/cover/wordsCount, and the shipped Book table carries the same five.
 * The bucket is therefore derived from the slug prefix, which is stable per series
 * (dataset.mjs builds its catalog from these very slugs). If upstream ever exposes a
 * category, only `keyOf` has to change.
 */

export interface BookCategory {
  key: string;
  label: string;
}

interface CategoryRule {
  key: string;
  label: string;
  prefixes: string[];
}

/** Not a filter bucket of its own: the chip that clears the filter. */
const ALL_KEY: string = 'all';
/** Fallback for a series no rule covers. */
const OTHER_KEY: string = 'other';

export class BookCategories {
  static readonly ALL: string = ALL_KEY;
  static readonly OTHER: string = OTHER_KEY;

  /**
   * The prefixes do not overlap, so order is readability only. `startsWith` rather than
   * a regex: exact and unambiguous under ArkTS's strict mode.
   */
  private static readonly RULES: CategoryRule[] = [
    { key: 'primary', label: '小学', prefixes: ['PEPXiaoXue'] },
    { key: 'junior', label: '初中', prefixes: ['PEPChuZhong', 'WaiYanSheChuZhong', 'ChuZhong'] },
    { key: 'senior', label: '高中', prefixes: ['PEPGaoZhong', 'BeiShiGaoZhong', 'GaoZhong'] },
    { key: 'cet4', label: '四级', prefixes: ['CET4'] },
    { key: 'cet6', label: '六级', prefixes: ['CET6'] },
    { key: 'kaoyan', label: '考研', prefixes: ['KaoYan'] },
    { key: 'tem4', label: '专四', prefixes: ['Level4'] },
    { key: 'tem8', label: '专八', prefixes: ['Level8'] },
    { key: 'abroad', label: '出国', prefixes: ['TOEFL', 'IELTS', 'GRE', 'GMAT', 'SAT'] },
    { key: 'business', label: '商务', prefixes: ['BEC'] },
  ];

  /** The bucket a book slug falls into, or `other` when no rule matches. */
  static keyOf(slug: string): string {
    for (const rule of BookCategories.RULES) {
      for (const prefix of rule.prefixes) {
        if (slug.startsWith(prefix)) {
          return rule.key;
        }
      }
    }
    return OTHER_KEY;
  }

  static labelOf(key: string): string {
    if (key === ALL_KEY) {
      return '全部';
    }
    if (key === OTHER_KEY) {
      return '其他';
    }
    for (const rule of BookCategories.RULES) {
      if (rule.key === key) {
        return rule.label;
      }
    }
    return '其他';
  }

  /** Every chip, in display order: 全部 first, 其他 last. */
  static ordered(): BookCategory[] {
    const buckets: BookCategory[] = [{ key: ALL_KEY, label: '全部' }];
    for (const rule of BookCategories.RULES) {
      buckets.push({ key: rule.key, label: rule.label });
    }
    buckets.push({ key: OTHER_KEY, label: '其他' });
    return buckets;
  }
}
