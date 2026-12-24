import Want from '@ohos.app.ability.Want';
import VpnExtensionAbility from '@ohos.app.ability.VpnExtensionAbility';
import fs from '@ohos.file.fs';
import vpnExtension from '@ohos.net.vpnExtension';
import vpnBridge from 'libflclash_vpn.so';
import { DiagnosticLog } from './DiagnosticLog';
import { VpnState } from './VpnState';

interface AccessControlPayload {
  enable: boolean;
  mode: string;
  acceptList: string[];
  rejectList: string[];
}

interface VpnStartConfig {
  fdSockPath: string;
  ownBundleName: string;
  ipv4Address: string;
  ipv6Address?: string;
  ipv6: boolean;
  dns: string[];
  routes: string[];
  mtu: number;
  accessControl: AccessControlPayload;
}

function parseLinkAddress(cidr: string, family: number): vpnExtension.LinkAddress {
  const parts = cidr.split('/');
  const address = parts[0].trim();
  const defaultPrefix = family === 2 ? 126 : 30;
  const prefixLength = parts.length > 1 ? Number.parseInt(parts[1].trim(), 10) : defaultPrefix;
  return {
    address: {
      address: address,
      family: family,
    },
    prefixLength: Number.isFinite(prefixLength) ? prefixLength : defaultPrefix,
  };
}

function parseRouteInfo(cidr: string): vpnExtension.RouteInfo {
  const isIpv6 = cidr.includes(':');
  const family = isIpv6 ? 2 : 1;
  const parts = cidr.split('/');
  const address = parts[0].trim();
  const defaultPrefix = isIpv6 ? 128 : 32;
  const prefixLength = parts.length > 1 ? Number.parseInt(parts[1].trim(), 10) : defaultPrefix;
  const resolvedPrefix = Number.isFinite(prefixLength) ? prefixLength : defaultPrefix;
  return {
    interface: 'vpn-tun',
    destination: {
      address: {
        address: address,
        family: family,
      },
      prefixLength: resolvedPrefix,
    },
    gateway: {
      address: isIpv6 ? '::' : '0.0.0.0',
      family: family,
    },
    hasGateway: false,
    isDefaultRoute: resolvedPrefix === 0,
  };
}

export default class FlClashVpnAbility extends VpnExtensionAbility {
  private vpnConnection: vpnExtension.VpnConnection | null = null;
  private tunFd: number = -1;

  onCreate(want: Want): void {
    void this.setupVpn(want);
  }

  private async setupVpn(want: Want): Promise<void> {
    const filesDir = this.context.filesDir;
    const tempDir = this.context.tempDir;
    try {
      const paramJson = want.parameters && typeof want.parameters['configJson'] === 'string'
        ? want.parameters['configJson'] as string
        : '';
      const rawJson = paramJson.length > 0 ? paramJson : VpnState.readStartConfig(tempDir);
      if (rawJson.length === 0) {
        throw new Error('missing VPN start config');
      }
      const cfg = JSON.parse(rawJson) as VpnStartConfig;
      if (this.vpnConnection !== null) {
        await this.destroyConnection();
      }
      const addresses: vpnExtension.LinkAddress[] = [parseLinkAddress(cfg.ipv4Address, 1)];
      if (cfg.ipv6 && cfg.ipv6Address && cfg.ipv6Address.length > 0) {
        addresses.push(parseLinkAddress(cfg.ipv6Address, 2));
      }
      const routes: vpnExtension.RouteInfo[] = [];
      for (const route of cfg.routes) {
        const trimmed = route.trim();
        if (trimmed.length === 0 || (!cfg.ipv6 && trimmed.includes(':'))) {
          continue;
        }
        routes.push(parseRouteInfo(trimmed));
      }
      if (routes.length === 0) {
        routes.push(parseRouteInfo('0.0.0.0/0'));
        if (cfg.ipv6) {
          routes.push(parseRouteInfo('::/0'));
        }
      }
      const mtu = Math.min(1500, Math.max(576, cfg.mtu > 0 ? cfg.mtu : 1500));
      const vpnConfig: vpnExtension.VpnConfig = {
        addresses: addresses,
        routes: routes,
        dnsAddresses: cfg.dns,
        mtu: mtu,
        isIPv4Accepted: true,
        isIPv6Accepted: cfg.ipv6,
        isBlocking: false,
      };
      const own = cfg.ownBundleName;
      if (cfg.accessControl.enable && cfg.accessControl.mode === 'acceptSelected') {
        const trusted: string[] = [];
        for (const pkg of cfg.accessControl.acceptList) {
          if (pkg !== own && pkg.length > 0 && !trusted.includes(pkg)) {
            trusted.push(pkg);
          }
        }
        if (trusted.length > 0) {
          vpnConfig.trustedApplications = trusted;
        } else {
          vpnConfig.blockedApplications = [own];
        }
      } else {
        const blocked: string[] = [own];
        if (cfg.accessControl.enable) {
          for (const pkg of cfg.accessControl.rejectList) {
            if (pkg !== own && pkg.length > 0 && !blocked.includes(pkg)) {
              blocked.push(pkg);
            }
          }
        }
        vpnConfig.blockedApplications = blocked;
      }

      const connection = vpnExtension.createVpnConnection(this.context);
      this.vpnConnection = connection;
      const tunFd = await connection.create(vpnConfig);
      this.tunFd = tunFd;
      try {
        await connection.protectProcessNet();
      } catch (protectError) {
        DiagnosticLog.append(filesDir, `protectProcessNet skipped: ${String(protectError)}`);
      }
      const rc = vpnBridge.sendTunFd(cfg.fdSockPath, tunFd);
      if (rc !== 0) {
        throw new Error(`sendTunFd failed: ${rc}`);
      }
      VpnState.write(filesDir, {
        running: true,
        recoverable: true,
        startedAt: Date.now(),
        lastError: '',
      });
      DiagnosticLog.append(filesDir, `FlClashVpnAbility started tunFd=${tunFd} mtu=${mtu}`);
    } catch (error) {
      const msg = String(error);
      DiagnosticLog.append(filesDir, `FlClashVpnAbility failed: ${msg}`);
      VpnState.write(filesDir, {
        running: false,
        recoverable: false,
        startedAt: 0,
        lastError: msg,
      });
      await this.destroyConnection();
    }
  }

  private async destroyConnection(): Promise<void> {
    const conn = this.vpnConnection;
    const fd = this.tunFd;
    this.vpnConnection = null;
    this.tunFd = -1;
    try {
      if (conn !== null) {
        try {
          await conn.destroy();
        } catch (_) {
        }
      }
    } finally {
      if (fd >= 0) {
        try {
          fs.closeSync(fd);
        } catch (_) {
        }
      }
    }
  }

  onDestroy(): void {
    const filesDir = this.context.filesDir;
    const previous = VpnState.read(filesDir);
    VpnState.write(filesDir, {
      running: false,
      recoverable: previous.recoverable,
      startedAt: 0,
      lastError: previous.lastError,
    });
    DiagnosticLog.append(filesDir, 'FlClashVpnAbility destroyed');
    void this.destroyConnection();
  }
}
