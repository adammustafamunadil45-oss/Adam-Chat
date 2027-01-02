import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/entities/android_params.dart';
import 'package:flutter_callkit_incoming/entities/call_kit_params.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';

const String kAdamChatUrl =
    'https://ais-pre-vbjtpeobjqnrbhuqhxaz3c-474035941835.europe-west2.run.app';
const String kOneSignalAppId = '68aa3893-a50e-4eef-9d7b-923dd097448b';
const String kGoogleServerClientId =
    '572602332719-lar9jlmr481rslrs6he8pfsvaif9m3cv.apps.googleusercontent.com';
const String kChromeMobileUA =
    'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

const SystemUiOverlayStyle kEdgeToEdgeOverlay = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarDividerColor: Colors.transparent,
  systemNavigationBarIconBrightness: Brightness.light,
);

final FlutterLocalNotificationsPlugin localNotifications =
    FlutterLocalNotificationsPlugin();

Map<String, String>? pendingCallAction;
void Function(Map<String, String> action)? onCallActionDispatch;
const MethodChannel nativeCallChannel = MethodChannel('adam_chat/native_call');

int notifIdFromMessageId(String messageId) => messageId.hashCode & 0x7fffffff;

Future<void> setupNotificationChannels() async {
  final androidPlugin = localNotifications
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
  if (androidPlugin == null) return;

  await androidPlugin.createNotificationChannel(
    const AndroidNotificationChannel(
      'adam_chat_messages',
      'رسائل Adam Chat',
      description: 'إشعارات الرسائل الجديدة في Adam Chat بصوت مخصص',
      importance: Importance.high,
      playSound: true,
      sound: RawResourceAndroidNotificationSound('custom_sound_1'),
      enableVibration: true,
    ),
  );

  await androidPlugin.createNotificationChannel(
    const AndroidNotificationChannel(
      'adam_chat_calls',
      'مكالمات Adam Chat الواردة',
      description: 'تنبيهات المكالمات الصوتية والفيديو الواردة مع أزرار قبول ورفض',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
    ),
  );
}

void emitCallAction(String action, String callId, String chatId) {
  if (callId.isEmpty) return;
  final payload = {'action': action, 'callId': callId, 'chatId': chatId};
  final listener = onCallActionDispatch;
  if (listener != null) {
    listener(payload);
  } else {
    pendingCallAction = payload;
  }
}

Future<void> showWhatsAppStyleIncomingCall(Map<String, dynamic> data) async {
  final callId = (data['callId'] ?? '').toString();
  if (callId.isEmpty) return;
  final callerName = (data['callerName'] ?? 'Adam Chat').toString();
  final callerAvatar = (data['senderAvatarUrl'] ?? '').toString();
  final isVideo = (data['callType'] ?? 'voice').toString() == 'video';

  await FlutterCallkitIncoming.showCallkitIncoming(
    CallKitParams(
      id: callId,
      nameCaller: callerName,
      appName: 'Adam Chat',
      avatar: callerAvatar.isNotEmpty ? callerAvatar : null,
      handle: isVideo ? 'مكالمة فيديو واردة' : 'مكالمة صوتية واردة',
      type: isVideo ? 1 : 0,
      duration: 45000,
      textAccept: isVideo ? 'قبول فيديو' : 'قبول',
      textDecline: 'رفض',
      extra: data,
      android: const AndroidParams(
        isCustomNotification: true,
        isShowLogo: false,
        ringtonePath: 'system_ringtone_default',
        backgroundColor: '#0b141a',
        actionColor: '#10b981',
        textColor: '#ffffff',
        incomingCallNotificationChannelName: 'مكالمات Adam Chat الواردة',
        missedCallNotificationChannelName: 'مكالمات Adam Chat الفائتة',
        isShowFullLockedScreen: true,
      ),
    ),
  );
}

Future<void> showNamedMessageNotification({
  required String title,
  required String body,
  required String messageId,
}) async {
  final notifId = messageId.isNotEmpty
      ? notifIdFromMessageId(messageId)
      : DateTime.now().millisecondsSinceEpoch & 0x7fffffff;

  const androidDetails = AndroidNotificationDetails(
    'adam_chat_messages',
    'رسائل Adam Chat',
    channelDescription: 'إشعارات الرسائل الجديدة في Adam Chat بصوت مخصص',
    icon: 'ic_stat_onesignal_default',
    color: Color(0xFF7C3AED),
    importance: Importance.high,
    priority: Priority.high,
    playSound: true,
    sound: RawResourceAndroidNotificationSound('custom_sound_1'),
  );

  await localNotifications.show(
    notifId,
    title,
    body,
    const NotificationDetails(android: androidDetails),
  );
}

Future<void> initPushAndNotifications() async {
  const initSettings = InitializationSettings(
    android: AndroidInitializationSettings('@drawable/ic_stat_onesignal_default'),
  );
  await localNotifications.initialize(initSettings);
  await setupNotificationChannels();

  OneSignal.initialize(kOneSignalAppId);
  await OneSignal.Notifications.requestPermission(true);

  OneSignal.Notifications.addForegroundWillDisplayListener((event) async {
    final data = Map<String, dynamic>.from(
      event.notification.additionalData ?? const {},
    );
    final kind = (data['kind'] ?? '').toString();

    if (kind == 'incoming_call') {
      event.preventDefault();
      await showWhatsAppStyleIncomingCall(data);
      return;
    }

    if (kind == 'cancel_call_notification') {
      event.preventDefault();
      final callId = (data['callId'] ?? '').toString();
      if (callId.isNotEmpty) await FlutterCallkitIncoming.endCall(callId);
      return;
    }

    if (kind == 'cancel_message_notification') {
      event.preventDefault();
      final messageId = (data['messageId'] ?? '').toString();
      if (messageId.isNotEmpty) {
        await localNotifications.cancel(notifIdFromMessageId(messageId));
      }
      return;
    }

    final title = (event.notification.title ?? 'Adam Chat').trim();
    final body = (event.notification.body ?? '').trim();
    final messageId = (data['messageId'] ?? '').toString();
    if (body.isNotEmpty) {
      event.preventDefault();
      await showNamedMessageNotification(
        title: title.isNotEmpty ? title : 'Adam Chat',
        body: body,
        messageId: messageId,
      );
      return;
    }

    event.notification.display();
  });

  OneSignal.Notifications.addClickListener((event) {
    final data = Map<String, dynamic>.from(
      event.notification.additionalData ?? const {},
    );
    final kind = (data['kind'] ?? '').toString();
    final callId = (data['callId'] ?? '').toString();
    final chatId = (data['chatId'] ?? '').toString();
    final actionId = (event.result.actionId ?? '').toString().toLowerCase();

    if (kind == 'incoming_call' || callId.isNotEmpty) {
      if (actionId.contains('reject') || actionId.contains('decline')) {
        emitCallAction('reject', callId, chatId);
      } else if (actionId.contains('accept') || actionId.contains('answer')) {
        emitCallAction('accept', callId, chatId);
      } else {
        emitCallAction('open', callId, chatId);
      }
    }
  });
}
