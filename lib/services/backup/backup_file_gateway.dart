import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Moves backup bytes between the app and a place the user chooses.
///
/// Saving and opening go through Android's system file dialog (Storage
/// Access Framework), so no storage permission is needed. That dialog only
/// lists apps that offer it, which often leaves just Downloads, so a backup
/// can also be shared to any app (Drive, email, Quick Share…).
abstract interface class BackupFileGateway {
  /// Returns false if the user cancelled the save dialog.
  Future<bool> save(String fileName, Uint8List bytes);

  /// Opens the share sheet with the backup file. Returns false if the user
  /// closed it without picking an app.
  Future<bool> share(String fileName, Uint8List bytes);

  /// Returns null if the user cancelled the open dialog.
  Future<Uint8List?> open();
}

class FilePickerBackupFileGateway implements BackupFileGateway {
  const FilePickerBackupFileGateway();

  @override
  Future<bool> save(String fileName, Uint8List bytes) async {
    final saved = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/zip',
      dialogTitle: 'Save Groovefolio backup',
    );
    return saved != null;
  }

  @override
  Future<bool> share(String fileName, Uint8List bytes) async {
    // A private temporary folder: the receiving app reads the file through
    // a share link. Earlier backups there are cleared first.
    final folder = Directory(
      p.join((await getTemporaryDirectory()).path, 'backup_share'),
    );
    if (await folder.exists()) await folder.delete(recursive: true);
    await folder.create(recursive: true);
    final file = File(p.join(folder.path, fileName));
    await file.writeAsBytes(bytes, flush: true);
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/zip')],
        subject: 'Groovefolio backup',
        title: 'Save your Groovefolio backup',
      ),
    );
    // Some Android versions can't report the choice: count that as shared.
    return result.status != ShareResultStatus.dismissed;
  }

  @override
  Future<Uint8List?> open() async {
    // Any type: some providers (Drive, email apps) don't label zips reliably.
    // The backup service validates the contents instead.
    final file = await FilePicker.pickFile(
      dialogTitle: 'Choose a Groovefolio backup',
    );
    return file?.xFile.readAsBytes();
  }
}

final backupFileGatewayProvider = Provider<BackupFileGateway>(
  (ref) => const FilePickerBackupFileGateway(),
);
