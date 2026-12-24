import fs from '@ohos.file.fs';
import hilog from '@ohos.hilog';

const LOG_DOMAIN = 0x3200;
const LOG_TAG = 'FlClashDiag';
const MAX_LINES = 200;
const MAX_FILE_BYTES = 65536;

export class DiagnosticLog {
  private static lines: string[] = [];

  static append(filesDir: string, message: string): void {
    const entry = `${new Date().toISOString()} ${message}`;
    hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s', entry);
    DiagnosticLog.lines.push(entry);
    if (DiagnosticLog.lines.length > MAX_LINES) {
      DiagnosticLog.lines.splice(0, DiagnosticLog.lines.length - MAX_LINES);
    }
    const filePath = `${filesDir}/ohos-diag.log`;
    try {
      let existing = '';
      if (fs.accessSync(filePath)) {
        const stat = fs.statSync(filePath);
        if (stat.size > MAX_FILE_BYTES) {
          fs.unlinkSync(filePath);
        } else {
          existing = fs.readTextSync(filePath);
        }
      }
      const next = existing.length > 0 ? `${existing}\n${entry}` : entry;
      const file = fs.openSync(filePath, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, next);
      } finally {
        fs.closeSync(file);
      }
    } catch (_) {
    }
  }

  static readAll(filesDir: string): string {
    const filePath = `${filesDir}/ohos-diag.log`;
    try {
      if (fs.accessSync(filePath)) {
        return fs.readTextSync(filePath);
      }
    } catch (_) {
    }
    return DiagnosticLog.lines.join('\n');
  }
}
