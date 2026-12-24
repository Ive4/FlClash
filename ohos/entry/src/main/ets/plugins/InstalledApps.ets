import bundleManager from '@ohos.bundle.bundleManager';

interface AppEntry {
  packageName: string;
  label: string;
  system: boolean;
  lastUpdateTime: number;
  internet: boolean;
}

interface BuiltInOhosApp {
  bundleName: string;
  label: string;
  scheme: string;
  system: boolean;
  china: boolean;
}

const BUILT_IN_OHOS_APPS: BuiltInOhosApp[] = [
  { bundleName: 'com.tencent.wechat', label: '微信', scheme: 'weixin', system: false, china: true },
  { bundleName: 'com.alipay.mobile.client', label: '支付宝', scheme: 'alipays', system: false, china: true },
  { bundleName: 'com.tencent.mqq', label: 'QQ', scheme: 'mqq', system: false, china: true },
  { bundleName: 'com.tencent.wework.hmos', label: '企业微信', scheme: 'wxwork', system: false, china: true },
  { bundleName: 'com.dingtalk.hmos', label: '钉钉', scheme: 'dingtalk', system: false, china: true },
  { bundleName: 'com.ss.feishu', label: '飞书', scheme: 'feishu', system: false, china: true },
  { bundleName: 'com.ss.hm.ugc.aweme', label: '抖音', scheme: 'snssdk1128', system: false, china: true },
  { bundleName: 'com.kuaishou.hmapp', label: '快手', scheme: 'kwai', system: false, china: true },
  { bundleName: 'yylx.danmaku.bili', label: '哔哩哔哩', scheme: 'bilibili', system: false, china: true },
  { bundleName: 'com.xingin.xhs_hos', label: '小红书', scheme: 'xhsdiscover', system: false, china: true },
  { bundleName: 'com.sina.weibo.stage', label: '微博', scheme: 'sinaweibo', system: false, china: true },
  { bundleName: 'com.zhihu.hmos', label: '知乎', scheme: 'zhihu', system: false, china: true },
  { bundleName: 'com.taobao.taobao4hmos', label: '淘宝', scheme: 'tbopen', system: false, china: true },
  { bundleName: 'com.jd.hm.mall', label: '京东', scheme: 'openapp.jdmobile', system: false, china: true },
  { bundleName: 'com.xunmeng.pinduoduo.hos', label: '拼多多', scheme: 'pinduoduo', system: false, china: true },
  { bundleName: 'com.taobao.idlefish4ohos', label: '闲鱼', scheme: 'fleamarket', system: false, china: true },
  { bundleName: 'com.sankuai.hmeituan', label: '美团', scheme: 'imeituan', system: false, china: true },
  { bundleName: 'com.amap.hmapp', label: '高德地图', scheme: 'amapuri', system: false, china: true },
  { bundleName: 'com.baidu.hmmap', label: '百度地图', scheme: 'baidumap', system: false, china: true },
  { bundleName: 'com.didi.hm.passenger', label: '滴滴出行', scheme: 'diditaxi', system: false, china: true },
  { bundleName: 'com.ctrip.harmonynext', label: '携程旅行', scheme: 'ctrip', system: false, china: true },
  { bundleName: 'com.chinarailway.ticketingHM', label: '铁路12306', scheme: 'cn12306', system: false, china: true },
  { bundleName: 'com.netease.cloudmusic.hm', label: '网易云音乐', scheme: 'orpheus', system: false, china: true },
  { bundleName: 'com.tencent.hm.qqmusic', label: 'QQ音乐', scheme: 'qqmusic', system: false, china: true },
  { bundleName: 'com.kugou.hmmusic', label: '酷狗音乐', scheme: 'kugouurl', system: false, china: true },
  { bundleName: 'com.ximalaya.ting.hm', label: '喜马拉雅', scheme: 'iting', system: false, china: true },
  { bundleName: 'com.tencent.videohm', label: '腾讯视频', scheme: 'tenvideo', system: false, china: true },
  { bundleName: 'com.qiyi.video.hmos', label: '爱奇艺', scheme: 'iqiyi', system: false, china: true },
  { bundleName: 'com.youku.next', label: '优酷视频', scheme: 'youku', system: false, china: true },
  { bundleName: 'com.baidu.baiduapp', label: '百度', scheme: 'baiduboxapp', system: false, china: true },
  { bundleName: 'com.baidu.netdisk.hmos', label: '百度网盘', scheme: 'baiduyun', system: false, china: true },
  { bundleName: 'com.alicloud.databox.hm', label: '阿里云盘', scheme: 'smartdrive', system: false, china: true },
  { bundleName: 'com.quark.ohos', label: '夸克', scheme: 'quark', system: false, china: true },
  { bundleName: 'cn.wps.mobileoffice.hap', label: 'WPS Office', scheme: 'kingsoftofficeapp', system: false, china: true },
  { bundleName: 'com.tencent.meeting.app', label: '腾讯会议', scheme: 'wemeet', system: false, china: true },
  { bundleName: 'com.unionpay.hmoswallet', label: '云闪付', scheme: 'upwallet', system: false, china: true },
  { bundleName: 'com.icbc.harmony', label: '中国工商银行', scheme: 'icbcmobile', system: false, china: true },
  { bundleName: 'com.cmbchina.harmony', label: '招商银行', scheme: 'cmbmobilebank', system: false, china: true },
  { bundleName: 'com.huawei.hmos.appgallery', label: '华为应用市场', scheme: 'appmarket', system: true, china: true },
  { bundleName: 'com.huawei.hmos.browser', label: '华为浏览器', scheme: 'hwbrowser', system: true, china: true },
  { bundleName: 'com.huawei.hmos.maps.app', label: '花瓣地图', scheme: 'petalmaps', system: true, china: true },
  { bundleName: 'org.telegram.messenger', label: 'Telegram', scheme: 'tg', system: false, china: false },
  { bundleName: 'com.microsoft.emmx', label: 'Microsoft Edge', scheme: 'microsoft-edge', system: false, china: false },
];

function toAppEntry(app: BuiltInOhosApp): AppEntry {
  return {
    packageName: app.bundleName,
    label: app.label,
    system: app.system,
    lastUpdateTime: 0,
    internet: true,
  };
}

export class InstalledApps {
  static async listPackagesJson(): Promise<string> {
    let ownBundleName = '';
    try {
      const info = await bundleManager.getBundleInfoForSelf(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION,
      );
      ownBundleName = info.name;
    } catch (_) {
    }

    const detected: AppEntry[] = [];
    const fallback: AppEntry[] = [];
    for (const app of BUILT_IN_OHOS_APPS) {
      if (app.bundleName === ownBundleName) {
        continue;
      }
      const entry = toAppEntry(app);
      fallback.push(entry);
      try {
        if (bundleManager.canOpenLink(`${app.scheme}://`)) {
          detected.push(entry);
        }
      } catch (_) {
      }
    }
    return JSON.stringify(detected.length > 0 ? detected : fallback);
  }

  static getChinaPackageNamesJson(): string {
    const names: string[] = [];
    for (const app of BUILT_IN_OHOS_APPS) {
      if (app.china) {
        names.push(app.bundleName);
      }
    }
    return JSON.stringify(names);
  }
}
