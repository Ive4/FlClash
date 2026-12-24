import fs from '@ohos.file.fs';

export interface PersistedVpnState {
  running: boolean;
  recoverable: boolean;
  startedAt: number;
  lastError: string;
}

const DEFAULT_STATE: PersistedVpnState = {
  running: false,
  recoverable: false,
  startedAt: 0,
  lastError: '',
};

export class VpnState {
  private static statePath(filesDir: string): string {
    return `${filesDir}/vpn-state.json`;
  }

  static startConfigPath(tempDir: string): string {
    return `${tempDir}/vpn-start.json`;
  }

  static read(filesDir: string): PersistedVpnState {
    const path = VpnState.statePath(filesDir);
    try {
      if (!fs.accessSync(path)) {
        return {
          running: DEFAULT_STATE.running,
          recoverable: DEFAULT_STATE.recoverable,
          startedAt: DEFAULT_STATE.startedAt,
          lastError: DEFAULT_STATE.lastError,
        };
      }
      const raw = fs.readTextSync(path);
      const parsed = JSON.parse(raw) as Partial<PersistedVpnState>;
      return {
        running: parsed.running === true,
        recoverable: parsed.recoverable === true,
        startedAt: typeof parsed.startedAt === 'number' ? parsed.startedAt : 0,
        lastError: typeof parsed.lastError === 'string' ? parsed.lastError : '',
      };
    } catch (_) {
      return {
        running: DEFAULT_STATE.running,
        recoverable: DEFAULT_STATE.recoverable,
        startedAt: DEFAULT_STATE.startedAt,
        lastError: DEFAULT_STATE.lastError,
      };
    }
  }

  static write(filesDir: string, state: PersistedVpnState): void {
    const path = VpnState.statePath(filesDir);
    try {
      const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, JSON.stringify(state));
      } finally {
        fs.closeSync(file);
      }
    } catch (_) {
    }
  }

  static writeStartConfig(tempDir: string, jsonText: string): void {
    const path = VpnState.startConfigPath(tempDir);
    const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      fs.writeSync(file.fd, jsonText);
    } finally {
      fs.closeSync(file);
    }
  }

  static readStartConfig(tempDir: string): string {
    const path = VpnState.startConfigPath(tempDir);
    try {
      if (fs.accessSync(path)) {
        return fs.readTextSync(path);
      }
    } catch (_) {
    }
    return '';
  }
}
