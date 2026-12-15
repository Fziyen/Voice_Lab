import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../reminder_models.dart';
import '../reminder_service.dart';

ReminderNotifier browserReminderNotifier() => BrowserReminderNotifier();

/// Browsers can't schedule a notification for later without a push server,
/// which Voice Lab doesn't have, so the open app keeps the schedule: a
/// reminder arrives while Voice Lab is open in a tab, even a background one.
class BrowserReminderNotifier implements ReminderNotifier {
  static const _title = 'Voice Lab';
  static const _worker = 'reminders_sw.js';
  static const _scope = './reminders/';

  /// A reminder missed by more than this (the computer slept, say) is
  /// skipped rather than shown late.
  static const _stale = Duration(hours: 1);

  final _due = <int, ({DateTime at, PlannedReminder reminder})>{};
  ({DateTime at, String body})? _snoozed;
  web.ServiceWorkerRegistration? _registration;
  void Function(ReminderResponse)? _onResponse;
  Timer? _ticker;
  Future<void> _registered = Future.value();

  @override
  bool get supported => web.window.has('Notification');

  @override
  Future<ReminderResponse?> initialize(
    void Function(ReminderResponse) onResponse,
  ) async {
    _onResponse = onResponse;
    final container = web.window.navigator.serviceWorker;
    container.addEventListener(
      'message',
      (web.MessageEvent event) {
        final data = event.data.dartify();
        if (data is! Map || data['voiceLabReminder'] is! String) return;
        final action = data['voiceLabReminder'] as String;
        final body = data['body'] is String ? data['body'] as String : '';
        _respond(action, body);
      }.toJS,
    );
    container.startMessages();
    // In the background: the launch action below must be ready before the
    // app's first frame reads it.
    _registered = _register(container);
    // Checked twice a minute, and as soon as the tab is shown again.
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) => _check());
    web.document.addEventListener(
      'visibilitychange',
      ((web.Event _) => _check()).toJS,
    );
    return _launchResponse();
  }

  Future<void> _register(web.ServiceWorkerContainer container) async {
    try {
      // Its own scope: no page is under it, so Flutter's loader, which
      // replaces any worker controlling the page, leaves it alone.
      _registration = await container
          .register(_worker.toJS, web.RegistrationOptions(scope: _scope))
          .toDart;
    } catch (_) {
      // Without the worker, desktop browsers still show plain notifications.
    }
  }

  /// A reminder tapped while no tab was open opens the app at
  /// `?reminder=<action>`. The query is removed again, keeping Flutter's own
  /// history state and route.
  ReminderResponse? _launchResponse() {
    final location = web.window.location;
    final query = web.URLSearchParams(location.search.toJS);
    final action = query.get('reminder');
    if (action == null) return null;
    query.delete('reminder');
    final rest = query.toString();
    web.window.history.replaceState(
      web.window.history.state,
      '',
      '${location.pathname}${rest.isEmpty ? '' : '?$rest'}${location.hash}',
    );
    return ReminderResponse(
      action == 'start' ? ReminderAction.start : ReminderAction.open,
      defaultReminderMessages.first,
    );
  }

  void _respond(String? action, String body) {
    final text = body.isEmpty ? defaultReminderMessages.first : body;
    _onResponse?.call(
      ReminderResponse(switch (action) {
        'snooze' => ReminderAction.snooze,
        'start' => ReminderAction.start,
        _ => ReminderAction.open,
      }, text),
    );
  }

  @override
  Future<bool> requestPermission() async {
    if (!supported) return false;
    // Asked straight away: browsers allow it only right after a tap.
    final answer = await web.Notification.requestPermission().toDart;
    return answer.toDart == 'granted';
  }

  @override
  Future<bool?> permissionGranted() async =>
      supported ? web.Notification.permission == 'granted' : false;

  @override
  Future<void> replaceAll(
    List<PlannedReminder> plan, {
    bool clearSnooze = false,
  }) async {
    _due
      ..clear()
      ..addEntries(plan.map((p) => MapEntry(p.id, (at: p.first, reminder: p))));
    if (clearSnooze) _snoozed = null;
  }

  @override
  Future<void> snooze(String body, Duration delay) async {
    _snoozed = (at: DateTime.now().add(delay), body: body);
  }

  @override
  Future<void> showTest(String body) => _show(body);

  void _check() {
    final now = DateTime.now();
    for (final MapEntry(:key, :value) in _due.entries.toList()) {
      if (now.isBefore(value.at)) continue;
      final p = value.reminder;
      if (now.difference(value.at) <= _stale) unawaited(_show(p.body));
      _due[key] = (
        at: nextOccurrence(now, p.weekday, p.hour, p.minute),
        reminder: p,
      );
    }
    final snoozed = _snoozed;
    if (snoozed != null && !now.isBefore(snoozed.at)) {
      _snoozed = null;
      if (now.difference(snoozed.at) <= _stale) unawaited(_show(snoozed.body));
    }
  }

  Future<void> _show(String body) async {
    if (web.Notification.permission != 'granted') return;
    await _registered;
    final worker = _registration;
    if (worker != null) {
      await worker
          .showNotification(
            _title,
            web.NotificationOptions(
              body: body,
              icon: 'icons/Icon-192.png',
              tag: 'voice-lab-reminder',
              data: body.toJS,
              actions: [
                web.NotificationAction(
                  action: 'start',
                  title: LocalReminderNotifier.startLabel,
                ),
                web.NotificationAction(
                  action: 'snooze',
                  title: LocalReminderNotifier.snoozeLabel,
                ),
              ].toJS,
            ),
          )
          .toDart;
      return;
    }
    final notification = web.Notification(
      _title,
      web.NotificationOptions(
        body: body,
        icon: 'icons/Icon-192.png',
        tag: 'voice-lab-reminder',
      ),
    );
    notification.onclick = ((web.Event _) {
      web.window.focus();
      notification.close();
      _respond('open', body);
    }).toJS;
  }

  /// Stops the schedule. Not part of [ReminderNotifier]; for tests.
  void dispose() => _ticker?.cancel();
}
