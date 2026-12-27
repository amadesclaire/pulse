// Independent dart:ui probe for the nested scene in compositor_tests.blood.
import 'dart:async';
import 'dart:ui';

Future<void> main() async {
  final keepAlive = Timer(const Duration(seconds: 5), () => throw StateError("timeout"));
  final recorder = PictureRecorder();
  Canvas(recorder).drawRect(
    const Rect.fromLTWH(0, 0, 10, 10),
    Paint()..color = const Color(0x7f000000),
  );
  final picture = recorder.endRecording();
  final builder = SceneBuilder()
    ..pushOffset(10, -4)
    ..pushClipRect(const Rect.fromLTRB(2, 1, 12, 12), clipBehavior: Clip.hardEdge)
    ..pushClipRRect(RRect.fromLTRBR(0, 3, 9, 15, const Radius.circular(2)))
    ..pushOpacity(128, offset: const Offset(1, 2))
    ..addPicture(const Offset(3, 2), picture);
  final scene = builder.build();
  final image = scene.toImageSync(32, 16);
  final bytes = (await image.toByteData())!;
  int alpha(int x, int y) => bytes.getUint8((32 * y + x) * 4 + 3);
  print('alpha center,left,right,bottom = '
      '${alpha(16, 4)},${alpha(13, 4)},${alpha(19, 4)},${alpha(16, 8)}');
  image.dispose();
  scene.dispose();
  picture.dispose();
  keepAlive.cancel();
}
