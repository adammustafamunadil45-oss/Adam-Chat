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

final GoogleSignIn _googleSignIn = GoogleSignIn(
  scopes: const ['email', 'profile'],
  serverClientId: kGoogleServerClientId,
);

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

  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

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
  bool _popupOpen = false;

  @override
  void initState() {
    super.initState();
    Permission.notification.request();
    _listenToCallKitEvents();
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
    _callSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final canGoBack = await _webController?.canGoBack() ?? false;
        if (canGoBack) {
          await _webController?.goBack();
        } else {
          await SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF04060D),
        body: Padding(
          padding: EdgeInsets.only(top: topPad),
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
            onCreateWindow: (controller, createWindowAction) async {
              unawaited(_openInAppAuthPopup(createWindowAction));
              return true;
            },
            onPermissionRequest: (controller, request) async {
              return PermissionResponse(
                resources: request.resources,
                action: PermissionResponseAction.GRANT,
              );
            },
          ),
        ),
      ),
    );
  }
}
