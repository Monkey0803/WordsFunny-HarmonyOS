/**
 * In-app legal documents: the privacy policy and the user agreement.
 *
 * The text lives in code rather than in resources so that both documents share
 * one structure and the release checklist has exactly one file to edit.
 *
 * TODO(release): 用真实的开发者联系方式替换 DEVELOPER_CONTACT 后再上架，
 * 并在 AGC 上架资料中填写同一份隐私政策地址。
 */

export enum DocKind {
  PRIVACY = 'privacy',
  TERMS = 'terms',
}

/** One headed block of a document. */
export class DocSection {
  heading: string = '';
  paragraphs: string[] = [];

  static of(heading: string, paragraphs: string[]): DocSection {
    const section: DocSection = new DocSection();
    section.heading = heading;
    section.paragraphs = paragraphs;
    return section;
  }
}

/** A complete document, rendered by DocPage. */
export class Doc {
  title: string = '';
  updatedAt: string = '';
  lead: string = '';
  sections: DocSection[] = [];

  static of(title: string, updatedAt: string, lead: string, sections: DocSection[]): Doc {
    const doc: Doc = new Doc();
    doc.title = title;
    doc.updatedAt = updatedAt;
    doc.lead = lead;
    doc.sections = sections;
    return doc;
  }
}

const DEVELOPER_CONTACT: string = '（上架前填写开发者联系邮箱）';
const UPDATED_AT: string = '2026-09-22';

export class Documents {
  /** Looks a document up by its DocKind value. */
  static get(kind: string): Doc {
    if (kind === (DocKind.TERMS as string)) {
      return Documents.terms();
    }
    return Documents.privacy();
  }

  static privacy(): Doc {
    const sections: DocSection[] = [
      DocSection.of('一、本政策的适用范围', [
        '本政策适用于 WordsFunny 单词（鸿蒙版）应用。本应用是一款离线优先的英语单词学习工具：词库随安装包内置，不联网即可查词、发音和学习；只有在你主动开启在线发音或登录华为账号后，才会产生网络通信。',
        '请在使用本应用前阅读本政策。你开始使用本应用，即表示你已了解本政策所述的信息处理方式。',
      ]),
      DocSection.of('二、我们处理哪些信息', [
        '1. 学习数据（保存在你的设备上）。包括每本词书的已掌握单词记录、收藏的词书、以及主题外观与在线发音开关等偏好设置。这些数据写入应用私有目录中的本地数据库，其他应用无法读取。',
        '2. 华为账号信息（仅在你主动登录后获取）。登录使用华为账号授权，我们获取 unionID、openID，以及在你授权 profile 权限后返回的昵称和头像。unionID 用于区分不同账号的学习数据，保证切换账号后互不可见。',
        '3. 云同步数据（仅在登录后触发同步时上传）。上传内容只有两项：已掌握单词记录（单词标识、掌握时间、更新时间）与收藏词书（词书标识、更新时间），并附带你账号的 unionID 作为数据归属标识。数据存放于 AppGallery Connect 云数据库。',
        '4. 网络请求。开启「在线真人发音」后，应用会向在线发音服务请求音频并缓存在本机；执行云同步时，应用会访问 AppGallery Connect 云数据库。',
      ]),
      DocSection.of('三、我们不收集哪些信息', [
        '本应用不收集通讯录、通话记录、短信、位置、相册、麦克风、日历等信息，不读取设备标识符，不进行用户画像，不推送广告，也没有集成第三方广告或统计 SDK。',
        '本应用不提供账号注册，不收集手机号、邮箱或密码；登录凭据由华为账号系统在系统界面中完成输入，应用不会接触你的账号密码。',
      ]),
      DocSection.of('四、系统权限说明', [
        'ohos.permission.INTERNET：用于在线真人发音与云同步。关闭在线发音且未登录时，应用不会发起网络请求。',
        'ohos.permission.GET_NETWORK_INFO：用于在断网时给出提示，并避免无效的同步重试。',
        '应用不申请任何敏感权限（相机、麦克风、位置、通讯录、存储读写等）。',
      ]),
      DocSection.of('五、信息的存储与安全', [
        '学习数据保存在设备本地。卸载应用或在系统设置中清除应用数据会删除本机数据，且无法恢复。',
        '登录凭据（华为账号 idToken）保存在系统提供的资产存储（Asset Store）中，不写入普通配置文件。',
        '云同步数据保存在 AppGallery Connect 云数据库中，仅能由你本人在登录同一华为账号的设备上通过本应用访问。数据在传输过程中使用加密通道。',
      ]),
      DocSection.of('六、你的权利', [
        '查看与更正：应用内可随时查看已掌握单词与收藏词书，并自行修改。',
        '退出登录：在「我的」页面退出登录后，应用不再持有账号凭据，本机学习进度仍然保留。',
        '删除本机数据：在「设置 → 离线词库 → 清除并重新导入词库」可重建本机词库；卸载应用可清除全部本地数据。',
        '删除云端数据：如需删除已同步到云端的学习数据，请通过下方联系方式与我们联系。',
      ]),
      DocSection.of('七、未成年人保护', [
        '本应用功能简单，不含社交、付费与广告。若你是未满 14 周岁的未成年人，请在监护人陪同下阅读本政策并使用本应用；我们不会主动收集未成年人的个人信息。',
      ]),
      DocSection.of('八、本政策的更新', [
        '当功能或信息处理方式发生变化时，我们会更新本政策并修改页面上的更新日期。涉及处理范围扩大的变更，会在应用内以显著方式提示。',
      ]),
      DocSection.of('九、联系我们', [
        `如对本政策有疑问、意见或投诉，可通过以下方式联系我们：${DEVELOPER_CONTACT}`,
      ]),
    ];
    return Doc.of(
      '隐私政策',
      UPDATED_AT,
      '本应用是一款离线优先的单词学习工具。这份政策说明应用会处理哪些信息、为什么处理，以及你可以如何管理这些信息。',
      sections,
    );
  }

  static terms(): Doc {
    const sections: DocSection[] = [
      DocSection.of('一、协议的接受', [
        '本协议是你与 WordsFunny 单词（鸿蒙版）应用开发者之间就使用本应用达成的约定。下载、安装或使用本应用，即视为你已阅读并同意本协议。若你不同意，请停止使用并卸载本应用。',
      ]),
      DocSection.of('二、账号与登录', [
        '本应用无需注册账号即可使用全部离线功能。登录使用华为账号授权，首次登录时你需要在系统界面中确认授权。',
        '使用华为账号登录时，你还需同时遵守华为提供的《华为账号用户认证协议》，该协议由华为在登录授权界面中提供并展示。',
        '我们以华为账号的 unionID 作为学习数据的归属标识：同一华为账号在不同设备上看到同一份进度；不同账号之间的本机数据相互隔离。退出登录不会删除本机已有的学习进度。',
      ]),
      DocSection.of('三、服务内容', [
        '离线词库：词库随安装包内置，无网络时可查词书、词表、单词详情与搜索。',
        '发音：默认使用系统离线语音合成；你可以在设置中开启在线真人发音，该功能需要网络。',
        '云同步（可选）：登录后可把已掌握单词与收藏词书同步到云端，用于跨设备续学；未登录或断网时不影响任何离线功能。',
      ]),
      DocSection.of('四、使用规范', [
        '你应合法、正当地使用本应用，不得利用本应用从事违反法律法规的活动，不得通过自动化手段批量抓取、复制或再分发内置词库数据。',
        '不得对本应用进行反向工程、破解或制作衍生版本用于商业分发，但开源许可证明确允许的行为除外。',
      ]),
      DocSection.of('五、知识产权与开源许可', [
        '本应用的界面、代码与工程实现归开发者所有。',
        '本应用的交互设计与数据来源基于以下开源项目，遵循 MIT 许可证：SteveSuv/remix-words-funny（上游 Web 应用）与 RealKai42/qwerty-learner（词库数据）。相应著作权归原作者所有，许可证全文随仓库一并提供。',
        '内置词库中的释义、例句等数据来源于上述公开数据集，仅供个人学习使用。',
      ]),
      DocSection.of('六、服务的变更与终止', [
        '我们可能因功能调整、合规要求或技术原因更新、暂停或终止部分功能（例如在线发音或云同步）。离线查词与学习功能不依赖服务端，将持续可用。',
      ]),
      DocSection.of('七、免责声明', [
        '离线发音依赖设备系统的语音合成能力，不同设备的音色与可用性可能存在差异。',
        '在线真人发音与云同步依赖网络及第三方服务，可能因网络状况或服务调整而暂时不可用。',
        '词库数据来自公开数据集，我们尽力保证准确性，但不对释义、音标或例句的完全正确性作出保证，请以权威词典为准。',
        '在法律允许的范围内，我们不对因使用或无法使用本应用而产生的间接损失承担责任。',
      ]),
      DocSection.of('八、适用法律与联系方式', [
        '本协议的订立、执行与解释适用中华人民共和国法律。',
        `如对本协议有疑问，可通过以下方式联系我们：${DEVELOPER_CONTACT}`,
      ]),
    ];
    return Doc.of(
      '用户协议',
      UPDATED_AT,
      '这份协议说明你可以如何使用本应用、应用提供哪些功能，以及双方的权利与义务。',
      sections,
    );
  }
}
