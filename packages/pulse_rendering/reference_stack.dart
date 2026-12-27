// Standalone pinned Flutter reference probe. No Pulse runtime dependency.
import 'package:flutter/rendering.dart';

void main() {
  final ink = RenderPointerListener(behavior: HitTestBehavior.opaque);
  final front = RenderTransform(
    transform: Matrix4.translationValues(4, 0, 0),
    child: ink,
  );
  final stack = RenderStack(
    alignment: Alignment.topLeft,
    children: [RenderPointerListener(behavior: HitTestBehavior.opaque), front],
  );
  (front.parentData! as StackParentData)
    ..left = 10
    ..right = 20
    ..bottom = 5
    ..height = 15;
  stack.layout(BoxConstraints.tight(const Size(100, 60)));
  final hits = BoxHitTestResult();
  stack.hitTest(hits, position: const Offset(24, 46));
  final first = hits.path.first as BoxHitTestEntry;
  print([(front.parentData! as StackParentData).offset, ink.size, first.target == ink,
    first.localPosition, hits.path.length]);

  final small = RenderConstrainedBox(
    additionalConstraints: BoxConstraints.tight(const Size(20, 10)),
  );
  final big = RenderConstrainedBox(additionalConstraints: const BoxConstraints());
  final row = RenderFlex(textDirection: TextDirection.ltr, children: [small, big]);
  (small.parentData! as FlexParentData)
    ..flex = 1
    ..fit = FlexFit.loose;
  (big.parentData! as FlexParentData)
    ..flex = 3
    ..fit = FlexFit.tight;
  row.layout(BoxConstraints.tight(const Size(800, 600)));
  print([small.size.width, big.size.width, (big.parentData! as FlexParentData).offset.dx]);
}
