import 'dart:async';
import 'dart:html' as html; // Works on Flutter Web today
import 'dart:typed_data';
import 'dart:ui_web' as ui_web; // For platformViewRegistry on Flutter 3.27+

import 'package:flutter/material.dart';

class WebCameraScreen extends StatefulWidget {
  const WebCameraScreen({super.key});

  @override
  State<WebCameraScreen> createState() => _WebCameraScreenState();
}

class _WebCameraScreenState extends State<WebCameraScreen> {
  late final String _viewType;
  late final html.VideoElement _videoEl;
  html.CanvasElement? _canvasEl;
  html.MediaStream? _stream;

  // Keep the last captured image in memory for quick preview
  Uint8List? _lastCapturedBytes;

  bool _starting = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _viewType = 'web-camera-view-${DateTime.now().microsecondsSinceEpoch}';
    _videoEl = html.VideoElement()
      ..autoplay = true
      ..muted =
          true // Avoid autoplay restrictions
      ..style.objectFit =
          'cover' // Fill like a camera preview
      ..style.width = '100%'
      ..style.height = '100%';

    // Register the HTML <video> as a platform view so Flutter can render it
    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int _) => _videoEl,
    );

    _startCamera();
  }

  Future<void> _startCamera() async {
    setState(() {
      _starting = true;
      _error = null;
    });

    try {
      // Ask for camera. You can request rear camera by adding facingMode.
      // Some browsers use exact/ideal; here we keep it simple and robust.
      final constraints = {'video': true, 'audio': false};

      final stream = await html.window.navigator.mediaDevices!.getUserMedia(
        constraints,
      );
      _stream = stream;
      _videoEl.srcObject = stream;
      await _videoEl.play();
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) {
        setState(() {
          _starting = false;
        });
      }
    }
  }

  Future<void> _stopCamera() async {
    final tracks = _stream?.getTracks() ?? const <html.MediaStreamTrack>[];
    for (final t in tracks) {
      t.stop();
    }
    _videoEl.srcObject = null;
    _stream = null;
  }

  Future<void> _captureFrame() async {
    try {
      // Ensure metadata is loaded (videoWidth/Height available)
      if (_videoEl.videoWidth == 0 || _videoEl.videoHeight == 0) {
        await _videoEl.onLoadedMetadata.first;
      }

      final width = _videoEl.videoWidth;
      final height = _videoEl.videoHeight;

      _canvasEl ??= html.CanvasElement(width: width, height: height);
      final canvas = _canvasEl!
        ..width = width
        ..height = height;
      final ctx = canvas!.context2D;

      // Draw the current video frame into the canvas
      ctx.drawImageScaled(_videoEl, 0, 0, width.toDouble(), height.toDouble());

      // Convert to Blob, then to bytes
      final blob = await canvas.toBlob('image/png');
      if (blob == null) return;

      final reader = html.FileReader();
      final c = Completer<Uint8List>();
      reader.onLoadEnd.listen((_) {
        final result = reader.result;
        if (result is ByteBuffer) {
          c.complete(result.asUint8List());
        } else if (result is Uint8List) {
          c.complete(result);
        } else {
          c.completeError('Unexpected FileReader result');
        }
      });
      reader.readAsArrayBuffer(blob);
      final bytes = await c.future;

      setState(() => _lastCapturedBytes = bytes);

      // Also trigger a download so user can save quickly
      final url = html.Url.createObjectUrlFromBlob(blob);
      final a = html.AnchorElement(href: url)
        ..download = 'capture_${DateTime.now().millisecondsSinceEpoch}.png';
      html.document.body!.append(a);
      a.click();
      a.remove();
      html.Url.revokeObjectUrl(url);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  void dispose() {
    _stopCamera();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Web Camera (mobile_scanner-like)'),
        actions: [
          IconButton(
            onPressed: _stream == null ? _startCamera : _stopCamera,
            tooltip: _stream == null ? 'Start' : 'Stop',
            icon: Icon(_stream == null ? Icons.play_arrow : Icons.stop),
          ),
        ],
      ),
      body: Center(
        child: AspectRatio(
          aspectRatio: 3 / 4, // typical phone camera feel
          child: Stack(
            fit: StackFit.expand,
            children: [
              // HTML video view
              const ColoredBox(color: Colors.black),
              HtmlElementView(viewType: _viewType),

              // Capture button
              Positioned(
                bottom: 20,
                left: 0,
                right: 0,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _stream == null ? null : _captureFrame,
                      icon: const Icon(Icons.camera_alt),
                      label: const Text('Capture'),
                      style: ElevatedButton.styleFrom(
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              if (_starting) const Center(child: CircularProgressIndicator()),

              if (_error != null)
                Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.all(12.0),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.red.withOpacity(0.85),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: Text(
                          _error!,
                          style: const TextStyle(color: Colors.white),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _lastCapturedBytes == null
          ? null
          : Container(
              padding: const EdgeInsets.all(8),
              color: Colors.black,
              child: Row(
                children: [
                  const Text(
                    'Last capture:',
                    style: TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(width: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      _lastCapturedBytes!,
                      height: 72,
                      fit: BoxFit.cover,
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

/* ------------------------------- Usage ---------------------------------
Add this screen to your routes and open it on Web builds:

MaterialApp(
  home: WebCameraScreen(),
);

Requirements & Notes
- Must be served over HTTPS (or localhost) for getUserMedia to work.
- Browser will request camera permission on first use.
- If you want the rear camera on mobile browsers, you can use more specific
  constraints. With `dart:html`, you can try:

  final constraints = html.MediaStreamConstraints(
    audio: false,
    video: {
      'facingMode': {'ideal': 'environment'},
    },
  );

  (The `video` field accepts a JS object; the Map will be bridged.)

- If you need barcode scanning, plug a JS/WASM scanner (e.g. ZXing, zbar, etc.)
  on top of the same <video>/<canvas> pipeline.

Migrating to `package:web` (optional)
- Replace `import 'dart:html' as html;` with `import 'package:web/web.dart' as web;`
- Build constraints with `web.MediaStreamConstraints(video: true, audio: false)`
  and call: `await web.window.navigator.mediaDevices!.getUserMedia(constraints)`.
- Types differ (Promises, JSAny) so you may need `toDart` on Promises and some
  JS interop helpers; keep the `dart:html` version if you just need a quick, stable
  solution for today.
*/
