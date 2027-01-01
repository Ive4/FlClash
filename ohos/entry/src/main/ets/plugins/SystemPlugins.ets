import common from '@ohos.app.ability.common';
import Want from '@ohos.app.ability.Want';
import bundleManager from '@ohos.bundle.bundleManager';
import deviceInfo from '@ohos.deviceInfo';
import fs from '@ohos.file.fs';
import promptAction from '@ohos.promptAction';
import {
  FlutterEngine,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';
import { InstalledApps } from './InstalledApps';

class PathProviderHandler implements MethodCallHandler {
  private context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'getTemporaryDirectory':
      case 'getApplicationCacheDirectory':
        result.success(this.context.cacheDir);
        break;
      case 'getApplicationSupportDirectory':
      case 'getApplicationDocumentsDirectory':
      case 'getLibraryDirectory':
        result.success(this.context.filesDir);
        break;
      case 'getDownloadsDirectory':
      case 'getStorageDirectory':
        result.success(this.context.filesDir);
        break;
      case 'getExternalCacheDirectories':
        result.success([this.context.cacheDir]);
        break;
      case 'getExternalStorageDirectories':
        result.success([this.context.filesDir]);
        break;
      default:
        result.notImplemented();
        break;
    }
  }
}

class PackageInfoHandler implements MethodCallHandler {
  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method !== 'getAll') {
      result.notImplemented();
      return;
    }
    void bundleManager.getBundleInfoForSelf(
      bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION,
    ).then((info) => {
      const reply = new Map<string, Object>();
      reply.set('appName', 'FlClash');
      reply.set('packageName', info.name);
      reply.set('version', info.versionName);
      reply.set('buildNumber', `${info.versionCode}`);
      reply.set('buildSignature', '');
      reply.set('installerStore', '');
      reply.set('installTime', `${info.installTime}`);
      reply.set('updateTime', `${info.updateTime}`);
      result.success(reply);
    }).catch((error: Object) => {
      result.error('PACKAGE_INFO_FAILED', String(error), null);
    });
  }
}

class UrlLauncherHandler implements MethodCallHandler {
  private context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'canLaunch') {
      const url = (call.argument('url') as string) ?? '';
      result.success(url.startsWith('http://') || url.startsWith('https://'));
      return;
    }
    if (call.method === 'closeWebView') {
      result.success(null);
      return;
    }
    if (call.method === 'launch') {
      const url = (call.argument('url') as string) ?? '';
      const want: Want = {
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: url,
      };
      void this.context.startAbility(want).then(() => {
        result.success(true);
      }).catch(() => {
        result.success(false);
      });
      return;
    }
    result.notImplemented();
  }
}

class AppPluginHandler implements MethodCallHandler {
  private context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'getDeviceInfo': {
        const reply = new Map<string, Object>();
        reply.set('sdkInt', deviceInfo.sdkApiVersion);
        reply.set('isTelevision', deviceInfo.deviceType === 'tv');
        result.success(reply);
        break;
      }
      case 'getDeviceNames':
        result.success([deviceInfo.marketName || deviceInfo.productModel]);
        break;
      case 'moveTaskToBack':
        void this.context.moveAbilityToBackground().then(() => result.success(true)).catch(() => result.success(false));
        break;
      case 'getPackages':
        void InstalledApps.listPackagesJson().then((json) => result.success(json));
        break;
      case 'isInstalledAppsPermissionGranted':
      case 'requestLocalNetworkPermission':
        result.success(true);
        break;
      case 'requestInstalledAppsPermission':
      case 'hasRootAccess':
      case 'isBootRestoreEnabled':
      case 'setBootRestore':
      case 'updateExcludeFromRecents':
      case 'initShortcuts':
      case 'openAppSettings':
      case 'openInstallPermissionSettings':
      case 'openCertificateSettings':
      case 'watchNetwork':
        result.success(false);
        break;
      case 'canRequestPackageInstalls':
        result.success(false);
        break;
      case 'getChinaPackageNames':
        result.success(InstalledApps.getChinaPackageNamesJson());
        break;
      case 'getPackageLabel':
        result.success(
          InstalledApps.getPackageLabel((call.argument('packageName') as string) ?? ''),
        );
        break;
      case 'getPackageIcon':
      case 'getLastExitInfo':
        result.success(null);
        break;
      case 'tip': {
        const message = (call.argument('message') as string) ?? '';
        try {
          promptAction.showToast({ message: message });
        } catch (_) {
        }
        result.success(true);
        break;
      }
      case 'extractAsset':
        void this.extractAsset(
          (call.argument('asset') as string) ?? '',
          (call.argument('path') as string) ?? '',
          result,
        );
        break;
      case 'locateCaCertificate': {
        const reply = new Map<string, boolean>();
        reply.set('user', false);
        reply.set('system', false);
        reply.set('root', false);
        result.success(reply);
        break;
      }
      default:
        result.success(null);
        break;
    }
  }

  private async extractAsset(asset: string, destPath: string, result: MethodResult): Promise<void> {
    try {
      const rawPath = `flutter_assets/${asset}`;
      const data = await this.context.resourceManager.getRawFileContent(rawPath);
      const lastSlash = destPath.lastIndexOf('/');
      if (lastSlash > 0) {
        const parent = destPath.substring(0, lastSlash);
        if (!fs.accessSync(parent)) {
          fs.mkdirSync(parent, true);
        }
      }
      const file = fs.openSync(destPath, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength));
      } finally {
        fs.closeSync(file);
      }
      result.success(true);
    } catch (error) {
      result.error('EXTRACT_ASSET_FAILED', String(error), null);
    }
  }
}

class WifiSsidHandler implements MethodCallHandler {
  onMethodCall(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'getSsid':
        result.success(null);
        break;
      case 'checkPermission':
      case 'requestPermission':
        result.success(1);
        break;
      default:
        result.notImplemented();
        break;
    }
  }
}

export class SystemPlugins {
  private channels: MethodChannel[] = [];
  private linkChannel: MethodChannel;
  private pendingLinks: string[] = [];
  private linkListening: boolean = false;

  constructor(context: common.UIAbilityContext, flutterEngine: FlutterEngine) {
    const messenger = flutterEngine.dartExecutor.getBinaryMessenger();
    const pathChannel = new MethodChannel(messenger, 'plugins.flutter.io/path_provider');
    pathChannel.setMethodCallHandler(new PathProviderHandler(context));
    this.channels.push(pathChannel);
    const pkgChannel = new MethodChannel(messenger, 'dev.fluttercommunity.plus/package_info');
    pkgChannel.setMethodCallHandler(new PackageInfoHandler());
    this.channels.push(pkgChannel);
    const urlChannel = new MethodChannel(messenger, 'plugins.flutter.io/url_launcher');
    urlChannel.setMethodCallHandler(new UrlLauncherHandler(context));
    this.channels.push(urlChannel);
    const appChannel = new MethodChannel(messenger, 'com.follow.clash/app');
    appChannel.setMethodCallHandler(new AppPluginHandler(context));
    this.channels.push(appChannel);
    const wifiChannel = new MethodChannel(messenger, 'com.follow.clash/wifi_ssid');
    wifiChannel.setMethodCallHandler(new WifiSsidHandler());
    this.channels.push(wifiChannel);
    this.linkChannel = new MethodChannel(messenger, 'com.follow.clash/link');
    this.linkChannel.setMethodCallHandler({
      onMethodCall: (call: MethodCall, result: MethodResult): void => {
        if (call.method === 'takeLinks') {
          this.linkListening = true;
          const out = this.pendingLinks.slice();
          this.pendingLinks = [];
          result.success(out);
        } else {
          result.notImplemented();
        }
      },
    });
    this.channels.push(this.linkChannel);
  }

  pushLink(uri: string): void {
    if (!uri || (!uri.startsWith('flclash://') && !uri.startsWith('clash://'))) {
      return;
    }
    if (this.linkListening) {
      this.linkChannel.invokeMethod('link', uri);
    } else {
      this.pendingLinks.push(uri);
    }
  }

  dispose(): void {
    for (const ch of this.channels) {
      ch.setMethodCallHandler(null);
    }
    this.channels = [];
  }
}
