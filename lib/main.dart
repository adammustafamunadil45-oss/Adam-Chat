import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_callkit_incoming/entities/android_params.dart';
import 'package:flutter_callkit_incoming/entities/call_event.dart';
import 'package:flutter_callkit_incoming/entities/call_kit_params.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'package:permission_handler/permission_handler.dart';

const String kAdamChatUrl =
    'https://ais-pre-vbjtpeobjqnrbhuqhxaz3c-474035941835.europe-west2.run.app';
const String kOneSignalAppId = '68aa3893-a50e-4eef-9d7b-923dd097448b';

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

int _notifIdFromMessageId(String messageId) => messageId.hashCode & 0x7fffffff;

Future<void> _showWhatsAppStyleIncomingCall(Map<String, dynamic> data) async {
  final callId = (data['callId'] ?? '').toString();
  if (callId.isEmpty) return;

  final callerName = (data['callerName'] ?? 'Adam Chat').toString();
  final callerAvatar = (data['senderAvatarUrl'] ?? '').toString();
  final callType = (data['callType'] ?? 'voice').toString();
  final isVideo = callType == 'video';

  final params = CallKitParams(
    id: callId,
    nameCaller: callerName,
    appName: 'Adam Chat',
    avatar: callerAvatar.isNotEmpty ? callerAvatar : null,
    handle: isVideo ? 'مكالمة فيديو واردة' : 'مكالمة صوتية واردة',
    type: isVideo ? 1 : 0,
    duration: 45000,
    textAccept: isVideo ? 'إجابة فيديو' : 'إجابة',
    textDecline: 'رفض',
    extra: data,
    android: const AndroidParams(
      isCustomNotification: true,
      isShowLogo: false,
      ringtonePath: 'system_ringtone_default',
      backgroundColor: '#0b141a',
      actionColor: '#10b981',
      textColor: '#ffffff',
      incomingCallNotificationChannelName: 'المكالمات الواردة',
      missedCallNotificationChannelName: 'مكالمات فائتة',
      isShowFullLockedScreen: true,
    ),
  );

  await FlutterCallkitIncoming.showCallkitIncoming(params);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const initSettings = InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
  );
  await _localNotifications.initialize(initSettings);

  OneSignal.initialize(kOneSignalAppId);
  await OneSignal.Notifications.requestPermission(true);

  OneSignal.Notifications.addForegroundWillDisplayListener((event) async {
    final data = Map<String, dynamic>.from(
      event.notification.additionalData ?? const {},
    );
    final kind = (data['kind'] ?? '').toString();

    if (kind == 'incoming_call') {
      event.preventDefault();
      await _showWhatsAppStyleIncomingCall(data);
      return;
    }

    if (kind == 'cancel_message_notification') {
      event.preventDefault();
      final messageId = (data['messageId'] ?? '').toString();
      if (messageId.isNotEmpty) {
        await _localNotifications.cancel(_notifIdFromMessageId(messageId));
      }
      return;
    }

    event.notification.display();
  });

  runApp(const AdamChatApp());
}

class AdamChatApp extends StatelessWidget {
  const AdamChatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Adam Chat',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const AdamChatWebShell(),
    );
  }
}

class AdamChatWebShell extends StatefulWidget {
  const AdamChatWebShell({super.key});

  @override
  State<AdamChatWebShell> createState() => _AdamChatWebShellState();
}

class _AdamChatWebShellState extends State<AdamChatWebShell> {
  InAppWebViewController? _webController;
  StreamSubscription<CallEvent?>? _callSub;

  @override
  void initState() {
    super.initState();
    _requestRuntimePermissions();
    _listenToCallKitEvents();
  }

  Future<void> _requestRuntimePermissions() async {
    await [
      Permission.microphone,
      Permission.camera,
      Permission.notification,
    ].request();
  }

  void _listenToCallKitEvents() {
    _callSub = FlutterCallkitIncoming.onEvent.listen((event) {
      if (event == null) return;
      final extra = Map<String, dynamic>.from(
        (event.body['extra'] as Map?) ?? const {},
      );
      final callId = (extra['callId'] ?? '').toString();
      final chatId = (extra['chatId'] ?? '').toString();
      if (callId.isEmpty) return;

      if (event.event == Event.actionCallAccept) {
        final safeCallId = jsonEncode(callId);
        final safeChatId = jsonEncode(chatId);
        _webController?.evaluateJavascript(
          source:
              "window.dispatchEvent(new CustomEvent('adam-call-action',{detail:{action:'accept',callId:$safeCallId,chatId:$safeChatId}}));",
        );
      } else if (event.event == Event.actionCallDecline) {
        final safeCallId = jsonEncode(callId);
        final safeChatId = jsonEncode(chatId);
        _webController?.evaluateJavascript(
          source:
              "window.dispatchEvent(new CustomEvent('adam-call-action',{detail:{action:'reject',callId:$safeCallId,chatId:$safeChatId}}));",
        );
      }
    });
  }

  @override
  void dispose() {
    _callSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF04060D),
      body: SafeArea(
        child: InAppWebView(
          initialUrlRequest: URLRequest(url: WebUri(kAdamChatUrl)),
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            mediaPlaybackRequiresUserGesture: false,
            allowsInlineMediaPlayback: true,
            useHybridComposition: true,
          ),
          onWebViewCreated: (controller) {
            _webController = controller;
          },
          onPermissionRequest: (controller, request) async {
            return PermissionResponse(
              resources: request.resources,
              action: PermissionResponseAction.GRANT,
            );
          },
        ),
      ),
    );
  }
}
