import { hdsMaterial, HdsNavigation, HdsTabs, HdsTabsController, HideMode } from '@kit.UIDesignKit';
import { BooksView } from '../components/BooksView';
import { ProfileView } from '../components/ProfileView';
import { SearchView } from '../components/SearchView';
import { SettingsView } from '../components/SettingsView';
import { DocParams, WordsParams, WordDetailParams } from '../common/NavParams';
import { BookStorePage } from './BookStorePage';
import { DocPage } from './DocPage';
import { WordsPage } from './WordsPage';
import { WordDetailPage } from './WordDetailPage';

/**
 * Main shell: HDS navigation host plus an immersive floating tab bar.
 */
@Component
export struct MainShell {
  private pathStack: NavPathStack = new NavPathStack();
  private tabController: HdsTabsController = new HdsTabsController();
  @State currentTab: number = 0;

  @Builder
  PageMap(name: string, param: object) {
    if (name === 'WordsPage') {
      WordsPage({
        bookSlug: (param as WordsParams).bookSlug,
        bookName: (param as WordsParams).bookName,
        pathStack: this.pathStack,
      })
    } else if (name === 'WordDetailPage') {
      WordDetailPage({
        wordSlug: (param as WordDetailParams).wordSlug,
        bookSlug: (param as WordDetailParams).bookSlug,
      })
    } else if (name === 'DocPage') {
      DocPage({ docKind: (param as DocParams).docKind })
    } else if (name === 'BookStorePage') {
      BookStorePage({ pathStack: this.pathStack })
    }
  }

  build() {
    HdsNavigation(this.pathStack) {
      HdsTabs({ controller: this.tabController }) {
        TabContent() {
          BooksView({ pathStack: this.pathStack })
        }
        .tabBar('词书')

        TabContent() {
          SearchView({ pathStack: this.pathStack })
        }
        .tabBar('搜索')

        TabContent() {
          ProfileView()
        }
        .tabBar('我的')

        TabContent() {
          SettingsView({ pathStack: this.pathStack })
        }
        .tabBar('设置')
      }
      .barPosition(BarPosition.End)
      .barFloatingStyle({
        systemMaterialEffect: {
          materialType: hdsMaterial.MaterialType.IMMERSIVE,
          materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE,
        },
      })
      .onChange((index: number) => {
        this.currentTab = index;
      })
      .width('100%')
      .height('100%')
    }
    .hideTitleBar(true)
    .mode(NavigationMode.Stack)
    .dynamicHideTitleBar({ mode: HideMode.SCROLL_UP_TO })
    .navDestination(this.PageMap)
    .width('100%')
    .height('100%')
  }
}
