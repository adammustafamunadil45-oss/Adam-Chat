import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/entities/call_event.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'package:permission_handler/permission_handler.dart';
import 'call_helpers.dart';
import 'native_keyboard.dart';

final GoogleSignIn _googleSignIn = GoogleSignIn(
  scopes: const ['email', 'profile'],
  serverClientId: kGoogleServerClientId,
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(kEdgeToEdgeOverlay);
  await initPushAndNotifications();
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
    onCallActionDispatch = _dispatchToWeb;
    _listenToCallKitEvents();
    _listenToNativeCallChannel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_requestInitialPermissions());
    });
  }

  Future<void> _requestInitialPermissions() async {
    try {
      final notifStatus = await Permission.notification.status;
      if (!notifStatus.isGranted) {
        await Permission.notification.request();
      }
    } catch (_) {}
    try {
      final locStatus = await Permission.locationWhenInUse.status;
      if (!locStatus.isGranted && !locStatus.isPermanentlyDenied) {
        await Permission.locationWhenInUse.request();
      }
    } catch (_) {}
  }

  Future<void> _listenToNativeCallChannel() async {
    nativeCallChannel.setMethodCallHandler((call) async {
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
      final initial = await nativeCallChannel.invokeMethod<dynamic>('getInitialCallAction');
      if (initial is Map) {
        final args = Map<Object?, Object?>.from(initial);
        final action = (args['action'] ?? 'open').toString();
        final callId = (args['callId'] ?? '').toString();
        final chatId = (args['chatId'] ?? '').toString();
        if (callId.isNotEmpty) {
          _dispatchToWeb({'action': action, 'callId': callId, 'chatId': chatId});
        }
      }
    } catch (_) {}
  }

  void _sendKbEvent(String type, {String text = ''}) {
    final safeType = jsonEncode(type);
    final safeText = jsonEncode(text);
    _webController?.evaluateJavascript(
      source: "window.dispatchEvent(new CustomEvent('adam-native-kb',{detail:{type:$safeType,text:$safeText}}));",
    );
  }

  void _dispatchToWeb(Map<String, String> payload) {
    if (!_webReady || _webController == null) {
      pendingCallAction = payload;
      return;
    }
    final safeAction = jsonEncode(payload['action'] ?? 'open');
    final safeCallId = jsonEncode(payload['callId'] ?? '');
    final safeChatId = jsonEncode(payload['chatId'] ?? '');
    _webController?.evaluateJavascript(
      source: "window.dispatchEvent(new CustomEvent('adam-call-action',{detail:{action:$safeAction,callId:$safeCallId,chatId:$safeChatId}}));",
    );
  }

  void _flushPendingCallAction() {
    final pending = pendingCallAction;
    if (pending == null) return;
    pendingCallAction = null;
    _dispatchToWeb(pending);
  }

  void _listenToCallKitEvents() {
    _callSub = FlutterCallkitIncoming.onEvent.listen((event) {
      if (event == null) return;
      final extra = Map<String, dynamic>.from((event.body['extra'] as Map?) ?? const {});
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
      builder: (dialogCtx) => Dialog(
        insetPadding: const EdgeInsets.all(10),
        backgroundColor: const Color(0xFF0B101B),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: SizedBox(
          width: double.infinity,
          height: MediaQuery.of(dialogCtx).size.height * 0.85,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: const Color(0xFF111827),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'تسجيل الدخول الآمن — Google',
                        style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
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
                    if (Navigator.of(dialogCtx).canPop()) Navigator.of(dialogCtx).pop();
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    _popupOpen = false;
  }

  @override
  void dispose() {
    if (onCallActionDispatch == _dispatchToWeb) onCallActionDispatch = null;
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
                    geolocationEnabled: true,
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
                      handlerName: 'requestNativeLocationPermission',
                      callback: (_) async {
                        var status = await Permission.locationWhenInUse.status;
                        if (!status.isGranted && !status.isPermanentlyDenied) {
                          status = await Permission.locationWhenInUse.request();
                        }
                        return {
                          'granted': status.isGranted,
                          'denied': status.isDenied,
                          'permanentlyDenied': status.isPermanentlyDenied,
                        };
                      },
                    );
                    controller.addJavaScriptHandler(
                      handlerName: 'nativeGoogleSignIn',
                      callback: (_) async {
                        try {
                          await _googleSignIn.signOut();
                          final account = await _googleSignIn.signIn();
                          if (account == null) return {'cancelled': true};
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
                    return PermissionResponse(
                      resources: request.resources,
                      action: PermissionResponseAction.GRANT,
                    );
                  },
                  onGeolocationPermissionsShowPrompt: (controller, origin) async {
                    var status = await Permission.locationWhenInUse.status;
                    if (!status.isGranted && !status.isPermanentlyDenied) {
                      status = await Permission.locationWhenInUse.request();
                    }
                    return GeolocationPermissionShowPromptResponse(
                      origin: origin,
                      allow: status.isGranted,
                      retain: true,
                    );
                  },
                ),
              ),
              if (_showNativeKeyboard)
                AdamChatNativeKeyboard(
                  hasText: _nativeKbHasText,
                  onInsert: (text) => _sendKbEvent('insert', text: text),
                  onBackspace: () => _sendKbEvent('backspace'),
                  onSend: () => _sendKbEvent('send'),
                  onClose: () {
                    setState(() => _showNativeKeyboard = false);
                    _sendKbEvent('close');
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
