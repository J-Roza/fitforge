import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

/// Notifications du minuteur de repos (Android uniquement).
///
/// - un compte à rebours permanent, visible dans la barre de notifications et
///   sur l'écran verrouillé pendant tout le repos ;
/// - une alerte « Repos terminé » programmée par le système, qui sonne même si
///   l'appli est en arrière-plan ou le téléphone verrouillé.
///
/// Toutes les méthodes avalent leurs erreurs : une notification qui échoue ne
/// doit jamais gêner la séance, le minuteur à l'écran reste la référence.
class RestNotificationService {
  RestNotificationService._();
  static final RestNotificationService instance = RestNotificationService._();

  static const int _countdownId = 4101;
  static const int _endId = 4102;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool _permissionAsked = false;

  bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  Future<bool> _ensureReady() async {
    if (!_supported) return false;
    if (_ready) return true;
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_rest'),
        ),
      );
      _ready = true;
    } catch (_) {
      _ready = false;
    }
    return _ready;
  }

  /// Demande l'autorisation d'afficher des notifications (Android 13+).
  /// Appelée une seule fois par lancement, à l'ouverture d'une séance.
  Future<void> requestPermission() async {
    if (_permissionAsked || !await _ensureReady()) return;
    _permissionAsked = true;
    try {
      await _android?.requestNotificationsPermission();
    } catch (_) {}
  }

  /// Affiche (ou met à jour) le compte à rebours jusqu'à [endsAt].
  Future<void> showCountdown(DateTime endsAt) async {
    if (!await _ensureReady()) return;
    final remainingMs = endsAt.difference(DateTime.now()).inMilliseconds;
    if (remainingMs <= 0) return cancelCountdown();
    try {
      await _plugin.show(
        id: _countdownId,
        title: 'Repos en cours',
        body: 'Touche pour revenir à ta séance',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'rest_countdown',
            'Repos en cours',
            channelDescription:
                'Compte à rebours du repos entre deux séries',
            importance: Importance.low,
            priority: Priority.low,
            playSound: false,
            enableVibration: false,
            ongoing: true,
            autoCancel: false,
            onlyAlertOnce: true,
            channelShowBadge: false,
            showWhen: true,
            when: endsAt.millisecondsSinceEpoch,
            usesChronometer: true,
            chronometerCountDown: true,
            // Disparaît toute seule à la fin, même si l'appli est gelée.
            timeoutAfter: remainingMs,
            visibility: NotificationVisibility.public,
            category: AndroidNotificationCategory.stopwatch,
          ),
        ),
      );
    } catch (_) {}
  }

  /// Programme l'alerte de fin de repos à [endsAt], avec la sonnerie choisie
  /// ([soundId] = clé de `kTimerSounds`, fichier `res/raw/timer_<id>.wav`).
  Future<void> scheduleEnd(DateTime endsAt, String soundId) async {
    if (!await _ensureReady()) return;
    if (!endsAt.isAfter(DateTime.now())) return;
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        // Le son est figé à la création d'un canal : un canal par sonnerie.
        'rest_end_$soundId',
        'Fin du repos',
        channelDescription: 'Alerte quand le repos est terminé',
        importance: Importance.high,
        priority: Priority.high,
        sound: RawResourceAndroidNotificationSound('timer_$soundId'),
        enableVibration: true,
        vibrationPattern: Int64List.fromList([0, 350, 200, 350, 200, 350]),
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.alarm,
      ),
    );
    final when = tz.TZDateTime.from(endsAt, tz.UTC);
    try {
      await _plugin.zonedSchedule(
        id: _endId,
        title: 'Repos terminé',
        body: 'C\'est reparti, série suivante !',
        scheduledDate: when,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } catch (_) {
      // Alarme exacte refusée par le système : on se rabat sur une alarme
      // approximative plutôt que de ne rien programmer.
      try {
        await _plugin.zonedSchedule(
          id: _endId,
          title: 'Repos terminé',
          body: 'C\'est reparti, série suivante !',
          scheduledDate: when,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      } catch (_) {}
    }
  }

  Future<void> cancelCountdown() async {
    if (!await _ensureReady()) return;
    try {
      await _plugin.cancel(id: _countdownId);
    } catch (_) {}
  }

  /// Annule l'alerte programmée et retire celle déjà affichée, s'il y en a une.
  Future<void> cancelEnd() async {
    if (!await _ensureReady()) return;
    try {
      await _plugin.cancel(id: _endId);
    } catch (_) {}
  }

  Future<void> cancelAll() async {
    await cancelCountdown();
    await cancelEnd();
  }
}
