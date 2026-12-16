import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// Saving and opening files with the phone's own file dialogs. Tests replace
/// the two functions.
class AppFiles {
  static Future<bool> Function(String name, Uint8List bytes) save = _save;
  static Future<(String, Uint8List)?> Function() open = _open;

  static Future<bool> saveText(String name, String text) =>
      save(name, Uint8List.fromList(utf8.encode(text)));

  /// The picked file's text, or null when cancelled.
  static Future<String?> openText() async {
    final f = await open();
    return f == null ? null : utf8.decode(f.$2, allowMalformed: true);
  }

  static Future<bool> _save(String name, Uint8List bytes) async =>
      await FilePicker.platform.saveFile(fileName: name, bytes: bytes) != null;

  static Future<(String, Uint8List)?> _open() async {
    final r = await FilePicker.platform.pickFiles(withData: true);
    final f = r?.files.firstOrNull;
    return f?.bytes == null ? null : (f!.name, f.bytes!);
  }
}
