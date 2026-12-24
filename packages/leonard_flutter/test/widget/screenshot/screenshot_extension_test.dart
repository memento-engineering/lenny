import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show PipelineOwner, RenderView, ViewConfiguration;
import 'package:flutter_test/flutter_test.dart';
import 'package:leonard_flutter/src/screenshot_config.dart';
import 'package:leonard_flutter/src/screenshot_extension.dart';

const String _onePixelPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8A'
    'AQUBAScY42YAAAAASUVORK5CYII=';

class _FakeViewCapture {
  _FakeViewCapture({this.image, this.error, this.stall = false});

  final ui.Image? image;
  final Object? error;
  final bool stall;

  int calls = 0;
  ui.FlutterView? view;

  Future<ui.Image?> call(ui.FlutterView view) async {
    calls += 1;
    this.view = view;
    final Object? captureError = error;
    if (captureError != null) {
      throw captureError;
    }
    if (stall) {
      return Completer<ui.Image?>().future;
    }
    return image;
  }
}

Matcher _isUnavailable(String reason) {
  return isA<ScreenshotUnavailable>().having(
    (ScreenshotUnavailable error) => error.reason,
    'reason',
    reason,
  );
}

Future<ui.Image> _createOnePixelImage() async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final ui.Canvas canvas = ui.Canvas(recorder);
  canvas.drawRect(
    const ui.Rect.fromLTWH(0, 0, 1, 1),
    ui.Paint()..color = const ui.Color(0xFFFF0000),
  );
  final ui.Picture picture = recorder.endRecording();
  try {
    return await picture.toImage(1, 1);
  } finally {
    picture.dispose();
  }
}

ByteData _paddedPngByteData() {
  final Uint8List png = base64Decode(_onePixelPng);
  final Uint8List storage = Uint8List(png.length + 7)
    ..setRange(3, 3 + png.length, png);
  return ByteData.view(storage.buffer, 3, png.length);
}

ByteData _zeroDimensionPngByteData() {
  final Uint8List png = Uint8List(24)
    ..setAll(0, const <int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
    ..setAll(8, const <int>[0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52]);
  return ByteData.sublistView(png);
}

Future<ByteData> _decodeRgba(String pngBase64) async {
  final ui.Codec codec = await ui.instantiateImageCodec(
    base64Decode(pngBase64),
  );
  final ui.FrameInfo frame = await codec.getNextFrame();
  try {
    return (await frame.image.toByteData())!;
  } finally {
    frame.image.dispose();
    codec.dispose();
  }
}

/// The ARGB colour of the physical pixel at ([x], [y]) in [rgba].
int _pixel(ByteData rgba, int width, double x, double y) {
  final int offset = (y.toInt() * width + x.toInt()) * 4;
  return rgba.getUint8(offset + 3) << 24 |
      rgba.getUint8(offset) << 16 |
      rgba.getUint8(offset + 1) << 8 |
      rgba.getUint8(offset + 2);
}

/// A second view, told apart from the wrapped one only by its [viewId].
class _OtherView extends TestFlutterView {
  _OtherView(TestFlutterView view)
    : super(
        view: view,
        platformDispatcher: view.platformDispatcher,
        display: view.display,
      );

  @override
  int get viewId => 100;
}

Future<ui.Image?> _unexpectedCapture(ui.FlutterView view) {
  throw StateError('View capture should not have been called');
}

void main() {
  testWidgets('captureScreenshot renders the view in process', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SizedBox(
          width: 20,
          height: 10,
          child: ColoredBox(color: Color(0xFFFF0000)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final ScreenshotResult? result = await tester.runAsync(captureScreenshot);

    expect(result, isNotNull);
    expect(result!.pngBase64, isNotEmpty);
    expect(result.widthPx, greaterThan(0));
    expect(result.heightPx, greaterThan(0));
  });

  testWidgets('captureViewScreenshot preserves pixels and view metadata', (
    WidgetTester tester,
  ) async {
    final ui.Image image = await _createOnePixelImage();
    final _FakeViewCapture capture = _FakeViewCapture(image: image);
    ui.Image? imagePassedToEncoder;

    final ScreenshotResult result = await captureViewScreenshot(
      views: <ui.FlutterView>[tester.view],
      capture: capture.call,
      encodePng: (ui.Image candidate) async {
        imagePassedToEncoder = candidate;
        return _paddedPngByteData();
      },
    );

    expect(capture.calls, 1);
    expect(capture.view, same(tester.view));
    expect(imagePassedToEncoder, same(image));
    expect(base64Decode(result.pngBase64).sublist(0, 8), const <int>[
      0x89,
      0x50,
      0x4e,
      0x47,
      0x0d,
      0x0a,
      0x1a,
      0x0a,
    ]);
    expect(result.pngBase64, _onePixelPng);
    expect(result.widthPx, 1);
    expect(result.heightPx, 1);
    expect(result.devicePixelRatio, tester.view.devicePixelRatio);
    expect(image.debugDisposed, isTrue);
  });

  testWidgets('captureViewScreenshot reports distinct failure codes', (
    WidgetTester tester,
  ) async {
    final List<ui.Image> encodedImages = <ui.Image>[];
    Future<ui.Image> createEncodedImage() async {
      final ui.Image image = await _createOnePixelImage();
      encodedImages.add(image);
      return image;
    }

    final List<
      ({
        String label,
        String reason,
        Duration? maximumElapsed,
        Future<ScreenshotResult> Function() run,
      })
    >
    cases =
        <
          ({
            String label,
            String reason,
            Duration? maximumElapsed,
            Future<ScreenshotResult> Function() run,
          })
        >[
          (
            label: 'no view',
            reason: 'no_render_view',
            maximumElapsed: null,
            run: () => captureViewScreenshot(
              views: const <ui.FlutterView>[],
              capture: _unexpectedCapture,
            ),
          ),
          (
            label: 'no render view for the view',
            reason: 'no_render_view',
            maximumElapsed: null,
            run: () => captureViewScreenshot(
              views: <ui.FlutterView>[tester.view],
              capture: (ui.FlutterView view) => captureRenderViewLayer(
                view,
                renderViews: const <RenderView>[],
              ),
            ),
          ),
          (
            label: 'nothing composited',
            reason: 'no_layer',
            maximumElapsed: null,
            run: () => captureViewScreenshot(
              views: <ui.FlutterView>[tester.view],
              capture: _FakeViewCapture().call,
            ),
          ),
          (
            label: 'capture timeout',
            reason: 'capture_timeout',
            maximumElapsed: const Duration(seconds: 1),
            run: () => captureViewScreenshot(
              views: <ui.FlutterView>[tester.view],
              capture: _FakeViewCapture(stall: true).call,
              timeout: const Duration(milliseconds: 25),
            ),
          ),
          (
            label: 'capture exception',
            reason: 'capture_failed',
            maximumElapsed: null,
            run: () => captureViewScreenshot(
              views: <ui.FlutterView>[tester.view],
              capture: _FakeViewCapture(
                error: StateError('capture failed'),
              ).call,
            ),
          ),
          (
            label: 'null PNG bytes',
            reason: 'encode_failed',
            maximumElapsed: null,
            run: () async {
              final ui.Image image = await createEncodedImage();
              return captureViewScreenshot(
                views: <ui.FlutterView>[tester.view],
                capture: _FakeViewCapture(image: image).call,
                encodePng: (ui.Image image) async => null,
              );
            },
          ),
          (
            label: 'PNG encoder exception',
            reason: 'encode_failed',
            maximumElapsed: null,
            run: () async {
              final ui.Image image = await createEncodedImage();
              return captureViewScreenshot(
                views: <ui.FlutterView>[tester.view],
                capture: _FakeViewCapture(image: image).call,
                encodePng: (ui.Image image) async {
                  throw StateError('encode failed');
                },
              );
            },
          ),
          (
            label: 'malformed PNG',
            reason: 'encode_failed',
            maximumElapsed: null,
            run: () async {
              final ui.Image image = await createEncodedImage();
              return captureViewScreenshot(
                views: <ui.FlutterView>[tester.view],
                capture: _FakeViewCapture(image: image).call,
                encodePng: (ui.Image image) async => ByteData.sublistView(
                  Uint8List.fromList(const <int>[1, 2, 3]),
                ),
              );
            },
          ),
          (
            label: 'zero PNG dimensions',
            reason: 'encode_failed',
            maximumElapsed: null,
            run: () async {
              final ui.Image image = await createEncodedImage();
              return captureViewScreenshot(
                views: <ui.FlutterView>[tester.view],
                capture: _FakeViewCapture(image: image).call,
                encodePng: (ui.Image image) async =>
                    _zeroDimensionPngByteData(),
              );
            },
          ),
        ];
    final Set<String> observedReasons = <String>{};

    await tester.runAsync<void>(() async {
      for (final testCase in cases) {
        final Stopwatch stopwatch = Stopwatch()..start();
        await expectLater(
          testCase.run(),
          throwsA(_isUnavailable(testCase.reason)),
          reason: testCase.label,
        );
        stopwatch.stop();
        observedReasons.add(testCase.reason);
        final Duration? maximumElapsed = testCase.maximumElapsed;
        if (maximumElapsed != null) {
          expect(
            stopwatch.elapsed,
            lessThan(maximumElapsed),
            reason: testCase.label,
          );
        }
      }
    });

    expect(observedReasons, <String>{
      'no_render_view',
      'no_layer',
      'capture_timeout',
      'capture_failed',
      'encode_failed',
    });
    expect(encodedImages, hasLength(4));
    expect(
      encodedImages.map((ui.Image image) => image.debugDisposed),
      everyElement(isTrue),
    );
  });

  testWidgets('captureViewScreenshot gives up after the configured timeout', (
    WidgetTester tester,
  ) async {
    Object? error;
    unawaited(
      captureViewScreenshot(
        views: <ui.FlutterView>[tester.view],
        capture: _FakeViewCapture(stall: true).call,
      ).then<void>((_) {}, onError: (Object e) => error = e),
    );

    const Duration step = Duration(milliseconds: 1);
    await tester.pump(ScreenshotConfig.captureTimeout - step);
    expect(error, isNull);
    await tester.pump(step);
    expect(error, _isUnavailable('capture_timeout'));
  });

  testWidgets('captureViewScreenshot disposes an image that arrives after the '
      'timeout', (WidgetTester tester) async {
    final ui.Image image = await _createOnePixelImage();
    final Completer<ui.Image?> capture = Completer<ui.Image?>();
    Object? error;
    unawaited(
      captureViewScreenshot(
        views: <ui.FlutterView>[tester.view],
        capture: (ui.FlutterView _) => capture.future,
        encodePng: (ui.Image _) async => _paddedPngByteData(),
        timeout: const Duration(milliseconds: 25),
      ).then<void>((_) {}, onError: (Object e) => error = e),
    );
    await tester.pump(const Duration(milliseconds: 25));
    expect(error, _isUnavailable('capture_timeout'));
    expect(image.debugDisposed, isFalse);

    capture.complete(image);
    await tester.pump();

    expect(image.debugDisposed, isTrue);
  });

  testWidgets(
    'captureScreenshot captures a page stack built with a route already '
    'covered (regression: the inspector capture failed with "RenderBox was '
    'not laid out")',
    (WidgetTester tester) async {
      // Both pages are present from the first frame, so the Overlay never
      // lays out the covered one: its render boxes are attached but sizeless.
      await tester.pumpWidget(
        MaterialApp(
          home: Navigator(
            pages: const <Page<void>>[
              MaterialPage<void>(
                key: ValueKey<String>('covered'),
                child: ColoredBox(color: Color(0xFF00FF00)),
              ),
              MaterialPage<void>(
                key: ValueKey<String>('top'),
                child: ColoredBox(
                  color: Color(0xFF0000FF),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: FractionallySizedBox(
                      widthFactor: 0.5,
                      heightFactor: 0.5,
                      child: ColoredBox(color: Color(0xFFFF0000)),
                    ),
                  ),
                ),
              ),
            ],
            onDidRemovePage: (Page<Object?> _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final ScreenshotResult? result = await tester.runAsync(captureScreenshot);
      final ByteData? rgba = await tester.runAsync(
        () => _decodeRgba(result!.pngBase64),
      );

      final double ratio = tester.view.devicePixelRatio;
      final ui.Size physical = tester.view.physicalSize;
      expect(result!.widthPx, physical.width);
      expect(result.heightPx, physical.height);
      // Logical (200, 150) lies in the red top-left quadrant of the 800x600
      // view and (600, 450) in the blue rest, each scaled once by the ratio.
      expect(
        _pixel(rgba!, result.widthPx, 200 * ratio, 150 * ratio),
        0xFFFF0000,
      );
      expect(
        _pixel(rgba, result.widthPx, 600 * ratio, 450 * ratio),
        0xFF0000FF,
      );
    },
  );

  testWidgets(
    'captureScreenshot keeps the physical size of the view at a fractional '
    'ratio',
    (WidgetTester tester) async {
      // At this ratio the logical size times the ratio lands just above the
      // whole physical size, on both axes.
      tester.view.physicalSize = const Size(1600, 800);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const ColoredBox(color: Color(0xFFFF0000)));

      final ScreenshotResult? result = await tester.runAsync(captureScreenshot);

      expect(result!.widthPx, 1600);
      expect(result.heightPx, 800);
    },
  );

  testWidgets(
    'captureScreenshot returns the last frame whole while a resize waits for '
    'its frame',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const ColoredBox(color: Color(0xFFFF0000)));

      // The render view takes the new constraints at once, but its size and
      // its layers stay the last frame's until the next one.
      tester.view.physicalSize = const Size(1600, 800);
      final ScreenshotResult? result = await tester.runAsync(captureScreenshot);
      final ByteData? rgba = await tester.runAsync(
        () => _decodeRgba(result!.pngBase64),
      );

      expect(result!.widthPx, 800);
      expect(result.heightPx, 1600);
      expect(_pixel(rgba!, result.widthPx, 799, 1599), 0xFFFF0000);
    },
  );

  testWidgets(
    'captureScreenshot waits for the frame that repaints a view whose pixel '
    'ratio changed',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const ColoredBox(color: Color(0xFFFF0000)));

      // A new ratio swaps in an empty root layer until the next frame.
      tester.view.devicePixelRatio = 2;
      final ScreenshotResult? result = await tester.runAsync(() async {
        final Future<ScreenshotResult> capture = captureScreenshot();
        await tester.pump();
        return capture;
      });
      final ByteData? rgba = await tester.runAsync(
        () => _decodeRgba(result!.pngBase64),
      );

      expect(result!.widthPx, 800);
      expect(result.heightPx, 600);
      expect(_pixel(rgba!, result.widthPx, 400, 300), 0xFFFF0000);
    },
  );

  testWidgets('captureScreenshot captures a view that paints nothing', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const SizedBox());

    final ScreenshotResult? result = await tester.runAsync(captureScreenshot);

    expect(result!.widthPx, tester.view.physicalSize.width);
    expect(result.heightPx, tester.view.physicalSize.height);
  });

  testWidgets('captureRenderViewLayer picks the render view of the view', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ColoredBox(color: Color(0xFFFF0000)));
    final RenderView other = RenderView(view: _OtherView(tester.view));
    addTearDown(other.dispose);

    // Taking the first render view would find no layer and give no image.
    final ui.Image? image = await tester.runAsync<ui.Image?>(
      () => captureRenderViewLayer(
        tester.view,
        renderViews: <RenderView>[
          other,
          tester.binding.renderViews.singleWhere(
            (RenderView renderView) => renderView.flutterView == tester.view,
          ),
        ],
      ),
    );
    addTearDown(() => image?.dispose());

    expect(image, isNotNull);
    expect(image!.width, tester.view.physicalSize.width);
    expect(image.height, tester.view.physicalSize.height);
  });

  testWidgets('captureRenderViewLayer has no image before the first frame', (
    WidgetTester tester,
  ) async {
    // Detached: the render view has no root layer yet.
    final RenderView detached = RenderView(view: tester.view);
    // Prepared: the root layer exists, but nothing is laid out or painted.
    final PipelineOwner owner = PipelineOwner();
    final RenderView prepared = RenderView(
      view: tester.view,
      configuration: ViewConfiguration.fromView(tester.view),
    )..attach(owner);
    prepared.prepareInitialFrame();
    addTearDown(() {
      prepared.detach();
      owner.dispose();
    });

    expect(
      await captureRenderViewLayer(
        tester.view,
        renderViews: <RenderView>[detached],
      ),
      isNull,
    );
    expect(
      await captureRenderViewLayer(
        tester.view,
        renderViews: <RenderView>[prepared],
      ),
      isNull,
    );
  });

  test('ScreenshotUnavailable carries reason', () {
    expect(
      const ScreenshotUnavailable('no_render_view').reason,
      'no_render_view',
    );
  });
}
