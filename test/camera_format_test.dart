import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/core/utils/camera_format.dart';

void main() {
  test('shutter speeds read like a camera', () {
    expect(CameraFormat.shutter(4000000), '1/250');
    expect(CameraFormat.shutter(125000), '1/8000');
    expect(CameraFormat.shutter(16666667), '1/60');
    expect(CameraFormat.shutter(500000000), '0.5s');
    expect(CameraFormat.shutter(2000000000), '2s');
    expect(CameraFormat.shutter(30000000000), '30s');
  });

  test('EV from index and step', () {
    expect(CameraFormat.ev(0, 1 / 6), '0.0');
    expect(CameraFormat.ev(4, 1 / 6), '+0.7');
    expect(CameraFormat.ev(-8, 1 / 6), '−1.3');
  });

  test('focus distance from diopters', () {
    expect(CameraFormat.focusDistance(0), '∞');
    expect(CameraFormat.focusDistance(0.5), '2 m');
    expect(CameraFormat.focusDistance(4), '25 cm');
    expect(CameraFormat.focusDistance(10), '10 cm');
  });

  test('zoom and megapixels', () {
    expect(CameraFormat.zoom(1), '1×');
    expect(CameraFormat.zoom(0.6), '0.6×');
    expect(CameraFormat.zoom(2.25), '2.3×');
    expect(CameraFormat.megapixels(4080, 3060), '12.5 MP');
  });

  test('ISO stops stay within the camera range and include its ends', () {
    final stops = CameraFormat.isoStops(55, 3200);
    expect(stops.first, 55);
    expect(stops.last, 3200);
    expect(stops, contains(100));
    expect(stops.every((v) => v >= 55 && v <= 3200), isTrue);
  });

  test('shutter stops stay within the camera range', () {
    final stops = CameraFormat.shutterStops(100000, 1000000000);
    expect(stops.first, 100000);
    expect(stops.last, 1000000000);
    expect(stops, contains(4000000)); // 1/250
    expect(stops, isNot(contains(2000000000)));
    expect(CameraFormat.nearest(stops, 4100000), 4000000);
  });
}
