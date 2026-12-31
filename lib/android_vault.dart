import 'dart:io';

import 'package:flutter/services.dart';

import 'core/vault_files.dart';

/// The picked folder isn't in the phone's own storage, for example Drive.
class NotOnDevice implements Exception {
  const NotOnDevice();
}

/// No app on the phone opens Obsidian links.
class NoObsidian implements Exception {
  const NoObsidian();
}

/// The vault folder on Android. See Vault.kt and MainActivity.kt.
class AndroidVault implements VaultFiles {
  const AndroidVault(this.id, this.name);

  /// Android's address for the folder.
  @override
  final String id;
  final String name;

  static const _channel = MethodChannel('handle/vault');

  /// The remembered folder, or null.
  static Future<AndroidVault?> saved() => _folder('folder');

  /// Shows Android's folder picker. Null if the user cancelled.
  static Future<AndroidVault?> pick() => _folder('pick');

  static Future<AndroidVault?> _folder(String method) async {
    final found = await _call<List<Object?>>(method);
    return found == null
        ? null
        : AndroidVault(found[0]! as String, found[1]! as String);
  }

  static Future<Directory> backupDir() async =>
      Directory((await _call<String>('backupDir'))!);

  @override
  Future<List<NoteStat>> list() async {
    final [paths as List, times as List, sizes as List] =
        (await _call<List<Object?>>('list', {'folder': id}))!;
    return [
      for (var i = 0; i < paths.length; i++)
        NoteStat(paths[i] as String, times[i] as int, sizes[i] as int),
    ];
  }

  @override
  Future<Uint8List> read(String path) async =>
      (await _call<Uint8List>('read', {'folder': id, 'path': path}))!;

  @override
  Future<Uint8List> peek(String path) async =>
      (await _call<Uint8List>('peek', {'folder': id, 'path': path}))!;

  /// Whether Handle may read quickly. Null if this Android has no such switch.
  static Future<bool?> allFiles() => _call<bool>('allFiles');

  /// Opens Android's switch for it.
  static Future<void> allowAllFiles() => _call('allowAllFiles');

  /// Calls [changed] with the path of each note that any app changes, or null if
  /// it could be anything. Only works while [allFiles] is on.
  static void listen(void Function(String? path)? changed) =>
      _channel.setMethodCallHandler(
        changed == null
            ? null
            : (call) async {
                if (call.method == 'changed') {
                  changed(call.arguments as String?);
                }
              },
      );

  @override
  Future<void> write(
    String path,
    Uint8List bytes, {
    required Uint8List expected,
  }) => _call('write', {
    'folder': id,
    'path': path,
    'bytes': bytes,
    'expected': expected,
  });

  @override
  Future<void> create(String path) =>
      _call('create', {'folder': id, 'path': path});

  /// Shows a note in Obsidian. Throws [NoObsidian] if it isn't installed.
  Future<void> openInObsidian(String path) =>
      _call('open', {'folder': id, 'path': path});

  /// Asks where to save a new file. False if the user cancelled.
  static Future<bool> saveCopy(String name, Uint8List bytes) async =>
      (await _call<bool>('saveCopy', {'name': name, 'bytes': bytes}))!;

  static Future<T?> _call<T>(String method, [Map<String, Object>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw switch (e.code) {
        'lost' => const VaultLost(),
        'missing' => NoteMissing('${args?['path']}'),
        'changed' => const NoteChanged(),
        'noObsidian' => const NoObsidian(),
        'notOnDevice' => const NotOnDevice(),
        _ => e,
      };
    }
  }
}
