import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/app_sheet.dart';

/// Why a link looks risky. We only warn: the person always decides.
class LinkVerdict {
  const LinkVerdict(this.uri, this.reasons);
  final Uri uri;
  final List<String> reasons;
  bool get suspicious => reasons.isNotEmpty;
  String get host => uri.host;
}

/// Link shorteners hide where the link goes.
const kShortenerHosts = {
  'bit.ly', 'tinyurl.com', 't.co', 'goo.gl', 'ow.ly', 'is.gd', 'buff.ly', 'rebrand.ly', 'cutt.ly',
  'shorturl.at', 'tiny.cc', 'rb.gy', 'lnkd.in', 'bl.ink', 'soo.gd', 's.id', 'v.gd', 'clck.ru', 'shorte.st',
};

/// Top-level domains that are mostly used for throwaway and scam sites.
const kRiskyTlds = {
  'tk', 'ml', 'ga', 'cf', 'gq', 'top', 'xyz', 'click', 'icu', 'cyou', 'zip', 'mov', 'country', 'kim',
  'loan', 'work', 'support', 'buzz', 'monster', 'rest', 'sbs', 'men', 'review',
};

final _ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');
final _numericHost = RegExp(r'^(0x[0-9a-f]+|\d+)$', caseSensitive: false);
final _urlInText = RegExp(r'(https?://[^\s]+)', caseSensitive: false);
final _domainLike = RegExp(r'^(?:https?://)?([a-z0-9-]+(?:\.[a-z0-9-]+)+)(?:[/?#:].*)?$', caseSensitive: false);

/// The last two labels of a host ("pay.example.co.za" -> "co.za" is too short, so ZA-style
/// second level domains keep three). Good enough to tell "mybank.com" from "mybank.com.evil.xyz".
String registrableDomain(String host) {
  final parts = host.toLowerCase().split('.');
  if (parts.length <= 2) return host.toLowerCase();
  const secondLevel = {'co', 'com', 'org', 'net', 'gov', 'ac', 'edu'};
  final tail = parts.sublist(parts.length - 2);
  if (secondLevel.contains(tail.first) && tail.last.length == 2 && parts.length >= 3) {
    return parts.sublist(parts.length - 3).join('.');
  }
  return tail.join('.');
}

/// Assess [url]. [displayText] is what the person sees when the text differs from the target.
LinkVerdict assessLink(String url, {String? displayText}) {
  final raw = url.trim();
  final uri = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
  if (uri == null || uri.host.isEmpty) return LinkVerdict(Uri(), const []);
  final host = uri.host.toLowerCase();
  final reasons = <String>[];

  final labels = host.split('.');
  // Uri percent-encodes non-ASCII hosts, so look at the raw text as well.
  final authority = raw.contains('://') ? raw.split('://').skip(1).join('://').split(RegExp(r'[/?#]')).first : raw.split(RegExp(r'[/?#]')).first;
  if (labels.any((l) => l.startsWith('xn--')) || host.contains('%') || authority.codeUnits.any((c) => c > 127)) {
    reasons.add('The address uses special characters that can imitate a trusted site.');
  }
  if (kShortenerHosts.contains(host) || kShortenerHosts.contains(registrableDomain(host))) {
    reasons.add('It is a shortened link, so the real destination is hidden.');
  }
  if (_ipv4.hasMatch(host) || host.contains(':') || (labels.length == 1 && _numericHost.hasMatch(host))) {
    reasons.add('It goes to a number address instead of a website name.');
  }
  if (labels.length > 1 && kRiskyTlds.contains(labels.last)) {
    reasons.add('Addresses ending in .${labels.last} are often used by scammers.');
  }
  if (uri.scheme == 'http') {
    reasons.add('It is not secure (http), so what you type can be seen by others.');
  }
  if (uri.userInfo.isNotEmpty) {
    reasons.add('The address contains an @ sign, a trick that disguises the real site.');
  }
  final shown = displayText?.trim();
  if (shown != null && shown.isNotEmpty && shown != raw) {
    final m = _domainLike.firstMatch(shown);
    if (m != null && registrableDomain(m.group(1)!) != registrableDomain(host)) {
      reasons.add('The link says ${m.group(1)} but opens $host.');
    }
  }
  return LinkVerdict(uri, reasons);
}

/// Every link in [text] that looks risky.
List<LinkVerdict> suspiciousLinksIn(String? text) {
  if (text == null || text.isEmpty) return const [];
  return [
    for (final m in _urlInText.allMatches(text))
      if (assessLink(m.group(1)!.replaceAll(RegExp(r'[).,;!?]+$'), '')).suspicious) assessLink(m.group(1)!.replaceAll(RegExp(r'[).,;!?]+$'), '')),
  ];
}

/// Opens [url] in the browser, after a warning sheet when it looks risky.
Future<void> openLinkSafely(BuildContext context, String url, {String? displayText}) async {
  final verdict = assessLink(url, displayText: displayText);
  if (verdict.suspicious) {
    final open = await showAppSheet<bool>(
      context: context,
      builder: (c) => LinkWarningSheet(verdict: verdict),
    );
    if (open != true) return;
  }
  final uri = verdict.uri.host.isEmpty ? Uri.tryParse(url) : verdict.uri;
  if (uri == null) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// "This link looks suspicious": shows the real host and the reasons.
class LinkWarningSheet extends StatelessWidget {
  const LinkWarningSheet({super.key, required this.verdict});
  final LinkVerdict verdict;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const amber = Color(0xFFF59E0B);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.xl, Gap.lg, Gap.xl, Gap.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: amber.withValues(alpha: 0.16), shape: BoxShape.circle),
                child: const Icon(Icons.warning_amber_rounded, color: amber),
              ),
              Gap.w12,
              Expanded(child: Text('This link looks suspicious', style: theme.textTheme.titleLarge)),
            ]),
            Gap.h16,
            Text('It opens', style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: Gap.xs, bottom: Gap.md),
              padding: const EdgeInsets.all(Gap.md),
              decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(Radii.md)),
              child: SelectableText(verdict.host, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            for (final r in verdict.reasons)
              Padding(
                padding: const EdgeInsets.only(bottom: Gap.sm),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Padding(padding: EdgeInsets.only(top: 3), child: Icon(Icons.circle, size: 7, color: amber)),
                  Gap.w12,
                  Expanded(child: Text(r, style: theme.textTheme.bodyMedium)),
                ]),
              ),
            Gap.h8,
            Text('Do not enter passwords, card numbers or one-time codes on a page you reached from an unknown link.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            Gap.h16,
            FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('Go back')),
            Gap.h8,
            TextButton(onPressed: () => Navigator.pop(context, true), child: Text('Open anyway', style: TextStyle(color: theme.colorScheme.error))),
          ],
        ),
      ),
    );
  }
}

/// A small amber line under a message that contains a risky link.
class SuspiciousLinkNote extends StatelessWidget {
  const SuspiciousLinkNote({super.key, required this.text, required this.child});
  final String? text;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (suspiciousLinksIn(text).isEmpty) return child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.warning_amber_rounded, size: 14, color: Color(0xFFF59E0B)),
            SizedBox(width: 4),
            Flexible(child: Text('Suspicious link. Tap to see why.', style: TextStyle(fontSize: 12, color: Color(0xFFF59E0B), fontWeight: FontWeight.w600))),
          ]),
        ),
      ],
    );
  }
}
