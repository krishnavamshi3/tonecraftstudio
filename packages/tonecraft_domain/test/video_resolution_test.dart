import 'package:test/test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

void main() {
  test('new projects generate clips at 720p', () {
    expect(const Deliverables().resolution, VideoResolution.p720);
  });

  test('a stored 1080p/4k (older project) is treated as 720p', () {
    expect(VideoResolution.fromWire('1080p'), VideoResolution.p720);
    expect(VideoResolution.fromWire('4k'), VideoResolution.p720);
    expect(VideoResolution.fromWire(null), VideoResolution.p720);
  });

  test('360p and 720p are kept as stored', () {
    expect(VideoResolution.fromWire('360p'), VideoResolution.p360);
    expect(VideoResolution.fromWire('720p'), VideoResolution.p720);
  });
}
