import 'package:intl/intl.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';

import '../data/countries.dart';

/// Chat list stamp: 14:05 today, "Yesterday", weekday this week, else date.
String chatListStamp(DateTime? t, {DateTime? now}) {
  if (t == null) return '';
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(t.year, t.month, t.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return DateFormat.Hm().format(t);
  if (diff == 1) return 'Yesterday';
  if (diff < 7) return DateFormat.EEEE().format(t);
  return DateFormat('dd/MM/yy').format(t);
}

String timeOfDay(DateTime? t) => t == null ? '' : DateFormat.Hm().format(t);

/// Day separator inside a conversation.
String daySeparator(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(t.year, t.month, t.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  if (diff < 7) return DateFormat.EEEE().format(t);
  return DateFormat.yMMMMd().format(t);
}

String lastSeenLabel(DateTime? t, {DateTime? now}) {
  if (t == null) return '';
  final n = now ?? DateTime.now();
  final mins = n.difference(t).inMinutes;
  if (mins < 1) return 'last seen just now';
  final stamp = chatListStamp(t, now: n);
  if (stamp.contains(':')) return 'last seen today at $stamp';
  if (stamp == 'Yesterday')
    return 'last seen yesterday at ${DateFormat.Hm().format(t)}';
  return 'last seen $stamp';
}

String durationLabel(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

String fileSizeLabel(int? bytes) {
  if (bytes == null || bytes <= 0) return '';
  const units = ['B', 'KB', 'MB', 'GB'];
  var size = bytes.toDouble();
  var i = 0;
  while (size >= 1024 && i < units.length - 1) {
    size /= 1024;
    i++;
  }
  return '${size.toStringAsFixed(i == 0 ? 0 : 1)} ${units[i]}';
}

/// Like [fileSizeLabel], but "0 MB" for nothing (totals on the data screens).
String dataSizeLabel(int bytes) => bytes <= 0 ? '0 MB' : fileSizeLabel(bytes);

/// Validate a national number for a country; returns E.164 or an error message.
({String? e164, String? error}) validatePhone(
  Country country,
  String national,
) {
  final digits = national.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return (e164: null, error: 'Enter your phone number');
  try {
    final parsed = PhoneNumber.parse(
      digits,
      callerCountry: IsoCode.values.byName(country.code),
    );
    if (!parsed.isValid())
      return (
        e164: null,
        error: 'That number does not look right for ${country.name}',
      );
    return (e164: '+${parsed.countryCode}${parsed.nsn}', error: null);
  } catch (_) {
    return (
      e164: null,
      error: 'That number does not look right for ${country.name}',
    );
  }
}

/// Normalise a phone-book entry to E.164 (default region = the user's own).
String? toE164(String raw, {String defaultCountry = kDefaultCountryCode}) {
  final cleaned = raw.replaceAll(RegExp(r'[^\d+]'), '');
  if (cleaned.length < 6) return null;
  try {
    final parsed = PhoneNumber.parse(
      cleaned,
      callerCountry: IsoCode.values.byName(defaultCountry),
    );
    return parsed.isValid() ? '+${parsed.countryCode}${parsed.nsn}' : null;
  } catch (_) {
    return null;
  }
}

/// "+27821234567" -> "+27 82 123 4567".
String prettyPhone(String? e164) {
  if (e164 == null || e164.isEmpty) return '';
  try {
    final p = PhoneNumber.parse(e164);
    return '+${p.countryCode} ${p.format(format: PhoneNumberFormat.nsn)}';
  } catch (_) {
    return e164;
  }
}

/// Initials for an avatar placeholder (rune-safe, so emoji names do not split).
String initials(String name) {
  String first(String s) => String.fromCharCode(s.runes.first);
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty && !p.startsWith('+'))
      .toList();
  if (parts.isEmpty) return '';
  if (parts.length == 1) {
    final r = parts.first.runes.take(2).map(String.fromCharCode).join();
    return r.toUpperCase();
  }
  return (first(parts.first) + first(parts.last)).toUpperCase();
}

/// Format currency in South African Rand
String formatCurrency(double amount) {
  final formatter = NumberFormat.currency(symbol: 'R ', decimalDigits: 2);
  return formatter.format(amount);
}

/// Format timestamp for display
String formatTimestamp(DateTime timestamp) {
  final now = DateTime.now();
  final diff = now.difference(timestamp);

  if (diff.inDays == 0) {
    return 'Today at ${DateFormat.Hm().format(timestamp)}';
  } else if (diff.inDays == 1) {
    return 'Yesterday at ${DateFormat.Hm().format(timestamp)}';
  } else if (diff.inDays < 7) {
    return DateFormat.EEEE().format(timestamp) +
        ' at ' +
        DateFormat.Hm().format(timestamp);
  } else {
    return DateFormat('dd MMM yyyy').format(timestamp);
  }
}
