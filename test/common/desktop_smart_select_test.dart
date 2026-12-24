import 'package:fl_clash/common/app_proxy/desktop_smart_select.dart';
import 'package:fl_clash/models/app_proxy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('classifyDesktopApp', () {
    test('classifies FlClash and OS system processes across platforms', () {
      expect(
        classifyDesktopApp(
          name: 'FlClashCore.exe',
          path: r'C:\Program Files\FlClash\FlClashCore.exe',
        ),
        DesktopAppCategory.system,
      );
      expect(
        classifyDesktopApp(
          name: 'svchost.exe',
          path: r'C:\Windows\System32\svchost.exe',
        ),
        DesktopAppCategory.system,
      );
      expect(
        classifyDesktopApp(
          name: 'msedgewebview2.exe',
          path:
              r'C:\Program Files (x86)\Microsoft\EdgeWebView\msedgewebview2.exe',
        ),
        DesktopAppCategory.system,
      );
      expect(
        classifyDesktopApp(
          name: 'WindowServer',
          path:
              '/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer',
        ),
        DesktopAppCategory.system,
      );
      expect(
        classifyDesktopApp(name: 'systemd', path: '/usr/lib/systemd/systemd'),
        DesktopAppCategory.system,
      );
      expect(
        classifyDesktopApp(
          name: 'WindowsPackageManagerServer.exe',
          path:
              r'C:\Program Files\WindowsApps\Microsoft.DesktopAppInstaller_1.0\WindowsPackageManagerServer.exe',
        ),
        DesktopAppCategory.system,
      );
    });

    test('classifies China domestic apps across Windows, macOS, and Linux', () {
      expect(
        classifyDesktopApp(
          name: 'WeChat.exe',
          path: r'C:\Program Files\Tencent\WeChat\WeChat.exe',
        ),
        DesktopAppCategory.china,
      );
      expect(
        classifyDesktopApp(
          name: 'WeChat',
          path: '/Applications/WeChat.app/Contents/MacOS/WeChat',
        ),
        DesktopAppCategory.china,
      );
      expect(
        classifyDesktopApp(
          name: 'baidunetdisk',
          path: '/opt/baidunetdisk/baidunetdisk',
        ),
        DesktopAppCategory.china,
      );
      expect(
        classifyDesktopApp(
          name: '360chrome.exe',
          path: r'C:\Program Files\360\360Chrome\360chrome.exe',
        ),
        DesktopAppCategory.china,
      );
      expect(
        classifyDesktopApp(
          name: 'et.exe',
          path: r'C:\Users\demo\AppData\Local\Kingsoft\WPS Office\et.exe',
        ),
        DesktopAppCategory.china,
      );
    });

    test('classifies global apps and lets global override China paths', () {
      expect(
        classifyDesktopApp(
          name: 'chrome.exe',
          path: r'C:\Program Files\Google\Chrome\Application\chrome.exe',
        ),
        DesktopAppCategory.global,
      );
      expect(
        classifyDesktopApp(
          name: 'msedge.exe',
          path: r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
        ),
        DesktopAppCategory.global,
      );
      expect(
        classifyDesktopApp(
          name: 'Telegram',
          path: '/Applications/Telegram.app/Contents/MacOS/Telegram',
        ),
        DesktopAppCategory.global,
      );
      expect(
        classifyDesktopApp(name: 'code', path: '/usr/share/code/code'),
        DesktopAppCategory.global,
      );
      expect(
        classifyDesktopApp(
          name: 'VALORANT.exe',
          path: r'D:\Tencent\Riot Games\VALORANT\VALORANT.exe',
        ),
        DesktopAppCategory.global,
      );
      expect(
        classifyDesktopApp(
          name: 'Discord.exe',
          path: r'D:\Tencent\Discord\Discord.exe',
        ),
        DesktopAppCategory.global,
      );
    });

    test(
      'returns unknown for unrecognized tools and avoids short-stem leaks',
      () {
        expect(
          classifyDesktopApp(
            name: 'mycustomtool.exe',
            path: r'D:\Tools\mycustomtool.exe',
          ),
          DesktopAppCategory.unknown,
        );
        expect(
          classifyDesktopApp(name: 'et.exe', path: r'D:\Tools\et.exe'),
          DesktopAppCategory.unknown,
        );
        expect(
          classifyDesktopApp(
            name: 'searcher.exe',
            path: r'D:\Tools\searcher.exe',
          ),
          DesktopAppCategory.unknown,
        );
      },
    );
  });

  test('shouldSmartSelectChina follows mode and target', () {
    expect(
      shouldSmartSelectChina(
        mode: AppProxyMode.blacklist,
        target: AppProxyTarget.followTarget,
      ),
      isTrue,
    );
    expect(
      shouldSmartSelectChina(
        mode: AppProxyMode.rules,
        target: AppProxyTarget.directTarget,
      ),
      isTrue,
    );
    expect(
      shouldSmartSelectChina(
        mode: AppProxyMode.rules,
        target: AppProxyTarget.followTarget,
      ),
      isFalse,
    );
    expect(
      shouldSmartSelectChina(
        mode: AppProxyMode.rules,
        target: AppProxyTarget.group('Proxy'),
      ),
      isFalse,
    );
    expect(
      shouldSmartSelectChina(
        mode: AppProxyMode.rules,
        target: AppProxyTarget.rejectTarget,
      ),
      isFalse,
    );
    expect(
      shouldSmartSelectChina(
        mode: AppProxyMode.whitelist,
        target: AppProxyTarget.directTarget,
      ),
      isFalse,
    );
  });

  test(
    'matchesDesktopSmartSelect filters system, china, global, and recent',
    () {
      expect(
        matchesDesktopSmartSelect(
          name: 'svchost.exe',
          path: r'C:\Windows\System32\svchost.exe',
          fromRecentConnections: true,
          selectChina: true,
        ),
        isFalse,
      );
      expect(
        matchesDesktopSmartSelect(
          name: 'svchost.exe',
          path: r'C:\Windows\System32\svchost.exe',
          fromRecentConnections: true,
          selectChina: false,
        ),
        isFalse,
      );
      expect(
        matchesDesktopSmartSelect(
          name: 'WeChat.exe',
          fromRecentConnections: false,
          selectChina: true,
        ),
        isTrue,
      );
      expect(
        matchesDesktopSmartSelect(
          name: 'WeChat.exe',
          fromRecentConnections: true,
          selectChina: false,
        ),
        isFalse,
      );
      expect(
        matchesDesktopSmartSelect(
          name: 'chrome.exe',
          fromRecentConnections: false,
          selectChina: false,
        ),
        isTrue,
      );
      expect(
        matchesDesktopSmartSelect(
          name: 'mycustomtool.exe',
          fromRecentConnections: true,
          selectChina: false,
        ),
        isTrue,
      );
      expect(
        matchesDesktopSmartSelect(
          name: 'mycustomtool.exe',
          fromRecentConnections: false,
          selectChina: false,
        ),
        isFalse,
      );
      expect(
        matchesDesktopSmartSelect(
          name: 'mycustomtool.exe',
          fromRecentConnections: true,
          selectChina: true,
        ),
        isFalse,
      );
    },
  );
}
