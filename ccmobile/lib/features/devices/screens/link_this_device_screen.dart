import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../app/brand_config.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/theme/app_spacing.dart';
import '../../auth/widgets/brand_backdrop.dart';
import '../data/linked_devices_repository.dart';
import '../widgets/companion_link_view.dart';

/// New device, not signed in: shows a QR code and a 10-character code that
/// the signed-in phone scans or types (RN SignInScreen "Link This Device").
/// Once the phone approves, this device signs in as a companion of that
/// account and the router opens the inbox.
class LinkThisDeviceScreen extends ConsumerStatefulWidget {
  const LinkThisDeviceScreen({super.key});

  @override
  ConsumerState<LinkThisDeviceScreen> createState() => _LinkThisDeviceScreenState();
}

class _LinkThisDeviceScreenState extends ConsumerState<LinkThisDeviceScreen> {
  LinkRequest? _request;
  String? _error;
  bool _linking = false;
  bool _approved = false;
  Timer? _poll;
  Timer? _expiry;
  late final LinkedDevicesRepository _repo = ref.read(linkedDevicesRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _stop();
    // Leaving without linking ends the temporary anonymous session.
    if (!_approved) unawaited(_repo.abandonLinkRequest());
    super.dispose();
  }

  void _stop() {
    _poll?.cancel();
    _expiry?.cancel();
    _poll = null;
    _expiry = null;
  }

  Future<void> _start() async {
    _stop();
    setState(() {
      _request = null;
      _error = null;
      _linking = false;
      _approved = false;
    });
    try {
      final request = await _repo.createLinkRequest();
      if (!mounted) return;
      setState(() => _request = request);
      _expiry = Timer(kLinkRequestTtl, _expired);
      _schedulePoll(request.requestId);
    } catch (e, st) {
      debugPrint('[link] createLinkRequest failed: $e\n$st');
      if (mounted) setState(() => _error = AppException.from(e).message);
    }
  }

  void _expired() {
    _stop();
    if (mounted && !_approved) setState(() => _error = 'QR code expired. Tap "Refresh" to generate a new one.');
  }

  void _schedulePoll(String requestId) {
    _poll = Timer(const Duration(seconds: 2), () => _tick(requestId));
  }

  Future<void> _tick(String requestId) async {
    try {
      final r = await _repo.checkLinkRequest(requestId);
      if (!mounted || _poll == null) return;
      if (r.expired) return _expired();
      if (r.ownerUid != null && r.customToken != null) {
        _stop();
        setState(() => _linking = true);
        try {
          await _repo.signInAsCompanion(ownerUid: r.ownerUid!, customToken: r.customToken!);
          HapticFeedback.mediumImpact();
          if (mounted) setState(() => _approved = true);
          // The router switches to the inbox when the session updates.
        } catch (_) {
          if (mounted) {
            setState(() {
              _linking = false;
              _error = 'Device was linked, but sign-in failed. Please try again.';
            });
          }
        }
        return;
      }
    } catch (_) {
      // Network blips: keep polling until the request expires (RN behaviour).
    }
    if (mounted && _poll != null) _schedulePoll(requestId);
  }

  @override
  Widget build(BuildContext context) {
    final brand = ref.watch(brandProvider);
    final request = _request;
    // Web and desktop: the full-window companion page (WhatsApp Desktop style).
    if (PlatformInfo.isCompanion) {
      return CompanionLinkView(
        brand: brand,
        request: request,
        error: _error,
        linking: _linking,
        approved: _approved,
        onReload: _start,
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFF061730),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          // The theme's title style is dark; this page is always dark.
          titleTextStyle: Theme.of(context).textTheme.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
          automaticallyImplyLeading: false,
          title: const Text('Link This Device'),
          leading: BackButton(onPressed: () => context.pop()),
        ),
        extendBodyBehindAppBar: true,
        body: Stack(
          children: [
            Positioned.fill(child: BrandBackdrop(accent: brand.accent)),
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: _approved
                        ? const _Status(
                            key: ValueKey('ok'),
                            icon: Icons.check_circle_rounded,
                            iconColor: Color(0xFF22C55E),
                            title: 'Device Linked!',
                            subtitle: 'Opening your inbox…',
                            busy: true,
                          )
                        : _linking
                            ? const _Status(key: ValueKey('linking'), title: 'Linking device…', subtitle: 'Just a moment', busy: true)
                            : ListView(
                                key: const ValueKey('wait'),
                                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                                children: [
                                  const _Steps(),
                                  Gap.h24,
                                  if (request != null) ...[
                                    Center(
                                      child: Container(
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(24),
                                          boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 24)],
                                        ),
                                        child: QrImageView(
                                          data: request.qrPayload,
                                          size: 220,
                                          errorCorrectionLevel: QrErrorCorrectLevel.H,
                                          backgroundColor: Colors.white,
                                          embeddedImage: AssetImage(brand.logoAsset),
                                          embeddedImageStyle: const QrEmbeddedImageStyle(size: Size(44, 44)),
                                        ),
                                      ),
                                    ),
                                    Gap.h24,
                                    Text('OR USE THIS CODE INSTEAD',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.6), fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.5)),
                                    Gap.h12,
                                    Center(
                                      child: SelectableText(
                                        request.prettyCode,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 30,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 4,
                                          fontFeatures: [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ),
                                  ] else if (_error == null)
                                    const Padding(
                                      padding: EdgeInsets.all(48),
                                      child: Center(child: CircularProgressIndicator.adaptive()),
                                    ),
                                  Gap.h24,
                                  if (_error != null)
                                    Column(children: [
                                      Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFCA5A5))),
                                      TextButton(
                                        onPressed: _start,
                                        style: TextButton.styleFrom(foregroundColor: Colors.white),
                                        child: const Text('Refresh'),
                                      ),
                                    ])
                                  else if (request != null)
                                    Column(children: [
                                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                        const SizedBox(width: 16, height: 16, child: CircularProgressIndicator.adaptive(strokeWidth: 2)),
                                        Gap.w8,
                                        Text('Waiting for your other device…', style: TextStyle(color: Colors.white.withValues(alpha: 0.75))),
                                      ]),
                                      Gap.h8,
                                      Text('Code expires in 10 minutes',
                                          style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 12)),
                                    ]),
                                ],
                              ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps();

  @override
  Widget build(BuildContext context) {
    const steps = [
      'Settings  →  Linked Devices',
      'Tap the  +  button',
      'Choose  Scan QR Code  or  Enter Code',
      'Scan this QR or type the code below',
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('On your signed-in device:', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          Gap.h12,
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(children: [
                CircleAvatar(
                  radius: 11,
                  backgroundColor: const Color(0xFF3E92CC),
                  child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                ),
                Gap.w12,
                Expanded(child: Text(steps[i], style: const TextStyle(color: Colors.white, fontSize: 14))),
              ]),
            ),
        ],
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({super.key, this.icon, this.iconColor, required this.title, required this.subtitle, this.busy = false});
  final IconData? icon;
  final Color? iconColor;
  final String title;
  final String subtitle;
  final bool busy;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null)
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.4, end: 1),
              duration: const Duration(milliseconds: 600),
              curve: Curves.elasticOut,
              builder: (_, s, child) => Transform.scale(scale: s, child: child),
              child: Icon(icon, size: 72, color: iconColor),
            )
          else
            const CircularProgressIndicator.adaptive(),
          Gap.h16,
          Text(title, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
          Gap.h8,
          Text(subtitle, style: TextStyle(color: Colors.white.withValues(alpha: 0.7))),
          if (busy && icon != null) ...[Gap.h16, const CircularProgressIndicator.adaptive()],
        ]),
      );
}
