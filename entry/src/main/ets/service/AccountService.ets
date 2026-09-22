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
 * Uses the authorization flow with the `profile` scope so the app can show the
 * user's nickname and avatar locally. The unionID becomes the data owner key,
 * which is what isolates one account's learning progress from another's.
 *
 * Prerequisites (AppGallery Connect): the app must be registered with a matching
 * bundleName and signing fingerprint, the Client ID must be declared in
 * module.json5 metadata as `client_id`, and the `profile` scope must be granted.
 */
export class AccountService {
  static async signIn(): Promise<AccountProfile> {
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
      throw new Error('华为账号未返回授权凭据');
    }
    const unionId: string = credential.unionID ?? '';
    if (unionId.length === 0) {
      throw new Error('华为账号未返回 unionID，无法建立账号档案');
    }
    const profile: AccountProfile = {
      unionId: unionId,
      openId: credential.openID ?? '',
      nickName: credential.nickName ?? '',
      avatarUri: credential.avatarUri ?? '',
    };
    const token: string = credential.idToken ?? '';
    if (token.length > 0) {
      const stored: boolean = await CredentialStore.saveToken(token);
      if (!stored) {
        Logger.warn(Constants.TAG, 'identity token could not be persisted to the asset store');
      }
    }
    return profile;
  }

  static persistProfile(context: object, profile: AccountProfile): void {
    PreferencesService.putString(Constants.KEY_OWNER, profile.unionId);
    PreferencesService.putString(Constants.KEY_OWNER_NAME, profile.nickName);
    Logger.info(Constants.TAG, `signed in as ${profile.nickName} (${profile.unionId})`);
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
    if (code === 1001502003) {
      return 'clientId 或 profile 证书配置不正确';
    }
    if (code === 1001502003 || code === 1001500003) {
      return '当前华为账号不支持该权限';
    }
    return '登录失败，请稍后重试';
  }
}
