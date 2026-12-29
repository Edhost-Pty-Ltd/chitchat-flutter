import 'package:chitchat/features/calls/data/call_data_mode.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart';

void main() {
  test('data saver sends one small stream', () {
    final o = callRoomOptions(saveData: true);
    expect(o.defaultCameraCaptureOptions.params.dimensions.height, 360);
    expect(o.defaultVideoPublishOptions.simulcast, isFalse);
    expect(o.defaultVideoPublishOptions.videoEncoding?.maxBitrate, 350000);
    expect(o.defaultVideoPublishOptions.videoEncoding?.maxFramerate, 15);
    expect(o.adaptiveStream, isTrue);
  });

  test('best quality keeps the defaults (720p, simulcast)', () {
    final o = callRoomOptions(saveData: false);
    expect(o.defaultCameraCaptureOptions.params.dimensions.height, VideoParametersPresets.h720_169.dimensions.height);
    expect(o.defaultVideoPublishOptions.simulcast, isTrue);
    expect(o.defaultScreenShareCaptureOptions.useiOSBroadcastExtension, isTrue);
  });
}
