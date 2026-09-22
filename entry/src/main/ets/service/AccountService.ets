import { authentication } from '@kit.AccountKit';
import { util } from '@kit.ArkTS';
import { Constants } from '../common/Constants';
import { Logger } from '../common/Logger';
import { PreferencesService } from './PreferencesService';
import { CredentialStore } from './CredentialStore';

export interface AccountProfile {
  unionId: string;
  openId: string;
  nickName: string;
  avatarUri: string;
}

/**
 * Huawei account sign-in.
 *
 * The sign-in entry point is the official `LoginWithHuaweiIDButton` component in
 * `ProfileView`, which returns unionID / openID / authorizationCode / idToken and
 * hosts the privacy-agreement UI that AppGallery requires. unionID becomes the
 * data owner key, which is what isolates one account's learning progress from
 * another's; nickname and avatar are then fetched on a best-effort basis with the
 * `profile` scope.
 *
 * Prerequisites (AppGallery Connect): the app must be registered with a matching
 * bundleName and signing fingerprint, the Client ID must be declared in
 * module.json5 metadata as `client_id`, and the `profile` scope must be granted.
 */
export class AccountService {
  /**
   * Completes sign-in from the credential handed back by the official
   * `LoginWithHuaweiIDButton` component.
   *
   * The button only returns identity fields (unionID / openID / authorizationCode
   * / idToken): nickname and avatar belong to the `profile` scope, which the
   * button cannot request. They are filled in afterwards by enrichProfile(),
   * and the account works with unionID alone if that step is skipped or fails.
   */
  static async signInWithCredential(unionId: string, openId: string, idToken: string): Promise<AccountProfile> {
    if (unionId.length === 0) {
      throw new Error('华为账号未返回 unionID，无法建立账号档案');
    }
    if (idToken.length > 0) {
      const stored: boolean = await CredentialStore.saveToken(idToken);
      if (!stored) {
        Logger.warn(Constants.TAG, 'identity token could not be persisted to the asset store');
      }
    }
    const profile: AccountProfile = {
      unionId: unionId,
      openId: openId,
      nickName: '',
      avatarUri: '',
    };
    return profile;
  }

  /**
   * Best-effort fetch of the nickname and avatar through the `profile` scope.
   *
   * This runs after the button flow has already signed the user in, so it never
   * throws: a failure (or a user who declines) simply leaves the locally derived
   * display name in place.
   */
  static async enrichProfile(base: AccountProfile): Promise<AccountProfile> {
    try {
      const provider = new authentication.HuaweiIDProvider();
      const request = provider.createAuthorizationWithHuaweiIDRequest();
      request.scopes = ['profile'];
      request.state = util.generateRandomUUID();
      request.forceAuthorization = false;

      const controller = new authentication.AuthenticationController();
      const rawResponse: authentication.AuthenticationResponse = await controller.executeRequest(request);
      const response = rawResponse as authentication.AuthorizationWithHuaweiIDResponse;
      const credential: authentication.AuthorizationWithHuaweiIDCredential | undefined = response.data;
      if (credential === undefined) {
        return base;
      }
      const unionId: string = credential.unionID ?? '';
      const profile: AccountProfile = {
        unionId: unionId.length > 0 ? unionId : base.unionId,
        openId: credential.openID ?? base.openId,
        nickName: credential.nickName ?? '',
        avatarUri: credential.avatarUri ?? '',
      };
      if (profile.nickName.length === 0 && profile.avatarUri.length === 0) {
        return base;
      }
      Logger.info(Constants.TAG, `profile enriched for ${profile.unionId}`);
      return profile;
    } catch (err) {
      Logger.warn(Constants.TAG, `profile enrichment skipped: ${err}`);
      return base;
    }
  }

  /**
   * Display name shown in the UI and stored as the local owner name.
   *
   * Always non-empty so the avatar bubble has a glyph even when the user
   * declined the profile scope.
   */
  static displayName(profile: AccountProfile): string {
    return profile.nickName.length > 0 ? profile.nickName : '华为账号用户';
  }

  static persistProfile(context: object, profile: AccountProfile): void {
    const name: string = AccountService.displayName(profile);
    PreferencesService.putString(Constants.KEY_OWNER, profile.unionId);
    PreferencesService.putString(Constants.KEY_OWNER_NAME, name);
    Logger.info(Constants.TAG, `signed in as ${name} (${profile.unionId})`);
  }

  static async signOut(): Promise<void> {
    await CredentialStore.removeToken();
    PreferencesService.putString(Constants.KEY_OWNER, Constants.OWNER_LOCAL);
    PreferencesService.putString(Constants.KEY_OWNER_NAME, '');
  }

  /** Maps Account Kit error codes to user-facing guidance. */
  static describeError(code: number): string {
    if (code === 1001502001) {
      return '尚未登录华为账号，请在系统设置中登录后重试';
    }
    if (code === 1001500001) {
      return '应用指纹证书校验失败，请检查 AGC 包名与签名配置';
    }
    if (code === 1001502005) {
      return '网络异常，请检查网络后重试';
    }
    if (code === 1001502012) {
      return '已取消华为账号登录';
    }
    if (code === 1001502003 || code === 1001500003) {
      return 'clientId 或 profile 证书配置不正确';
    }
    if (code === 1001502014) {
      return '应用缺少所需权限，请在 AGC 检查 profile 权限是否已申请';
    }
    // Returned by the LoginWithHuaweiIDButton flow when the user has not accepted
    // the HUAWEI ID agreement (the component is initialised NOT_ACCEPTED so that
    // Account Kit hosts the agreement UI).
    if (code === 1005300001) {
      return '请先同意《华为账号用户认证协议》后再登录';
    }
    return '登录失败，请稍后重试';
  }
}
