import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'android_vault.dart';
import 'core/backups.dart';
import 'strings.dart';

/// The notes as they were before Handle's latest changes.
class BackupsPage extends StatefulWidget {
  const BackupsPage(this.backups, {super.key});
  final Backups backups;
  @override
  State<BackupsPage> createState() => _BackupsPageState();
}

class _BackupsPageState extends State<BackupsPage> {
  late final _recent = widget.backups.recent();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text(S.backups)),
    body: FutureBuilder(
      future: _recent,
      builder: (context, found) {
        if (found.hasError) return const Center(child: Text(S.backupFailed));
        final list = found.data;
        if (list == null) return const SizedBox();
        return ListView(
          children: [
            ListTile(title: Text(list.isEmpty ? S.noBackups : S.aboutBackups)),
            for (final b in list)
              ListTile(
                title: Text(b.path ?? S.unknownNote),
                subtitle: Text(S.beforeChange(b.time)),
                onTap: () => _open(b),
              ),
          ],
        );
      },
    ),
  );

  Future<void> _open(Backup backup) async {
    try {
      final bytes = await backup.read();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(backup.path ?? S.unknownNote),
          content: SingleChildScrollView(
            child: SelectableText(utf8.decode(bytes, allowMalformed: true)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text(S.close),
            ),
            FilledButton(
              onPressed: () async {
                String? message;
                try {
                  final name = S.backupName(backup.path, backup.time);
                  if (await AndroidVault.saveCopy(name, bytes)) {
                    message = S.copySaved;
                  }
                } catch (_) {
                  message = S.copyFailed;
                }
                if (context.mounted && message != null) {
                  Navigator.pop(context);
                  _say(message);
                }
              },
              child: const Text(S.saveCopy),
            ),
          ],
        ),
      );
    } catch (_) {
      _say(S.backupFailed);
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
