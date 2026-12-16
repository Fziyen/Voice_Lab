import '../reminder_service.dart';

/// Native platforms use [LocalReminderNotifier].
ReminderNotifier browserReminderNotifier() =>
    throw UnsupportedError('Browser notifications exist only on the web');
