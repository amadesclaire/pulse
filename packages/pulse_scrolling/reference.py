"""Run the pinned BouncingScrollPhysics methods against a minimal metrics record."""
from pathlib import Path
import subprocess
import tempfile

sdk = Path("/opt/homebrew/share/flutter")
revision = subprocess.check_output(["git", "-C", sdk, "rev-parse", "HEAD"], text=True)
assert revision.strip() == "6655482ec06e547f90abf8ae7590466f4415978d"
source = (sdk / "packages/flutter/lib/src/widgets/scroll_physics.dart").read_text()
start = source.index("  double frictionFactor(")
end = source.index("  @override", source.index("  static double _applyFriction(", start))
with tempfile.NamedTemporaryFile(dir=Path(__file__).parent, suffix=".dart", mode="w") as f:
    f.write("""// Copyright 2014 The Flutter Authors. See LICENSE.flutter.
import 'dart:math' as math;
enum ScrollDecelerationRate { normal, fast }
class ScrollMetrics {
  final double pixels;
  ScrollMetrics(this.pixels);
  double get minScrollExtent => 0;
  double get maxScrollExtent => 200;
  double get viewportDimension => 100;
  bool get outOfRange => pixels < 0 || pixels > 200;
}
class Probe {
  final decelerationRate = ScrollDecelerationRate.normal;
""")
    f.write(source[start:end])
    f.write("""
}
void main() {
  for (final (pixels, offset) in [(-50.0, 10.0), (-50.0, -10.0), (250.0, -10.0), (202.0, 10.0)]) {
    print(Probe().applyPhysicsToUserOffset(ScrollMetrics(pixels), offset));
  }
}
""")
    f.flush()
    subprocess.run([sdk / "bin/cache/dart-sdk/bin/dart", "--disable-dart-dev", f.name], check=True)
