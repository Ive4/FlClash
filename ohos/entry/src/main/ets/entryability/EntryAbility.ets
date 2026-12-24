import AbilityConstant from '@ohos.app.ability.AbilityConstant';
import Want from '@ohos.app.ability.Want';
import { FlutterAbility, FlutterEngine } from '@ohos/flutter_ohos';
import vpnBridge from 'libflclash_vpn.so';
import { FilePickerPlugin } from '../plugins/FilePickerPlugin';
import { GeneratedPluginRegistrant } from '../plugins/GeneratedPluginRegistrant';
import { SystemPlugins } from '../plugins/SystemPlugins';
import { VpnPlugin } from '../plugins/VpnPlugin';

export default class EntryAbility extends FlutterAbility {
  private vpnPlugin: VpnPlugin | null = null;
  private filePickerPlugin: FilePickerPlugin | null = null;
  private systemPlugins: SystemPlugins | null = null;
  private launchUri: string = '';

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    super.onCreate(want, launchParam);
    if (want.uri) {
      this.launchUri = want.uri;
    }
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    super.onNewWant(want, launchParam);
    if (want.uri) {
      this.systemPlugins?.pushLink(want.uri);
    }
  }

  configureFlutterEngine(flutterEngine: FlutterEngine): void {
    super.configureFlutterEngine(flutterEngine);
    GeneratedPluginRegistrant.registerWith(flutterEngine);
    this.vpnPlugin = new VpnPlugin(this.context, flutterEngine);
    this.filePickerPlugin = new FilePickerPlugin(this.context, flutterEngine);
    this.systemPlugins = new SystemPlugins(this.context, flutterEngine);
    if (this.launchUri.length > 0) {
      this.systemPlugins.pushLink(this.launchUri);
      this.launchUri = '';
    }
  }

  onDestroy(): void {
    this.vpnPlugin?.dispose();
    this.filePickerPlugin?.dispose();
    this.systemPlugins?.dispose();
    this.vpnPlugin = null;
    this.filePickerPlugin = null;
    this.systemPlugins = null;
    vpnBridge.stopCore();
    super.onDestroy();
  }
}
