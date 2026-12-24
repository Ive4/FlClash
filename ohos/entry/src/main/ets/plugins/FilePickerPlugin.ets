import common from '@ohos.app.ability.common';
import fs from '@ohos.file.fs';
import picker from '@ohos.file.picker';
import {
  FlutterEngine,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

const FILE_PICKER_CHANNEL = 'com.follow.clash/file_picker';

export class FilePickerPlugin implements MethodCallHandler {
  private context: common.UIAbilityContext;
  private channel: MethodChannel;

  constructor(context: common.UIAbilityContext, flutterEngine: FlutterEngine) {
    this.context = context;
    this.channel = new MethodChannel(flutterEngine.dartExecutor.getBinaryMessenger(), FILE_PICKER_CHANNEL);
    this.channel.setMethodCallHandler(this);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'pickFile') {
      void this.handlePick(result);
    } else if (call.method === 'saveFile') {
      void this.handleSave(call, result);
    } else {
      result.notImplemented();
    }
  }

  private async handlePick(result: MethodResult): Promise<void> {
    try {
      const docPicker = new picker.DocumentViewPicker(this.context);
      const uris = await docPicker.select({ maxSelectNumber: 1 });
      if (uris.length === 0) {
        result.success(null);
        return;
      }
      const sourceUri = uris[0];
      const segments = sourceUri.split('/');
      const rawName = segments.length > 0 ? decodeURIComponent(segments[segments.length - 1]) : 'picked_file';
      const safeName = rawName.length > 0 ? rawName : 'picked_file';
      const destPath = `${this.context.tempDir}/pick_${Date.now()}_${safeName}`;
      const srcFile = fs.openSync(sourceUri, fs.OpenMode.READ_ONLY);
      const dstFile = fs.openSync(destPath, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        fs.copyFileSync(srcFile.fd, dstFile.fd);
      } finally {
        fs.closeSync(srcFile);
        fs.closeSync(dstFile);
      }
      const stat = fs.statSync(destPath);
      const payload = new Map<string, Object>();
      payload.set('name', safeName);
      payload.set('path', destPath);
      payload.set('size', stat.size);
      result.success(payload);
    } catch (error) {
      result.error('PICK_FAILED', String(error), null);
    }
  }

  private async handleSave(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      const fileName = (call.argument('fileName') as string) ?? 'export.bin';
      const bytes = call.argument('bytes') as Uint8Array;
      const docPicker = new picker.DocumentViewPicker(this.context);
      const uris = await docPicker.save({ newFileNames: [fileName] });
      if (uris.length === 0) {
        result.success(null);
        return;
      }
      const targetUri = uris[0];
      const file = fs.openSync(targetUri, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        if (bytes) {
          fs.writeSync(file.fd, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
        }
      } finally {
        fs.closeSync(file);
      }
      result.success(targetUri);
    } catch (error) {
      result.error('SAVE_FAILED', String(error), null);
    }
  }

  dispose(): void {
    this.channel.setMethodCallHandler(null);
  }
}
