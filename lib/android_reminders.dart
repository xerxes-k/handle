import 'dart:io';

import 'package:flutter/services.dart';

import 'android_vault.dart';
import 'core/backups.dart';
import 'core/due_reminders.dart';
import 'core/links.dart';
import 'core/note.dart';
import 'core/vault.dart';
import 'strings.dart';

typedef ReminderState = ({
  /// Whether any reminder is still to come.
  bool any,

  /// False if Android won't show them.
  bool allowed,
});

/// Notifications for the reminders in the notes. See Reminders.kt.
abstract final class AndroidReminders {
  static const _channel = MethodChannel('handle/reminders');

  /// Keeps the wording for the notifications.
  static Future<void> start() => _channel.invokeMethod('start', {
    'channel': S.reminders,
    'lost': S.reminderLost,
  });

  /// Shows what is due in [vault], as last read, and plans what is to come.
  static Future<ReminderState> check(Vault vault, DateTime now) async {
    while (true) {
      final [version, shown as List, plan as List, allowed] = (await _channel
          .invokeMethod<List<Object?>>('state'))!;
      final todos = vault.todos;
      final result = checkReminders(
        todos,
        vault.events,
        now,
        shown: shown.cast(),
        plan: plan.cast(),
        unreadable: vault.unreadable,
      );
      // While Android shows nothing, they stay due.
      final show = allowed! as bool ? result.show : const [];
      final hidden = {
        if (allowed == false)
          for (final (:key, item: _) in result.show) key,
      };
      final saved = await _channel.invokeMethod<bool>('save', {
        'version': version,
        'shown': [
          for (final key in result.shown)
            if (!hidden.contains(key)) key,
        ],
        'plan': result.plan,
        'lost': result.lost,
        'show': [
          for (final (:key, :item) in show)
            {'key': key, 'title': _title(item, vault), 'text': _about(item)},
        ],
      });
      // Otherwise the open app and a background check met. Look again.
      if (saved!) {
        return (any: result.plan.isNotEmpty, allowed: allowed as bool);
      }
    }
  }

  static String _title(Item item, Vault vault) => switch (item) {
    Event() => S.withCount(
      S.titleOf(item.parsed),
      todosOf(item, vault.todos).where((t) => !t.parsed.done).length,
    ),
    Todo() => S.todoTitle(item, vault.eventIndex),
    Memo() => item.text,
  };

  static String _about(Item item) => switch (item) {
    Event() => S.when(item.when),
    _ => item.when == null ? '' : S.due(item.when!.date),
  };

  /// The reminder that was tapped to open Handle, if not dealt with yet.
  static Future<String?> tapped() => _channel.invokeMethod<String>('tapped');

  /// Calls [onTap] when a reminder is tapped while Handle is open.
  static void listen(void Function(String key)? onTap) =>
      _channel.setMethodCallHandler(
        onTap == null
            ? null
            : (call) async {
                if (call.method == 'tapped') onTap(call.arguments as String);
              },
      );

  /// The whole work of a check with Handle closed. Only reads notes.
  static Future<void> inBackground() async {
    var fine = false;
    try {
      // After an update, Handle may not have been opened yet.
      await start();
      final folder = await AndroidVault.saved();
      if (folder != null) {
        // Reading never needs the backups.
        final vault = Vault(folder, Backups(Directory('unused')));
        await vault.scan();
        await check(vault, DateTime.now());
      }
      fine = true;
    } catch (_) {
      // Android's side says so if one was due.
    }
    await _channel.invokeMethod('done', fine);
  }
}
