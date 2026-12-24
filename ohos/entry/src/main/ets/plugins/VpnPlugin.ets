import common from '@ohos.app.ability.common';
import Want from '@ohos.app.ability.Want';
import vpnExtension from '@ohos.net.vpnExtension';
import vpnBridge from 'libflclash_vpn.so';
import {
  FlutterEngine,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';
import { BackgroundTransfer } from '../vpn/BackgroundTransfer';
import { DiagnosticLog } from '../vpn/DiagnosticLog';
import { VpnState } from '../vpn/VpnState';

const VPN_CHANNEL = 'com.follow.clash/vpn';

export class VpnPlugin implements MethodCallHandler {
  private context: common.UIAbilityContext;
  private channel: MethodChannel;
  private transfer: BackgroundTransfer;
  private vpnActive: boolean = false;

  constructor(context: common.UIAbilityContext, flutterEngine: FlutterEngine) {
    this.context = context;
    this.transfer = new BackgroundTransfer(context);
    this.channel = new MethodChannel(flutterEngine.dartExecutor.getBinaryMessenger(), VPN_CHANNEL);
    this.channel.setMethodCallHandler(this);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'startCore':
        this.handleStartCore(call, result);
        break;
      case 'stopCore':
        vpnBridge.stopCore();
        result.success(null);
        break;
      case 'start':
        void this.handleStartVpn(call, result);
        break;
      case 'stop':
        void this.handleStopVpn(result);
        break;
      case 'isRunning':
        result.success(this.vpnActive && VpnState.read(this.context.filesDir).running);
        break;
      case 'canRecover':
        result.success(VpnState.read(this.context.filesDir).recoverable);
        break;
      case 'updateTransfer':
        this.transfer.update();
        result.success(null);
        break;
      case 'diagnostic':
        DiagnosticLog.append(this.context.filesDir, (call.argument('message') as string) ?? '');
        result.success(null);
        break;
      case 'diagnostics':
        result.success(DiagnosticLog.readAll(this.context.filesDir));
        break;
      default:
        result.notImplemented();
        break;
    }
  }

  private handleStartCore(call: MethodCall, result: MethodResult): void {
    const socketPath = (call.argument('socketPath') as string) ?? '';
    const token = (call.argument('token') as string) ?? '';
    const ctlPath = (call.argument('ctlPath') as string) ?? '';
    const rc = vpnBridge.startCore(socketPath, token, ctlPath);
    if (rc !== 0) {
      DiagnosticLog.append(this.context.filesDir, `startCore failed rc=${rc}`);
      result.error('CORE_START_FAILED', `startCore returned ${rc}`, rc);
      return;
    }
    const info = vpnBridge.getListenInfo();
    const reply = new Map<string, Object>();
    reply.set('socketPath', info.socketPath);
    reply.set('token', info.token);
    reply.set('ctlPath', info.ctlPath);
    DiagnosticLog.append(this.context.filesDir, `startCore ready sock=${info.socketPath}`);
    result.success(reply);
  }

  private async handleStartVpn(call: MethodCall, result: MethodResult): Promise<void> {
    const filesDir = this.context.filesDir;
    const tempDir = this.context.tempDir;
    const fdSockPath = `${tempDir}/f-${Date.now()}.sock`;
    try {
      const prepRc = vpnBridge.prepareFdReceiver(fdSockPath);
      if (prepRc !== 0) {
        throw new Error(`prepareFdReceiver failed: ${prepRc}`);
      }
      await this.transfer.start();
      const accessArg = call.argument('accessControl') as Map<string, Object> | undefined;
      const accessObj: Record<string, Object> = {
        'enable': accessArg ? Boolean(accessArg.get('enable')) : false,
        'mode': accessArg && typeof accessArg.get('mode') === 'string'
          ? accessArg.get('mode') as string
          : 'rejectSelected',
        'acceptList': accessArg && Array.isArray(accessArg.get('acceptList'))
          ? accessArg.get('acceptList') as string[]
          : [],
        'rejectList': accessArg && Array.isArray(accessArg.get('rejectList'))
          ? accessArg.get('rejectList') as string[]
          : [],
      };
      const cfgObj: Record<string, Object> = {
        'fdSockPath': fdSockPath,
        'ownBundleName': this.context.abilityInfo.bundleName,
        'ipv4Address': (call.argument('ipv4Address') as string) ?? '172.19.0.1/30',
        'ipv6Address': (call.argument('ipv6Address') as string) ?? '',
        'ipv6': Boolean(call.argument('ipv6')),
        'dns': (call.argument('dns') as string[]) ?? ['172.19.0.2'],
        'routes': (call.argument('routes') as string[]) ?? ['0.0.0.0/0'],
        'mtu': (call.argument('mtu') as number) ?? 1500,
        'accessControl': accessObj,
      };
      const configJson = JSON.stringify(cfgObj);
      VpnState.writeStartConfig(tempDir, configJson);
      VpnState.write(filesDir, {
        running: false,
        recoverable: true,
        startedAt: 0,
        lastError: '',
      });
      const want: Want = {
        bundleName: this.context.abilityInfo.bundleName,
        abilityName: 'FlClashVpnAbility',
        parameters: {
          'configJson': configJson,
        },
      };
      const handlePromise = vpnBridge.waitForAdoptedFd(30000);
      handlePromise.catch(() => {});
      await vpnExtension.startVpnExtensionAbility(want);
      const handle = await handlePromise;
      this.vpnActive = true;
      const reply = new Map<string, Object>();
      reply.set('handle', handle);
      result.success(reply);
    } catch (error) {
      vpnBridge.cancelFdReceiver();
      this.vpnActive = false;
      VpnState.write(filesDir, {
        running: false,
        recoverable: false,
        startedAt: 0,
        lastError: String(error),
      });
      await this.transfer.stop();
      DiagnosticLog.append(filesDir, `startVpn failed: ${String(error)}`);
      result.error('VPN_START_FAILED', String(error), null);
    }
  }

  private async handleStopVpn(result: MethodResult): Promise<void> {
    const filesDir = this.context.filesDir;
    vpnBridge.cancelFdReceiver();
    vpnBridge.stopTun();
    this.vpnActive = false;
    VpnState.write(filesDir, {
      running: false,
      recoverable: false,
      startedAt: 0,
      lastError: '',
    });
    const want: Want = {
      bundleName: this.context.abilityInfo.bundleName,
      abilityName: 'FlClashVpnAbility',
    };
    try {
      await vpnExtension.stopVpnExtensionAbility(want);
    } catch (error) {
      DiagnosticLog.append(filesDir, `stopVpnExtensionAbility skipped: ${String(error)}`);
    }
    await this.transfer.stop();
    DiagnosticLog.append(filesDir, 'VPN stopped by host');
    result.success(null);
  }

  dispose(): void {
    this.channel.setMethodCallHandler(null);
    void this.transfer.stop();
  }
}
