import 'package:flutter/services.dart';

/// The morning notification, which only says that the report is ready.
/// See Report.kt.
typedef ReportState = ({
  bool on,

  /// Minutes after midnight.
  int minutes,

  /// False if Android won't show Handle's notifications.
  bool allowed,

  /// Whether Android keeps Handle from working in the background.
  bool restricted,
  bool samsung,
});

abstract final class AndroidReport {
  static const _channel = MethodChannel('handle/report');

  /// Keeps the wording for the notification, and sets the next one.
  static Future<ReportState> start({
    required String title,
    required String channel,
  }) => _state('start', {'title': title, 'channel': channel});

  static Future<ReportState> state() => _state('state');

  static Future<ReportState> set({required bool on, required int minutes}) =>
      _state('set', {'on': on, 'minutes': minutes});

  /// Asks to show notifications, the [first] time only if it wasn't asked
  /// before. Otherwise opens Android's settings if it can't be asked again.
  static Future<ReportState> ask({bool first = false}) =>
      _state('ask', {'first': first});

  /// Whether the notification was tapped, and not dealt with yet.
  static Future<bool> tapped() async =>
      await _channel.invokeMethod<bool>('tapped') ?? false;

  /// Calls [onTap] when the notification is tapped while Handle is open.
  static void listen(void Function()? onTap) => _channel.setMethodCallHandler(
    onTap == null
        ? null
        : (call) async {
            if (call.method == 'tapped') onTap();
          },
  );

  static Future<ReportState> _state(
    String method, [
    Map<String, Object>? args,
  ]) async {
    final [on, minutes, allowed, restricted, samsung] = (await _channel
        .invokeMethod<List<Object?>>(method, args))!;
    return (
      on: on! as bool,
      minutes: minutes! as int,
      allowed: allowed! as bool,
      restricted: restricted! as bool,
      samsung: samsung! as bool,
    );
  }
}
