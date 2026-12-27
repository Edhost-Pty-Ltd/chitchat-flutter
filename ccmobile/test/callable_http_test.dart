import 'package:chitchat/core/errors/app_exception.dart';
import 'package:chitchat/core/firebase/callable_http.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('callable protocol over HTTPS (Windows/Linux)', () {
    test('returns the result map', () {
      expect(CallableHttp.parseResponse(200, '{"result":{"meetingId":"m1","invited":2}}'), {'meetingId': 'm1', 'invited': 2});
      expect(CallableHttp.parseResponse(200, '{"result":null}'), <String, dynamic>{});
    });

    // Bodies recorded from the deployed functions (africa-south1).
    test('maps server errors to the plugin codes and messages', () {
      expect(
        () => CallableHttp.parseResponse(401, '{"error":{"message":"Sign in first","status":"UNAUTHENTICATED"}}'),
        throwsA(isA<AppException>().having((e) => e.code, 'code', 'unauthenticated').having((e) => e.message, 'message', 'Sign in first')),
      );
      expect(
        () => CallableHttp.parseResponse(400, '{"error":{"message":"phone: Too small","status":"INVALID_ARGUMENT"}}'),
        throwsA(isA<AppException>().having((e) => e.code, 'code', 'invalid-argument')),
      );
      expect(
        () => CallableHttp.parseResponse(429, '{"error":{"message":"Too many attempts. Try again in 30s","status":"RESOURCE_EXHAUSTED","details":{"retryAfterSeconds":30}}}'),
        throwsA(isA<AppException>().having((e) => e.retryAfterSeconds, 'retry', 30)),
      );
      expect(
        () => CallableHttp.parseResponse(500, '{"error":{"message":"INTERNAL","status":"INTERNAL"}}'),
        throwsA(isA<AppException>().having((e) => e.message, 'message', 'Something went wrong on our side. Please try again.')),
      );
    });

    test('an HTTP failure without a body still becomes an error', () {
      expect(() => CallableHttp.parseResponse(503, ''), throwsA(isA<AppException>().having((e) => e.code, 'code', 'unavailable')));
    });

    test('unwraps 64-bit integers', () {
      expect(CallableHttp.decodeValue({'n': {'@type': 'type.googleapis.com/google.protobuf.Int64Value', 'value': '9007199254740993'}}), {'n': 9007199254740993});
    });
  });
}
