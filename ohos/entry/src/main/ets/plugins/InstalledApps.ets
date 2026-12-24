import bundleManager from '@ohos.bundle.bundleManager';

interface AppEntry {
  packageName: string;
  label: string;
  isSystem: boolean;
  lastUpdateTime: number;
  internet: boolean;
}

export class InstalledApps {
  static async listPackagesJson(): Promise<string> {
    try {
      const info = await bundleManager.getBundleInfoForSelf(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION,
      );
      const entry: AppEntry = {
        packageName: info.name,
        label: 'FlClash',
        isSystem: false,
        lastUpdateTime: info.updateTime,
        internet: true,
      };
      return JSON.stringify([entry]);
    } catch (_) {
      return '[]';
    }
  }
}
