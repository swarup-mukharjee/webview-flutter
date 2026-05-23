import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:webview_flutter/webview_flutter.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  late final WebViewController _controller;

  String _status = 'Loading UI...';

  bool _pageLoaded = false;

  String? _pendingStatus;
  String? _pendingPayload;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'BridgeReady',
        onMessageReceived: (message) async {
          if (message.message == 'ready') {
            setState(() {
              _status = 'Web page ready';
            });

            if (!_pageLoaded) {
              _pageLoaded = true;
            }

            if (_pendingStatus != null) {
              await _sendPendingResult();
            }
          }
        },
      )
      ..addJavaScriptChannel(
        'Camera',
        onMessageReceived: (message) async {
          if (message.message == 'openCamera') {
            await _openCamera();
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (url) async {
            setState(() {
              _status = 'Loaded $url';
            });

            if (!_pageLoaded) {
              _pageLoaded = true;
            }

            await Future.delayed(const Duration(milliseconds: 500));

            if (_pendingStatus != null) {
              await _sendPendingResult();
            }
          },

          onWebResourceError: (error) {
            setState(() {
              _status = 'WebView error: ${error.description}';
            });
          },

          onNavigationRequest: (request) {
            return NavigationDecision.navigate;
          },
        ),
      )
      ..loadRequest(Uri.parse(_initialUrl));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state == AppLifecycleState.resumed) {
      await Future.delayed(const Duration(milliseconds: 800));

      try {
        await _controller.runJavaScript("""
          window.focus();

          document.dispatchEvent(
            new Event('visibilitychange')
          );
        """);
      } catch (_) {}

      if (_pendingStatus != null) {
        await _sendPendingResult();
      }
    }
  }

  String get _initialUrl {
    if (Platform.isAndroid) {
      return 'http://192.168.10.77:3000';
    }

    return 'http://localhost:3000';
  }

  Future<void> _openCamera() async {
    try {
      final XFile? photo = await ImagePicker().pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
      );

      if (photo == null) {
        _pendingStatus = 'cancelled';
        _pendingPayload = '';

        await Future.delayed(const Duration(milliseconds: 1200));

        await _sendPendingResult();

        return;
      }

      final bytes = await photo.readAsBytes();

      final dataUri = 'data:image/jpeg;base64,${base64Encode(bytes)}';

      // Save result before app resumes
      _pendingStatus = 'success';
      _pendingPayload = dataUri;

      await Future.delayed(const Duration(milliseconds: 1200));

      await _sendPendingResult();
    } catch (error) {
      _pendingStatus = 'error';
      _pendingPayload = error.toString();

      await Future.delayed(const Duration(milliseconds: 1200));

      await _sendPendingResult();
    }
  }

  Future<void> _sendPendingResult() async {
    final status = _pendingStatus;
    final payload = _pendingPayload;

    if (status == null || !_pageLoaded) {
      return;
    }

    final Map<String, dynamic> responseData = {
      'status': status,
      'data': payload ?? '',
    };

    final String jsonResponse = jsonEncode(responseData);

    try {
      await _controller.runJavaScript("""
        setTimeout(() => {
          if (window.onCameraResult) {
            window.onCameraResult($jsonResponse);
          }
        }, 300);
      """);

      _pendingStatus = null;
      _pendingPayload = null;

      setState(() {
        _status = 'Result sent to web page';
      });
    } catch (error) {
      setState(() {
        _status = 'Failed sending result: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter WebView Camera Bridge',

      debugShowCheckedModeBanner: false,

      theme: ThemeData.from(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
      ),

      home: Scaffold(
        appBar: AppBar(title: const Text('Flutter WebView + Camera')),

        body: Column(
          children: [
            Padding(padding: const EdgeInsets.all(12), child: Text(_status)),

            Expanded(child: WebViewWidget(controller: _controller)),
          ],
        ),
      ),
    );
  }
}
