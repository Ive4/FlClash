import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'app_localizations.dart';
import 'constant.dart';
import 'exception.dart';
import 'file.dart';
import 'link.dart';
import 'path.dart';
import 'system.dart';

const _filePickerChannel = MethodChannel('$packageName/file_picker');

final class _OhosPlatformFile extends PlatformFile {
  final String _name;
  final String _path;
  final int? _size;

  _OhosPlatformFile({required String name, required String path, int? size})
    : _name = name,
      _path = path,
      _size = size;

  @override
  String get name => _name;

  @override
  Uri get uri => Uri.file(_path);

  @override
  XFile get xFile => XFile(_path, name: _name, length: _size);

  @override
  int? lengthSync() => _size;

  @override
  Future<int?> length() async {
    if (_size != null) return _size;
    final file = File(_path);
    return await file.exists() ? file.length() : null;
  }

  @override
  Future<Uint8List> readAsBytes() => File(_path).readAsBytes();

  @override
  Stream<Uint8List> readAsByteStream() =>
      File(_path).openRead().map(Uint8List.fromList);
}

class Picker {
  Future<PlatformFile?> pickerFile() async {
    if (system.isOhos) {
      final result = await _filePickerChannel.invokeMapMethod<String, Object?>(
        'pickFile',
      );
      final path = result?['path'] as String?;
      if (path == null || path.isEmpty) {
        return null;
      }
      final name = (result?['name'] as String?) ?? File(path).uri.pathSegments.last;
      final size = result?['size'] as int?;
      return _OhosPlatformFile(name: name, path: path, size: size);
    }
    return FilePicker.pickFile(initialDirectory: await appPath.downloadDirPath);
  }

  Future<Uri?> saveFile(String fileName, Uint8List bytes) async {
    if (system.isOhos) {
      final path = await _filePickerChannel.invokeMethod<String>('saveFile', {
        'fileName': fileName,
        'bytes': bytes,
      });
      return path == null || path.isEmpty ? null : Uri.parse(path);
    }
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      initialDirectory: await appPath.downloadDirPath,
      bytes: bytes,
    );
    if (!system.isAndroid && uri != null && uri.scheme == 'file') {
      final file = File(uri.toFilePath());
      await file.safeWriteAsBytes(bytes);
    }
    return uri;
  }

  Future<Uri?> saveFileWithPath(String fileName, String localPath) async {
    final localFile = File(localPath);
    if (!await localFile.exists()) {
      await localFile.create(recursive: true);
    }
    final bytes = await localFile.readAsBytes();
    final uri = system.isOhos
        ? await saveFile(fileName, bytes)
        : await FilePicker.saveFile(
            fileName: fileName,
            initialDirectory: await appPath.downloadDirPath,
            bytes: bytes,
          );
    await localFile.safeDelete();
    return uri;
  }

  Future<String?> pickerConfigQRCode() async {
    final xFile = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (xFile == null) {
      return null;
    }
    // Not through a throwaway MobileScannerController: disposing one clears
    // the platform scan window of a scanner page that is still open.
    final capture = await MobileScannerPlatform.instance.analyzeImage(
      xFile.path,
      formats: const [BarcodeFormat.qrCode],
    );
    final url = profileUrlFromQrCodes(
      capture?.barcodes.map((barcode) => barcode.rawValue) ?? const [],
    );
    if (url == null) {
      throw MessageException(currentAppLocalizations.pleaseUploadValidQrcode);
    }
    return url;
  }
}

extension PlatformFileExt on PlatformFile {
  Future<Uint8List> readBytes() {
    return readAsBytes();
  }
}

final picker = Picker();
