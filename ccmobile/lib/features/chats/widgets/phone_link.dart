import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/routing/routes.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../calls/providers/call_controller.dart';
import '../data/chat_repository.dart';

// ── Finding phone numbers in message text ────────────────────────────────────

/// A phone number as people type it: starts with + or 0, then digits with
/// optional spaces, dashes, dots or brackets ("082 123 4567", "+27 82-123-4567",
/// "(011) 555 1234"). Not part of a word, a link or an email address.
final _phoneRe = RegExp(r'(?<![\w@/#=+.])(?:\+|0)[\d(][\d\s().-]{6,18}\d(?![\w@])');

/// A real number (9 to 15 digits that parse for the user's country), as E.164.
String? phoneInText(String raw) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 9 || digits.length > 15) return null;
  // Three or more spaces in a row is a table or spacing, not one number.
  if (RegExp(r'\s{2,}').hasMatch(raw)) return null;
  return toE164(raw);
}

/// [text] split into plain parts and phone numbers.
List<({String text, String? e164})> splitPhones(String text) {
  final out = <({String text, String? e164})>[];
  var cursor = 0;
  for (final m in _phoneRe.allMatches(text)) {
    final e164 = phoneInText(m.group(0)!);
    if (e164 == null) continue;
    if (m.start > cursor) out.add((text: text.substring(cursor, m.start), e164: null));
    out.add((text: m.group(0)!, e164: e164));
    cursor = m.end;
  }
  if (cursor < text.length) out.add((text: text.substring(cursor), e164: null));
  return out;
}

/// Plain text spans with phone numbers underlined and tappable.
List<InlineSpan> phoneSpans(BuildContext context, String text, TextStyle linkStyle, InlineSpan Function(String) plain) => [
      for (final part in splitPhones(text))
        if (part.e164 == null)
          plain(part.text)
        else
          TextSpan(
            text: part.text,
            style: linkStyle.copyWith(decoration: TextDecoration.underline),
            recognizer: TapGestureRecognizer()..onTap = () => showPhoneActions(context, part.e164!),
          ),
    ];

/// For Linkify (captions, link previews): the same rules as [phoneSpans].
class ChatPhoneElement extends LinkableElement {
  ChatPhoneElement(String text, this.e164) : super(text, 'tel:$e164');
  final String e164;
}

class ChatPhoneLinkifier extends Linkifier {
  const ChatPhoneLinkifier();

  @override
  List<LinkifyElement> parse(List<LinkifyElement> elements, LinkifyOptions options) => [
        for (final e in elements)
          if (e is TextElement)
            for (final part in splitPhones(e.text))
              part.e164 == null ? TextElement(part.text) : ChatPhoneElement(part.text, part.e164!)
          else
            e,
      ];
}

/// Links, emails and phone numbers, in that order.
const chatLinkifiers = <Linkifier>[UrlLinkifier(), EmailLinkifier(), ChatPhoneLinkifier()];

// ── The sheet ────────────────────────────────────────────────────────────────

/// Lookups in this session: e164 → the ChitChat account (or none).
final _lookups = <String, Map<String, dynamic>?>{};

/// Tap on a number: on ChitChat → chat, voice and video call; not on
/// ChitChat → a clear notice, then call with the phone (or invite).
Future<void> showPhoneActions(BuildContext context, String e164) {
  HapticFeedback.selectionClick();
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _PhoneSheet(e164: e164),
  );
}

class _PhoneSheet extends ConsumerStatefulWidget {
  const _PhoneSheet({required this.e164});
  final String e164;

  @override
  ConsumerState<_PhoneSheet> createState() => _PhoneSheetState();
}

class _PhoneSheetState extends ConsumerState<_PhoneSheet> {
  bool _loading = true;
  Map<String, dynamic>? _user;
  String? _error;

  @override
  void initState() {
    super.initState();
    _lookup();
  }

  Future<void> _lookup() async {
    if (_lookups.containsKey(widget.e164)) {
      setState(() {
        _user = _lookups[widget.e164];
        _loading = false;
      });
      return;
    }
    try {
      final found = await ref.read(functionsApiProvider).matchContacts([widget.e164]);
      final user = found.where((m) => m['phoneNumber'] == widget.e164).firstOrNull ?? found.firstOrNull;
      _lookups[widget.e164] = user;
      if (mounted) setState(() => _user = user);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not check this number. You can still call it.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  BuildContext? get _appContext => ref.read(goRouterProvider).routerDelegate.navigatorKey.currentContext;

  Future<void> _chat(String uid) async {
    Navigator.pop(context);
    final ctx = _appContext;
    try {
      final chatId = await ref.read(chatRepositoryProvider).openDirectChat(uid);
      if (ctx != null && ctx.mounted) GoRouter.of(ctx).push(Routes.chat(chatId));
    } catch (e) {
      if (ctx != null && ctx.mounted) showError(ctx, e);
    }
  }

  Future<void> _call(String uid, {required bool video}) async {
    final name = _user?['displayName'] as String?;
    final photo = _user?['photoPath'] as String?;
    Navigator.pop(context);
    final ctx = _appContext;
    if (ctx != null && ctx.mounted) {
      await ref.read(callControllerProvider.notifier).startCall(ctx, uid, video: video, title: name, photoPath: photo);
    }
  }

  Future<void> _phoneCall() async {
    Navigator.pop(context);
    await launchUrl(Uri.parse('tel:${widget.e164}'));
  }

  Future<void> _invite() async {
    final message = ref.read(brandProvider).inviteMessage;
    final body = Uri.encodeComponent(message);
    Navigator.pop(context);
    final uri = Uri.parse(PlatformInfo.isIOS ? 'sms:${widget.e164}&body=$body' : 'sms:${widget.e164}?body=$body');
    try {
      if (await launchUrl(uri)) return;
    } catch (_) {}
    await SharePlus.instance.share(ShareParams(text: message));
  }

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.e164));
    Navigator.pop(context);
    final ctx = _appContext;
    if (ctx != null && ctx.mounted) showSnack(ctx, 'Number copied');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brand = ref.watch(brandProvider);
    final mine = ref.watch(authUserProvider).value?.phoneNumber == widget.e164;
    final user = _user;
    final uid = user?['uid'] as String?;
    final name = (user?['displayName'] as String?)?.trim();
    final pretty = prettyPhone(widget.e164);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Who
            Row(children: [
              if (uid != null)
                Avatar(name: name ?? pretty, photoPath: user?['photoPath'] as String?, size: 56)
              else
                CircleAvatar(
                  radius: 28,
                  backgroundColor: scheme.surfaceContainerHighest,
                  child: Icon(Icons.phone_rounded, color: scheme.onSurfaceVariant),
                ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(mine ? 'Your number' : (name?.isNotEmpty == true ? name! : pretty),
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  if (name?.isNotEmpty == true || mine) Text(pretty, style: TextStyle(color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 4),
                  if (_loading)
                    Row(children: [
                      const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 8),
                      Text('Checking ${brand.appName}…', style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                    ])
                  else if (uid != null)
                    _Badge(icon: Icons.verified_rounded, text: 'On ${brand.appName}', colour: brand.primary),
                ]),
              ),
            ]),
            const SizedBox(height: 18),

            if (!_loading && uid != null && !mine) ...[
              Row(children: [
                Expanded(child: _Action(icon: Icons.chat_bubble_rounded, label: 'Message', colour: brand.primary, onTap: () => _chat(uid))),
                const SizedBox(width: 10),
                Expanded(child: _Action(icon: Icons.call_rounded, label: 'Voice call', colour: const Color(0xFF22C55E), onTap: () => _call(uid, video: false))),
                const SizedBox(width: 10),
                Expanded(child: _Action(icon: Icons.videocam_rounded, label: 'Video call', colour: const Color(0xFF8B5CF6), onTap: () => _call(uid, video: true))),
              ]),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.phone_forwarded_rounded),
                title: const Text('Call with your phone'),
                subtitle: const Text('Uses your network, not ChitChat'),
                onTap: _phoneCall,
              ),
            ],

            if (!_loading && uid == null && !mine) ...[
              // Make it clear before anyone calls.
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
                ),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.info_rounded, color: Color(0xFFF59E0B)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Not on ${brand.appName}', style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(
                        _error ??
                            'This number is not registered on ${brand.appName}, so you can\'t chat or make a ${brand.appName} call with it. '
                                'Calling uses your phone\'s network and normal call rates may apply.',
                        style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                      ),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _phoneCall,
                icon: const Icon(Icons.call_rounded),
                label: Text('Call $pretty'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: _invite,
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: Text('Invite to ${brand.appName}'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              ),
            ],

            if (!_loading)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Copy number'),
                onTap: _copy,
              ),
          ]),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.text, required this.colour});
  final IconData icon;
  final String text;
  final Color colour;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: colour.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: colour),
          const SizedBox(width: 4),
          Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: colour)),
        ]),
      );
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.colour, required this.onTap});
  final IconData icon;
  final String label;
  final Color colour;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: colour.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(children: [
              CircleAvatar(radius: 22, backgroundColor: colour, child: Icon(icon, color: Colors.white)),
              const SizedBox(height: 8),
              Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            ]),
          ),
        ),
      );
}
