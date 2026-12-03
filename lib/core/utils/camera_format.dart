/// Human-readable camera values and the stop lists offered by the pro controls.
abstract final class CameraFormat {
  /// 1/8000 … 1/2 as "1/N", 0.5 s and longer as seconds ("0.5s", "2s", "30s").
  static String shutter(int ns) {
    final seconds = ns / 1e9;
    if (seconds >= 0.3) {
      final v = seconds >= 10 ? seconds.round().toString() : _trim(seconds.toStringAsFixed(1));
      return '${v}s';
    }
    return '1/${(1 / seconds).round()}';
  }

  static String iso(int iso) => 'ISO $iso';

  /// EV from a compensation index and step, e.g. "+0.7", "−1.3", "0.0".
  static String ev(int index, double step) {
    final v = index * step;
    if (v.abs() < 0.05) return '0.0';
    final sign = v > 0 ? '+' : '−';
    return '$sign${v.abs().toStringAsFixed(1)}';
  }

  /// Diopters → distance. 0 diopters is infinity.
  static String focusDistance(double diopters) {
    if (diopters <= 0.01) return '∞';
    final meters = 1 / diopters;
    if (meters >= 1) return '${_trim(meters.toStringAsFixed(1))} m';
    return '${(meters * 100).round()} cm';
  }

  static String kelvin(int k) => '${k}K';

  static String zoom(double ratio) {
    final s = ratio >= 10 ? ratio.toStringAsFixed(0) : _trim(ratio.toStringAsFixed(1));
    return '$s×';
  }

  static String megapixels(double width, double height) => '${(width * height / 1e6).toStringAsFixed(1)} MP';

  static String _trim(String s) => s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;

  /// Third-stop ISO scale, limited to [min, max] with the range ends included.
  static List<int> isoStops(int min, int max) {
    const scale = [
      25,
      32,
      40,
      50,
      64,
      80,
      100,
      125,
      160,
      200,
      250,
      320,
      400,
      500,
      640,
      800,
      1000,
      1250,
      1600,
      2000,
      2500,
      3200,
      4000,
      5000,
      6400,
      8000,
      10000,
      12800,
      16000,
      20000,
      25600,
      51200,
      102400,
    ];
    return {
      min,
      for (final v in scale)
        if (v > min && v < max) v,
      max,
    }.toList()..sort();
  }

  /// Common shutter speeds (ns) within [minNs, maxNs], range ends included.
  static List<int> shutterStops(int minNs, int maxNs) {
    const denominators = [
      8000,
      6400,
      5000,
      4000,
      3200,
      2500,
      2000,
      1600,
      1250,
      1000,
      800,
      640,
      500,
      400,
      320,
      250,
      200,
      160,
      125,
      100,
      80,
      60,
      50,
      40,
      30,
      25,
      20,
      15,
      13,
      10,
      8,
      6,
      5,
      4,
      3,
    ];
    const seconds = [0.5, 1, 2, 4, 8, 15, 30];
    final values = <int>{for (final d in denominators) (1e9 / d).round(), for (final s in seconds) (s * 1e9).round()};
    return {
      minNs,
      for (final v in values)
        if (v > minNs && v < maxNs) v,
      maxNs,
    }.toList()..sort();
  }

  /// The stop in [stops] closest to [value].
  static int nearest(List<int> stops, int value) =>
      stops.reduce((a, b) => (a - value).abs() <= (b - value).abs() ? a : b);
}
