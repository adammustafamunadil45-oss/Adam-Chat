import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/entities/android_params.dart';
import 'package:flutter_callkit_incoming/entities/call_event.dart';
import 'package:flutter_callkit_incoming/entities/call_kit_params.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'package:permission_handler/permission_handler.dart';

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

final GoogleSignIn _googleSignIn = GoogleSignIn(
  scopes: const ['email', 'profile'],
  serverClientId: kGoogleServerClientId,
);

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

// Pending call action queued when app opens from a killed-state notification tap
Map<String, String>? _pendingCallAction;
void Function(Map<String, String> action)? _onCallActionDispatch;
const MethodChannel _nativeCallChannel = MethodChannel('adam_chat/native_call');

int _notifIdFromMessageId(String messageId) => messageId.hashCode & 0x7fffffff;

Future<void> _setupNotificationChannels() async {
  final androidPlugin = _localNotifications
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

void _emitCallAction(String action, String callId, String chatId) {
  if (callId.isEmpty) return;
  final payload = {'action': action, 'callId': callId, 'chatId': chatId};
  final listener = _onCallActionDispatch;
  if (listener != null) {
    listener(payload);
  } else {
    _pendingCallAction = payload;
  }
}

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
  );

  await FlutterCallkitIncoming.showCallkitIncoming(params);
}

Future<void> _showNamedMessageNotification({
  required String title,
  required String body,
  required String messageId,
}) async {
  final notifId = messageId.isNotEmpty
      ? _notifIdFromMessageId(messageId)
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

  await _localNotifications.show(
    notifId,
    title,
    body,
    const NotificationDetails(android: androidDetails),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(kEdgeToEdgeOverlay);

  const initSettings = InitializationSettings(
    android: AndroidInitializationSettings('@drawable/ic_stat_onesignal_default'),
  );
  await _localNotifications.initialize(initSettings);
  await _setupNotificationChannels();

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

    if (kind == 'cancel_call_notification') {
      event.preventDefault();
      final callId = (data['callId'] ?? '').toString();
      if (callId.isNotEmpty) {
        await FlutterCallkitIncoming.endCall(callId);
      }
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

    // Show message with custom white Adam Chat bubble icon + custom sound
    final title = (event.notification.title ?? 'Adam Chat').trim();
    final body = (event.notification.body ?? '').trim();
    final messageId = (data['messageId'] ?? '').toString();
    if (body.isNotEmpty) {
      event.preventDefault();
      await _showNamedMessageNotification(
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
        _emitCallAction('reject', callId, chatId);
      } else if (actionId.contains('accept') || actionId.contains('answer')) {
        _emitCallAction('accept', callId, chatId);
      } else {
        _emitCallAction('open', callId, chatId);
      }
    }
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
  bool _popupOpen = false;
  bool _webReady = false;
  bool _showNativeKeyboard = false;
  bool _nativeKbHasText = false;

  @override
  void initState() {
    super.initState();
    Permission.notification.request();
    _onCallActionDispatch = _dispatchToWeb;
    _listenToCallKitEvents();
    _listenToNativeCallChannel();
  }

  Future<void> _listenToNativeCallChannel() async {
    _nativeCallChannel.setMethodCallHandler((call) async {
      if (call.method == 'onCallAction' && call.arguments is Map) {
        final args = Map<Object?, Object?>.from(call.arguments as Map);
        final action = (args['action'] ?? 'open').toString();
        final callId = (args['callId'] ?? '').toString();
        final chatId = (args['chatId'] ?? '').toString();
        if (callId.isNotEmpty) {
          _dispatchToWeb({'action': action, 'callId': callId, 'chatId': chatId});
        }
      }
    });
    try {
      final initial = await _nativeCallChannel.invokeMethod<dynamic>('getInitialCallAction');
      if (initial is Map) {
        final args = Map<Object?, Object?>.from(initial);
        final action = (args['action'] ?? 'open').toString();
        final callId = (args['callId'] ?? '').toString();
        final chatId = (args['chatId'] ?? '').toString();
        if (callId.isNotEmpty) {
          _dispatchToWeb({'action': action, 'callId': callId, 'chatId': chatId});
        }
      }
    } catch (_) {
      // Ignore on older builds without native_call channel
    }
  }

  void _sendKbEvent(String type, {String text = ''}) {
    final safeType = jsonEncode(type);
    final safeText = jsonEncode(text);
    _webController?.evaluateJavascript(
      source:
          "window.dispatchEvent(new CustomEvent('adam-native-kb',{detail:{type:$safeType,text:$safeText}}));",
    );
  }

  void _dispatchToWeb(Map<String, String> payload) {
    if (!_webReady || _webController == null) {
      _pendingCallAction = payload;
      return;
    }
    final safeAction = jsonEncode(payload['action'] ?? 'open');
    final safeCallId = jsonEncode(payload['callId'] ?? '');
    final safeChatId = jsonEncode(payload['chatId'] ?? '');
    _webController?.evaluateJavascript(
      source:
          "window.dispatchEvent(new CustomEvent('adam-call-action',{detail:{action:$safeAction,callId:$safeCallId,chatId:$safeChatId}}));",
    );
  }

  void _flushPendingCallAction() {
    final pending = _pendingCallAction;
    if (pending == null) return;
    _pendingCallAction = null;
    _dispatchToWeb(pending);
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
        _dispatchToWeb({'action': 'accept', 'callId': callId, 'chatId': chatId});
      } else if (event.event == Event.actionCallDecline) {
        _dispatchToWeb({'action': 'reject', 'callId': callId, 'chatId': chatId});
      }
    });
  }

  Future<void> _openInAppAuthPopup(CreateWindowAction req) async {
    if (!mounted || _popupOpen) return;
    _popupOpen = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) {
        return Dialog(
          insetPadding: const EdgeInsets.all(10),
          backgroundColor: const Color(0xFF0B101B),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: SizedBox(
            width: double.infinity,
            height: MediaQuery.of(dialogCtx).size.height * 0.85,
            child: Column(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  color: const Color(0xFF111827),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'تسجيل الدخول الآمن — Google',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white70),
                        onPressed: () => Navigator.of(dialogCtx).pop(),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: InAppWebView(
                    windowId: req.windowId,
                    initialSettings: InAppWebViewSettings(
                      javaScriptEnabled: true,
                      domStorageEnabled: true,
                      databaseEnabled: true,
                      thirdPartyCookiesEnabled: true,
                      sharedCookiesEnabled: true,
                      useHybridComposition: false,
                      userAgent: kChromeMobileUA,
                    ),
                    onCloseWindow: (_) {
                      if (Navigator.of(dialogCtx).canPop()) {
                        Navigator.of(dialogCtx).pop();
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    _popupOpen = false;
  }

  @override
  void dispose() {
    if (_onCallActionDispatch == _dispatchToWeb) {
      _onCallActionDispatch = null;
    }
    _callSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kEdgeToEdgeOverlay,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (_showNativeKeyboard) {
            setState(() => _showNativeKeyboard = false);
            _sendKbEvent('close');
            return;
          }
          final canGoBack = await _webController?.canGoBack() ?? false;
          if (canGoBack) {
            await _webController?.goBack();
          } else {
            await SystemNavigator.pop();
          }
        },
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Column(
            children: [
              Expanded(
                child: InAppWebView(
                  initialUrlRequest: URLRequest(url: WebUri(kAdamChatUrl)),
                  initialSettings: InAppWebViewSettings(
                    javaScriptEnabled: true,
                    javaScriptCanOpenWindowsAutomatically: true,
                    supportMultipleWindows: true,
                    mediaPlaybackRequiresUserGesture: false,
                    allowsInlineMediaPlayback: true,
                    useHybridComposition: false,
                    hardwareAcceleration: true,
                    domStorageEnabled: true,
                    databaseEnabled: true,
                    thirdPartyCookiesEnabled: true,
                    sharedCookiesEnabled: true,
                    cacheEnabled: true,
                    cacheMode: CacheMode.LOAD_DEFAULT,
                    userAgent: kChromeMobileUA,
                  ),
                  onWebViewCreated: (controller) {
                    _webController = controller;
                    controller.addJavaScriptHandler(
                      handlerName: 'setNativeKeyboardVisible',
                      callback: (args) {
                        final visible = args.isNotEmpty && args.first == true;
                        final hasText = args.length > 1 && args[1] == true;
                        if (mounted) {
                          setState(() {
                            _showNativeKeyboard = visible;
                            _nativeKbHasText = hasText;
                          });
                        }
                        return {'ok': true, 'native': true};
                      },
                    );
                    controller.addJavaScriptHandler(
                      handlerName: 'setNativeKeyboardHasText',
                      callback: (args) {
                        final hasText = args.isNotEmpty && args.first == true;
                        if (mounted && hasText != _nativeKbHasText) {
                          setState(() => _nativeKbHasText = hasText);
                        }
                        return {'ok': true};
                      },
                    );
                    controller.addJavaScriptHandler(
                      handlerName: 'loginOneSignal',
                      callback: (args) async {
                        if (args.isNotEmpty) {
                          final uid = args.first.toString().trim();
                          if (uid.isNotEmpty) {
                            await OneSignal.login(uid);
                            await OneSignal.User.pushSubscription.optIn();
                          }
                        }
                        return {'ok': true};
                      },
                    );
                    controller.addJavaScriptHandler(
                      handlerName: 'logoutOneSignal',
                      callback: (_) async {
                        await OneSignal.logout();
                        return {'ok': true};
                      },
                    );
                    controller.addJavaScriptHandler(
                      handlerName: 'nativeGoogleSignIn',
                      callback: (_) async {
                        try {
                          await _googleSignIn.signOut();
                          final account = await _googleSignIn.signIn();
                          if (account == null) {
                            return {'cancelled': true};
                          }
                          final tokens = await account.authentication;
                          return {
                            'idToken': tokens.idToken,
                            'accessToken': tokens.accessToken,
                            'email': account.email,
                            'displayName': account.displayName,
                          };
                        } catch (e) {
                          return {'error': e.toString()};
                        }
                      },
                    );
                  },
                  onLoadStop: (_, __) {
                    _webReady = true;
                    _flushPendingCallAction();
                  },
                  onCreateWindow: (controller, createWindowAction) async {
                    unawaited(_openInAppAuthPopup(createWindowAction));
                    return true;
                  },
                  onPermissionRequest: (controller, request) async {
      
