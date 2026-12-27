import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;

import '../errors/app_exception.dart';

/// Callable Cloud Functions over HTTPS, for platforms where the
/// cloud_functions plugin has no native implementation (Windows, Linux).
///
/// Speaks the callable protocol the plugin itself uses
/// (firebase.google.com/docs/functions/callable-reference):
/// ```
///   POST https://<region>-<project>.cloudfunctions.net/<name>
///   Authorization: Bearer <Firebase ID token>
///   {"data": …}  →  {"result": …} | {"error": {"status", "message", "details"}}
/// ```
class CallableHttp {
  CallableHttp({required this.app, required this.region, this.emulatorOrigin, http.Client? client})
      : _client = client ?? http.Client();

  final FirebaseApp app;
  final String region;

  /// e.g. `http://localhost:5001` when running against the emulators.
  final String? emulatorOrigin;
  final http.Client _client;

  Uri url(String name) {
    final project = app.options.projectId;
    final origin = emulatorOrigin;
    return origin != null
        ? Uri.parse('$origin/$project/$region/$name')
        : Uri.parse('https://$region-$project.cloudfunctions.net/$name');
  }

  Future<Map<String, dynamic>> call(String name, Map<String, dynamic>? data, {Duration timeout = const Duration(seconds: 60)}) async {
    final token = await FirebaseAuth.instanceFor(app: app).currentUser?.getIdToken();
    final http.Response res;
    try {
      res = await _client
          .post(
            url(name),
            headers: {
              'Content-Type': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'data': data ?? const <String, dynamic>{}}),
          )
          .timeout(timeout);
    } on TimeoutException catch (e) {
      throw AppException('The server is not reachable. Check your connection and try again.', code: 'deadline-exceeded', cause: e);
    } catch (e) {
      throw AppException('No internet connection.', code: 'network', cause: e);
    }
    return parseResponse(res.statusCode, res.body);
  }

  /// The callable response body, or the error it carries as an [AppException]
  /// with the same codes and messages the plugin would give.
  static Map<String, dynamic> parseResponse(int status, String body) {
    Object? decoded;
    try {
      decoded = body.isEmpty ? null : jsonDecode(body);
    } catch (_) {
      decoded = null;
    }
    final map = decoded is Map ? Map<String, dynamic>.from(decoded) : const <String, dynamic>{};
    final error = map['error'];
    if (error is Map || status >= 400) {
      final e = error is Map ? Map<String, dynamic>.from(error) : const <String, dynamic>{};
      final code = statusToCode((e['status'] as String?) ?? _httpStatusName(status));
      final details = e['details'];
      final message = (e['message'] as String?) ?? '';
      throw AppException(
        switch (code) {
          'unavailable' || 'deadline-exceeded' when message.isEmpty => 'The server is not reachable. Check your connection and try again.',
          'internal' => 'Something went wrong on our side. Please try again.',
          _ => message.isEmpty ? 'Something went wrong. Please try again.' : message,
        },
        code: code,
        retryAfterSeconds: details is Map ? (details['retryAfterSeconds'] as num?)?.toInt() : null,
        cause: e,
      );
    }
    final result = decodeValue(map['result']);
    return result is Map ? Map<String, dynamic>.from(result) : <String, dynamic>{};
  }

  /// "PERMISSION_DENIED" → "permission-denied" (the plugin's codes).
  static String statusToCode(String status) => status.toLowerCase().replaceAll('_', '-');

  static String _httpStatusName(int status) => switch (status) {
        400 => 'INVALID_ARGUMENT',
        401 => 'UNAUTHENTICATED',
        403 => 'PERMISSION_DENIED',
        404 => 'NOT_FOUND',
        409 => 'ALREADY_EXISTS',
        429 => 'RESOURCE_EXHAUSTED',
        503 => 'UNAVAILABLE',
        504 => 'DEADLINE_EXCEEDED',
        _ => 'INTERNAL',
      };

  /// Large integers come back wrapped as protobuf Int64Value objects.
  static Object? decodeValue(Object? v) {
    if (v is Map) {
      final type = v['@type'];
      if (type is String && type.endsWith('Int64Value') || type is String && type.endsWith('UInt64Value')) {
        return int.tryParse('${v['value']}') ?? v['value'];
      }
      return v.map((k, x) => MapEntry('$k', decodeValue(x)));
    }
    if (v is List) return v.map(decodeValue).toList();
    return v;
  }
}
