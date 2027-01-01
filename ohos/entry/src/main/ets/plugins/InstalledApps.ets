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
  { bundleName: 'com.tencent.mqq', label: 'QQ', scheme: 'mqqapi', system: false, china: true },
  { bundleName: 'com.tencent.wework.hmos', label: '企业微信', scheme: 'wxwork', system: false, china: true },
  { bundleName: 'com.dingtalk.hmos', label: '钉钉', scheme: 'dingtalk', system: false, china: true },
  { bundleName: 'com.ss.feishu', label: '飞书', scheme: 'lark', system: false, china: true },
  { bundleName: 'com.ss.hm.ugc.aweme', label: '抖音', scheme: 'snssdk1128', system: false, china: true },
  { bundleName: 'com.ss.hm.ugc.aweme.jingxuan', label: '抖音精选', scheme: '', system: false, china: true },
  { bundleName: 'com.ss.hm.ugc.aweme.lite', label: '抖音极速版', scheme: '', system: false, china: true },
  { bundleName: 'com.kuaishou.hmapp', label: '快手', scheme: 'kwai', system: false, china: true },
  { bundleName: 'yylx.danmaku.bili', label: '哔哩哔哩', scheme: 'bilibili', system: false, china: true },
  { bundleName: 'com.xingin.xhs_hos', label: '小红书', scheme: 'xhsdiscover', system: false, china: true },
  { bundleName: 'com.sina.weibo.stage', label: '微博', scheme: 'sinaweibo', system: false, china: true },
  { bundleName: 'com.zhihu.hmos', label: '知乎', scheme: 'zhihu', system: false, china: true },
  { bundleName: 'com.ss.hm.article.news', label: '今日头条', scheme: 'snssdk143', system: false, china: true },
  { bundleName: 'com.taobao.taobao4hmos', label: '淘宝', scheme: 'tbopen', system: false, china: true },
  { bundleName: 'com.jd.hm.mall', label: '京东', scheme: 'openapp.jdmobile', system: false, china: true },
  { bundleName: 'com.xunmeng.pinduoduo.hos', label: '拼多多', scheme: 'pinduoduo', system: false, china: true },
  { bundleName: 'com.taobao.idlefish4ohos', label: '闲鱼', scheme: 'fleamarket', system: false, china: true },
  { bundleName: 'com.taobao.etao4hmos', label: '一淘', scheme: '', system: false, china: true },
  { bundleName: 'com.smzdm.client.hmos', label: '什么值得买', scheme: '', system: false, china: true },
  { bundleName: 'com.zhuanzhuan.hmoszz', label: '转转', scheme: '', system: false, china: true },
  { bundleName: 'com.wudaokou.hippo_hmos', label: '盒马', scheme: '', system: false, china: true },
  { bundleName: 'com.pupu.app', label: '朴朴超市', scheme: '', system: false, china: true },
  { bundleName: 'com.cainiao.cainiao4hmos', label: '菜鸟', scheme: '', system: false, china: true },
  { bundleName: 'com.sankuai.hmeituan', label: '美团', scheme: 'imeituan', system: false, china: true },
  { bundleName: 'com.meituan.takeaway', label: '美团外卖', scheme: 'meituanwaimai', system: false, china: true },
  { bundleName: 'com.sankuai.dianping', label: '大众点评', scheme: 'dianping', system: false, china: true },
  { bundleName: 'com.amap.hmapp', label: '高德地图', scheme: 'amapuri', system: false, china: true },
  { bundleName: 'com.baidu.hmmap', label: '百度地图', scheme: 'baidumap', system: false, china: true },
  { bundleName: 'com.sdu.didi.hmos.psnger', label: '滴滴', scheme: 'didipasnger', system: false, china: true },
  { bundleName: 'com.ctrip.harmonynext', label: '携程旅行', scheme: 'ctrip', system: false, china: true },
  { bundleName: 'com.fliggy.hmos', label: '飞猪旅行', scheme: '', system: false, china: true },
  { bundleName: 'com.chinarailway.ticketingHM', label: '铁路12306', scheme: 'cn.12306', system: false, china: true },
  { bundleName: 'com.umetrip.hm.app', label: '航旅纵横', scheme: '', system: false, china: true },
  { bundleName: 'com.hellobike.app', label: '哈啰', scheme: '', system: false, china: true },
  { bundleName: 'com.tmri.app.harmony12123', label: '交管12123', scheme: '', system: false, china: true },
  { bundleName: 'com.tuhu.tuhuharmony', label: '途虎养车', scheme: '', system: false, china: true },
  { bundleName: 'com.jdcar.jch.hm', label: '京东养车', scheme: '', system: false, china: true },
  { bundleName: 'com.byd.hauto', label: '比亚迪', scheme: '', system: false, china: true },
  { bundleName: 'com.geelygalaxy.customer.hy', label: '吉利银河', scheme: '', system: false, china: true },
  { bundleName: 'com.luyuanhw.intelligence', label: '绿源智能', scheme: '', system: false, china: true },
  { bundleName: 'com.sgcc.evs.charge', label: 'e充电', scheme: '', system: false, china: true },
  { bundleName: 'com.netease.cloudmusic.hm', label: '网易云音乐', scheme: 'orpheus', system: false, china: true },
  { bundleName: 'com.tencent.hm.qqmusic', label: 'QQ音乐', scheme: 'qqmusic', system: false, china: true },
  { bundleName: 'com.kugou.hmmusic', label: '酷狗音乐', scheme: 'kugouurl', system: false, china: true },
  { bundleName: 'com.ximalaya.ting.hm', label: '喜马拉雅', scheme: 'iting', system: false, china: true },
  { bundleName: 'com.luna.hm.music', label: '汽水音乐', scheme: 'luna', system: false, china: true },
  { bundleName: 'cn.wenyu.bodian.hm', label: '波点音乐', scheme: '', system: false, china: true },
  { bundleName: 'com.xs.fm.next', label: '番茄畅听', scheme: '', system: false, china: true },
  { bundleName: 'com.tencent.videohm', label: '腾讯视频', scheme: 'tenvideo2', system: false, china: true },
  { bundleName: 'com.qiyi.video.hmy', label: '爱奇艺', scheme: 'iqiyi', system: false, china: true },
  { bundleName: 'com.youku.next', label: '优酷视频', scheme: 'youku', system: false, china: true },
  { bundleName: 'com.mgtv.phone', label: '芒果TV', scheme: '', system: false, china: true },
  { bundleName: 'com.phoenix.read.next', label: '红果免费短剧', scheme: '', system: false, china: true },
  { bundleName: 'com.dzhm.fhjc', label: '繁花剧场', scheme: '', system: false, china: true },
  { bundleName: 'com.tencent.kairoshm', label: '火龙免费漫剧', scheme: '', system: false, china: true },
  { bundleName: 'com.dragon.read.next', label: '番茄免费小说', scheme: '', system: false, china: true },
  { bundleName: 'com.yuewen.qqreaderhm', label: 'QQ阅读', scheme: '', system: false, china: true },
  { bundleName: 'com.freelove.player', label: 'FreeTV', scheme: '', system: false, china: false },
  { bundleName: 'com.baidu.baiduapp', label: '百度', scheme: 'baiduboxapp', system: false, china: true },
  { bundleName: 'com.baidu.netdisk.hmos', label: '百度网盘', scheme: 'bdnetdisk', system: false, china: true },
  { bundleName: 'com.alicloud.hmdatabox', label: '阿里云盘', scheme: '', system: false, china: true },
  { bundleName: 'com.quark.ohos', label: '夸克', scheme: 'quark', system: false, china: true },
  { bundleName: 'com.xunlei.thunder', label: '迅雷', scheme: '', system: false, china: true },
  { bundleName: 'cn.wps.mobileoffice.hap', label: 'WPS移动版', scheme: 'wpsoffice', system: false, china: true },
  { bundleName: 'com.tencent.docsohos', label: '腾讯文档', scheme: '', system: false, china: true },
  { bundleName: 'com.tencent.meeting.app', label: '腾讯会议', scheme: 'wemeet', system: false, china: true },
  { bundleName: 'com.tencent.qqmail.hmos', label: 'QQ邮箱', scheme: '', system: false, china: true },
  { bundleName: 'com.alibaba.aliyunhmos', label: '阿里云', scheme: '', system: false, china: true },
  { bundleName: 'com.larus.nova.hm', label: '豆包', scheme: 'doubao', system: false, china: true },
  { bundleName: 'com.bytedance.hm.doubaoime', label: '豆包输入法', scheme: '', system: false, china: true },
  { bundleName: 'com.hos.moonshot.kimichat', label: 'Kimi', scheme: 'kimi', system: false, china: true },
  { bundleName: 'com.aliyun.tongyi4ohos', label: '千问', scheme: 'tongyi', system: false, china: true },
  { bundleName: 'com.zhipuai.qingyan.glm', label: '智谱清言', scheme: '', system: false, china: true },
  { bundleName: 'com.kanyun.hos.leo', label: '小猿AI', scheme: '', system: false, china: true },
  { bundleName: 'com.unionpay.hmos.wallet', label: '云闪付', scheme: 'upwallet', system: false, china: true },
  { bundleName: 'com.icbc.harmonyclient', label: '中国工商银行', scheme: '', system: false, china: true },
  { bundleName: 'com.cmbchina.harmony', label: '招商银行', scheme: 'cmbmobilebank', system: false, china: true },
  { bundleName: 'com.cmbchina.ccc.cmblife', label: '掌上生活', scheme: '', system: false, china: true },
  { bundleName: 'com.bankcomm.mobshos', label: '交通银行', scheme: '', system: false, china: true },
  { bundleName: 'com.psbc.mbank.hm', label: '邮储银行', scheme: '', system: false, china: true },
  { bundleName: 'com.jd.jrapp.hongmeng', label: '京东金融', scheme: '', system: false, china: true },
  { bundleName: 'com.hexin.hmn.sjcg', label: '同花顺', scheme: '', system: false, china: true },
  { bundleName: 'com.chinamobile.cmcc', label: '中国移动', scheme: '', system: false, china: true },
  { bundleName: 'com.cmcc.DigitalHome', label: '移动爱家', scheme: '', system: false, china: true },
  { bundleName: 'com.sinovatech.unicom.ha', label: '中国联通', scheme: '', system: false, china: true },
  { bundleName: 'com.ct.client.hm', label: '中国电信', scheme: '', system: false, china: true },
  { bundleName: 'com.wsgw.harmonyAPP', label: '网上国网', scheme: '', system: false, china: true },
  { bundleName: 'cn.gov.tax.its.hm', label: '个人税费', scheme: '', system: false, china: true },
  { bundleName: 'cn.com.chsi.app', label: '学信网', scheme: '', system: false, china: true },
  { bundleName: 'cn.cyberIdentity.certificationharmonyos', label: '国家网络身份认证', scheme: '', system: false, china: true },
  { bundleName: 'com.bzl.bosszhipin', label: 'BOSS直聘', scheme: '', system: false, china: true },
  { bundleName: 'com.job.hm51job', label: '前程无忧51Job', scheme: '', system: false, china: true },
  { bundleName: 'com.liepin.mishu.hm', label: '猎聘', scheme: '', system: false, china: true },
  { bundleName: 'com.zhilian.zhaopin', label: '智联招聘', scheme: '', system: false, china: true },
  { bundleName: 'com.taou.oh_neitui', label: '脉脉', scheme: '', system: false, china: true },
  { bundleName: 'com.shengteng.qxb.hap', label: '启信宝', scheme: '', system: false, china: true },
  { bundleName: 'com.tencent.tmgp.sgame.hw', label: '王者荣耀', scheme: '', system: false, china: true },
  { bundleName: 'com.tencent.tmgp.osgame.huawei', label: '王者万象棋', scheme: '', system: false, china: true },
  { bundleName: 'com.antgroup.aijk.hmos', label: '蚂蚁阿福', scheme: '', system: false, china: true },
  { bundleName: 'com.boohee.one.hm', label: '薄荷健康', scheme: '', system: false, china: true },
  { bundleName: 'com.xunji.hm', label: '训记', scheme: '', system: false, china: true },
  { bundleName: 'com.haier.uhome.uplus.hm', label: '海尔智家', scheme: '', system: false, china: true },
  { bundleName: 'com.ezviz.videogo', label: '萤石云视频', scheme: '', system: false, china: true },
  { bundleName: 'com.tcl.plus', label: 'TCL', scheme: '', system: false, china: true },
  { bundleName: 'com.kaadas.lock', label: '凯迪仕智能', scheme: '', system: false, china: true },
  { bundleName: 'com.edifier.echms', label: 'EDIFIER Connect', scheme: '', system: false, china: true },
  { bundleName: 'com.zuler.ohosapp.todesk', label: 'ToDesk', scheme: '', system: false, china: true },
  { bundleName: 'com.ifreedomer.flix', label: 'Flix', scheme: '', system: false, china: true },
  { bundleName: 'com.example.instructionmagic', label: '指令魔方', scheme: '', system: false, china: true },
  { bundleName: 'com.ml.airlook', label: 'Air-Look', scheme: '', system: false, china: true },
  { bundleName: 'com.kiri.remy', label: 'Remy', scheme: '', system: false, china: false },
  { bundleName: 'com.ericple.onekey', label: '一日MFA', scheme: '', system: false, china: true },
  { bundleName: 'cn.ive4.mfa4', label: 'MFA4', scheme: '', system: false, china: true },
  { bundleName: 'alook.browser.com', label: 'Alook浏览器', scheme: '', system: false, china: false },
  { bundleName: 'cn.ive.via', label: 'Lunelo', scheme: '', system: false, china: false },
  { bundleName: 'com.termnext.hos', label: 'TermNext', scheme: '', system: false, china: false },
  { bundleName: 'com.droi.tong', label: '卓易通', scheme: 'droitong', system: false, china: true },
  { bundleName: 'com.easy.hmos.abroad', label: '出境易', scheme: 'abroad', system: false, china: false },
  { bundleName: 'org.telegram.messenger', label: 'Telegram', scheme: 'tg', system: false, china: false },
  { bundleName: 'com.microsoft.emmx', label: 'Microsoft Edge', scheme: 'microsoft-edge', system: false, china: false },
  { bundleName: 'com.huawei.hmsapp.appgallery', label: '华为应用市场', scheme: 'appmarket', system: true, china: true },
  { bundleName: 'com.huawei.hmos.browser', label: '华为浏览器', scheme: 'hwbrowser', system: true, china: true },
  { bundleName: 'com.huawei.hmos.maps.app', label: '花瓣地图', scheme: 'petalmaps', system: true, china: true },
  { bundleName: 'com.huawei.hmos.ailife', label: '智慧生活', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmos.calendar', label: '日历', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmos.files', label: '文件管理', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmos.finddevice', label: '查找设备', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmos.health', label: '运动健康', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmos.hiskytone', label: '天际通', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmos.meetime', label: '畅连', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmos.myhuawei', label: '我的华为', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmos.notepad', label: '备忘录', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmos.photos', label: '图库', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmos.soundrecorder', label: '录音机', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmos.tips', label: '玩机技巧', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmos.wallet', label: '华为钱包', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmsapp.alliance', label: '开发者联盟', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmsapp.books', label: '华为阅读', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmsapp.gamecenter', label: '游戏中心', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmsapp.litegames', label: '小游戏', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmsapp.thememanager', label: '主题', scheme: '', system: true, china: true },
  { bundleName: 'com.huawei.hmsapp.totemweather', label: '天气', scheme: '', system: true, china: true },
  { bundleName: 'com.ohos.contacts', label: '联系人', scheme: '', system: true, china: true },
  { bundleName: 'com.ohos.mms', label: '信息', scheme: '', system: true, china: true },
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
    const others: AppEntry[] = [];
    for (const app of BUILT_IN_OHOS_APPS) {
      if (app.bundleName === ownBundleName) {
        continue;
      }
      const entry = toAppEntry(app);
      let isDetected = false;
      if (app.scheme.length > 0) {
        try {
          isDetected = bundleManager.canOpenLink(`${app.scheme}://`);
        } catch (_) {
        }
      }
      if (isDetected) {
        detected.push(entry);
      } else {
        others.push(entry);
      }
    }
    return JSON.stringify(detected.concat(others));
  }

  static getPackageLabel(bundleName: string): string | null {
    for (const app of BUILT_IN_OHOS_APPS) {
      if (app.bundleName === bundleName) {
        return app.label;
      }
    }
    return null;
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
