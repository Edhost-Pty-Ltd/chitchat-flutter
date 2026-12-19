import 'package:chitchat/features/calls/services/native_call_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_test/flutter_test.dart';

/// The plugin's event channel keeps ONE receiver: a second listen() used to
/// take Answer away from the call controller. Both listeners must get it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every listener receives CallKit Answer, and the channel is opened once', () async {
    const channel = EventChannel('flutter_callkit_incoming_events');
    var listens = 0;
    MockStreamHandlerEventSink? sink;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockStreamHandler(
      channel,
      MockStreamHandler.inline(onListen: (args, events) {
        listens++;
        sink = events; // like the plugin: the latest listen wins
      }),
    );

    final controller = <CallEvent?>[];
    final tokenSaver = <CallEvent?>[];
    final a = NativeCallUi.events.listen(controller.add); // call controller (start-up)
    final b = NativeCallUi.events.listen(tokenSaver.add); // VoIP token saver (sign-in)
    await pumpEventQueue();

    sink!.success({
      'event': CallEventConstants.actionCallAccept,
      'body': {'id': 'call-1', 'nameCaller': 'Ann', 'type': 0},
    });
    await pumpEventQueue();

    expect(listens, 1);
    expect(controller.single, isA<CallEventActionCallAccept>());
    expect(tokenSaver.single, isA<CallEventActionCallAccept>());
    expect((controller.single as CallEventActionCallAccept).callKitParams.id, 'call-1');
    await a.cancel();
    await b.cancel();
  });
}
