import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/brand_config.dart';
import '../data/linked_devices_repository.dart';

/// Web and desktop sign-in, WhatsApp Desktop style, in two steps:
///   1. Welcome: an illustration, "Welcome to ChitChat" and a Continue pill.
///   2. Log in: a centred card with the QR code, a short explanation and the
///      numbered steps; ✕ goes back to the welcome step.
/// "Terms & Privacy Policy" sits at the bottom of both. The link request
/// itself (QR payload, polling, expiry) lives in LinkThisDeviceScreen.
class CompanionLinkView extends StatefulWidget {
  const CompanionLinkView({
    super.key,
    required this.brand,
    required this.request,
    required this.error,
    required this.linking,
    required this.approved,
    required this.onReload,
  });

  final BrandConfig brand;
  final LinkRequest? request;
  final String? error;
  final bool linking;
  final bool approved;
  final VoidCallback onReload;

  @override
  State<CompanionLinkView> createState() => _CompanionLinkViewState();
}

class _CompanionLinkViewState extends State<CompanionLinkView> {
  bool _loggingIn = false;
  bool _showCode = false;

  @override
  Widget build(BuildContext context) {
    final p = _Palette(
      Theme.of(context).brightness == Brightness.dark,
      widget.brand,
    );
    // Once the phone approves, the card stays up and shows the progress.
    final onCard = _loggingIn || widget.linking || widget.approved;
    return Scaffold(
      backgroundColor: p.page,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: ScaleTransition(
                    scale: Tween(begin: 0.97, end: 1.0).animate(a),
                    child: child,
                  ),
                ),
                child: onCard
                    ? _LoginCard(
                        key: const ValueKey('login'),
                        p: p,
                        brand: widget.brand,
                        request: widget.request,
                        error: widget.error,
                        linking: widget.linking,
                        approved: widget.approved,
                        showCode: _showCode,
                        onToggleCode: () =>
                            setState(() => _showCode = !_showCode),
                        onReload: widget.onReload,
                        onClose: widget.linking || widget.approved
                            ? null
                            : () => setState(() {
                                _loggingIn = false;
                                _showCode = false;
                              }),
                      )
                    : _Welcome(
                        key: const ValueKey('welcome'),
                        p: p,
                        brand: widget.brand,
                        onContinue: () => setState(() => _loggingIn = true),
                      ),
              ),
            ),
            _TermsFooter(p: p, brand: widget.brand),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Colours (WhatsApp Desktop greys; the brand colour replaces its green)
// ─────────────────────────────────────────────────────────────────────────────

class _Palette {
  _Palette(this.dark, BrandConfig brand)
    : accent = brand.accent,
      accentDeep = brand.primary;

  final bool dark;
  final Color accent;
  final Color accentDeep;

  Color get page => dark ? const Color(0xFF1F1F1F) : const Color(0xFFF7F5F3);
  Color get card => dark ? const Color(0xFF262626) : Colors.white;
  Color get cardBorder =>
      dark ? const Color(0xFF3A3A3A) : const Color(0xFFE5E2DE);
  Color get inset => dark ? const Color(0xFF2B2B2B) : const Color(0xFFF7F5F3);
  Color get title => dark ? const Color(0xFFF5F5F5) : const Color(0xFF111B21);
  Color get body => dark ? const Color(0xFFD1D1D1) : const Color(0xFF3B4A54);
  Color get muted => dark ? const Color(0xFF8C8C8C) : const Color(0xFF667781);
  Color get chip => dark ? const Color(0xFF3A3A3A) : const Color(0xFFE9EDEF);

  /// Pale tint of the accent (the light-green fills in WhatsApp's art).
  Color get tint => Color.lerp(accent, Colors.white, 0.78)!;
  Color get cream => const Color(0xFFFCF5EB);
  Color get ink => const Color(0xFF0B1F2E);
}

// ─────────────────────────────────────────────────────────────────────────────
// Step 1: welcome
// ─────────────────────────────────────────────────────────────────────────────

class _Welcome extends StatelessWidget {
  const _Welcome({
    super.key,
    required this.p,
    required this.brand,
    required this.onContinue,
  });
  final _Palette p;
  final BrandConfig brand;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _WelcomeArt(p: p),
            const SizedBox(height: 36),
            Text(
              'Welcome to ${brand.appName}',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: p.title,
                fontSize: 26,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Message privately with friends, family and customers using ${brand.appName}.',
              textAlign: TextAlign.center,
              style: TextStyle(color: p.muted, fontSize: 14),
            ),
            const SizedBox(height: 32),
            FilledButton(
              onPressed: onContinue,
              style: FilledButton.styleFrom(
                backgroundColor: p.accent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 20,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The welcome illustration, drawn from shapes (no image asset): two speech
/// bubbles, a globe, a phone handset, a heart and a padlock, outlined in ink.
class _WelcomeArt extends StatelessWidget {
  const _WelcomeArt({required this.p});
  final _Palette p;

  @override
  Widget build(BuildContext context) {
    final outline = Border.all(color: p.ink, width: 2.2);
    return SizedBox(
      width: 240,
      height: 230,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Back bubble (cream).
          Positioned(
            left: 14,
            top: 30,
            child: Transform.rotate(
              angle: -0.12,
              child: _Bubble(
                width: 130,
                height: 92,
                fill: p.cream,
                border: outline,
              ),
            ),
          ),
          // Globe.
          Positioned(
            right: 18,
            top: 14,
            child: Container(
              width: 82,
              height: 82,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: p.accent,
                border: outline,
              ),
              child: Icon(Icons.public_rounded, size: 66, color: p.tint),
            ),
          ),
          // Phone handset.
          Positioned(
            left: 4,
            top: 6,
            child: Transform.rotate(
              angle: -0.3,
              child: Icon(
                Icons.phone_in_talk_rounded,
                size: 50,
                color: p.accent,
              ),
            ),
          ),
          // Front bubble (pale accent) with two text lines.
          Positioned(
            left: 64,
            top: 88,
            child: Transform.rotate(
              angle: 0.1,
              child: _Bubble(
                width: 140,
                height: 92,
                fill: p.tint,
                border: outline,
                lines: true,
                ink: p.ink,
              ),
            ),
          ),
          // Heart.
          Positioned(
            left: 26,
            top: 140,
            child: Transform.rotate(
              angle: -0.25,
              child: Icon(
                Icons.favorite_rounded,
                size: 52,
                color: p.accentDeep,
              ),
            ),
          ),
          // Padlock.
          Positioned(
            left: 132,
            top: 160,
            child: Container(
              width: 54,
              height: 58,
              decoration: BoxDecoration(
                color: p.accent,
                borderRadius: BorderRadius.circular(10),
                border: outline,
              ),
              child: Icon(Icons.lock_rounded, size: 34, color: p.ink),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.width,
    required this.height,
    required this.fill,
    required this.border,
    this.lines = false,
    this.ink,
  });
  final double width;
  final double height;
  final Color fill;
  final BoxBorder border;
  final bool lines;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 0),
      decoration: BoxDecoration(
        color: fill,
        border: border,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(26),
          topRight: Radius.circular(26),
          bottomLeft: Radius.circular(26),
          bottomRight: Radius.circular(4),
        ),
      ),
      child: lines
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(height: 2.2, width: width * 0.6, color: ink),
                const SizedBox(height: 16),
                Container(height: 2.2, width: width * 0.42, color: ink),
              ],
            )
          : null,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Step 2: log in (QR card)
// ─────────────────────────────────────────────────────────────────────────────

class _LoginCard extends StatelessWidget {
  const _LoginCard({
    super.key,
    required this.p,
    required this.brand,
    required this.request,
    required this.error,
    required this.linking,
    required this.approved,
    required this.showCode,
    required this.onToggleCode,
    required this.onReload,
    required this.onClose,
  });

  final _Palette p;
  final BrandConfig brand;
  final LinkRequest? request;
  final String? error;
  final bool linking;
  final bool approved;
  final bool showCode;
  final VoidCallback onToggleCode;
  final VoidCallback onReload;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Container(
          width: 420,
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: p.cardBorder),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.dark ? 0.45 : 0.10),
                blurRadius: 36,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.topRight,
                child: onClose == null
                    ? const SizedBox(height: 36)
                    : _CloseButton(p: p, onTap: onClose!),
              ),
              if (approved || linking)
                _Progress(p: p, approved: approved, brand: brand)
              else ...[
                _QrBox(
                  p: p,
                  brand: brand,
                  request: request,
                  error: error,
                  showCode: showCode,
                  onReload: onReload,
                ),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFE5484D),
                      fontSize: 12.5,
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                Text(
                  'Log into ${brand.appName}',
                  style: TextStyle(
                    color: p.title,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  showCode
                      ? 'Enter this code on your phone to link this device to your ${brand.appName} account.'
                      : 'Scan the QR code to link this device to an existing ${brand.appName} account.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.body, fontSize: 13.5, height: 1.4),
                ),
                const SizedBox(height: 2),
                _TextLink(
                  p: p,
                  label: 'Learn more',
                  onTap: () => launchUrl(Uri.parse(brand.supportUrl)),
                ),
                const SizedBox(height: 16),
                _StepsBox(p: p, brand: brand, showCode: showCode),
                const SizedBox(height: 14),
                _TextLink(
                  p: p,
                  label: showCode
                      ? 'Log in with QR code instead'
                      : 'Log in with a code instead',
                  onTap: onToggleCode,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.p, required this.onTap});
  final _Palette p;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Back',
      child: Material(
        color: p.chip,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(Icons.close_rounded, size: 20, color: p.body),
          ),
        ),
      ),
    );
  }
}

class _TextLink extends StatelessWidget {
  const _TextLink({required this.p, required this.label, required this.onTap});
  final _Palette p;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: p.accent,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
      ),
      child: Text(label),
    );
  }
}

class _QrBox extends StatelessWidget {
  const _QrBox({
    required this.p,
    required this.brand,
    required this.request,
    required this.error,
    required this.showCode,
    required this.onReload,
  });

  final _Palette p;
  final BrandConfig brand;
  final LinkRequest? request;
  final String? error;
  final bool showCode;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final Widget inner;
    if (r == null && error == null) {
      inner = const Center(child: CircularProgressIndicator.adaptive());
    } else if (r != null && showCode) {
      inner = Center(
        child: SelectableText(
          r.prettyCode,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFF111B21),
            fontSize: 24,
            fontWeight: FontWeight.w800,
            letterSpacing: 2.5,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      );
    } else if (r != null) {
      inner = QrImageView(
        data: r.qrPayload,
        padding: EdgeInsets.zero,
        errorCorrectionLevel: QrErrorCorrectLevel.H,
        backgroundColor: Colors.white,
        eyeStyle: const QrEyeStyle(
          eyeShape: QrEyeShape.square,
          color: Colors.black,
        ),
        dataModuleStyle: const QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.square,
          color: Colors.black,
        ),
        embeddedImage: AssetImage(brand.logoAsset),
        embeddedImageStyle: const QrEmbeddedImageStyle(size: Size(40, 40)),
      );
    } else {
      inner = const SizedBox.shrink();
    }

    return SizedBox(
      width: 172,
      height: 172,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: inner,
          ),
          // Expired or failed: the code dims behind a reload button.
          if (error != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ColoredBox(
                color: Colors.white.withValues(alpha: 0.9),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Material(
                        color: p.accent,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: onReload,
                          child: const Padding(
                            padding: EdgeInsets.all(14),
                            child: Icon(
                              Icons.refresh_rounded,
                              color: Colors.white,
                              size: 26,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Click to reload\nQR code',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFF111B21),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StepsBox extends StatelessWidget {
  const _StepsBox({
    required this.p,
    required this.brand,
    required this.showCode,
  });
  final _Palette p;
  final BrandConfig brand;
  final bool showCode;

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(color: p.body, fontSize: 13.5, height: 1.35);
    final bold = TextStyle(color: p.title, fontWeight: FontWeight.w700);
    final steps = <InlineSpan>[
      TextSpan(
        children: [
          const TextSpan(text: 'Open '),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.only(right: 4),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Image.asset(brand.logoAsset, width: 16, height: 16),
              ),
            ),
          ),
          TextSpan(text: brand.appName, style: bold),
          const TextSpan(text: ' on your phone'),
        ],
      ),
      TextSpan(
        children: [
          const TextSpan(text: 'Go to '),
          TextSpan(text: 'Settings', style: bold),
        ],
      ),
      TextSpan(
        children: [
          const TextSpan(text: 'Tap '),
          TextSpan(text: 'Linked devices', style: bold),
          const TextSpan(text: ' and then '),
          TextSpan(text: 'Link a device', style: bold),
        ],
      ),
      showCode
          ? TextSpan(
              children: [
                const TextSpan(text: 'Choose '),
                TextSpan(text: 'Enter code', style: bold),
                const TextSpan(text: ' and type the code above'),
              ],
            )
          : const TextSpan(
              text: 'Point your phone at this screen to scan the QR code',
            ),
      const TextSpan(text: 'Keep both apps open while your chats load.'),
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: p.inset,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 22, child: Text('${i + 1}.', style: base)),
                  Expanded(child: Text.rich(steps[i], style: base)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({
    required this.p,
    required this.approved,
    required this.brand,
  });
  final _Palette p;
  final bool approved;
  final BrandConfig brand;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 300,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (approved)
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.5, end: 1),
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOutBack,
                builder: (_, s, child) =>
                    Transform.scale(scale: s, child: child),
                child: Icon(
                  Icons.check_circle_rounded,
                  size: 68,
                  color: p.accent,
                ),
              )
            else
              SizedBox(
                width: 40,
                height: 40,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  color: p.accent,
                ),
              ),
            const SizedBox(height: 20),
            Text(
              approved ? 'Device linked' : 'Logging in…',
              style: TextStyle(
                color: p.title,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              approved
                  ? 'Loading your chats'
                  : 'Keep ${brand.appName} open on your phone',
              style: TextStyle(color: p.muted, fontSize: 13.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _TermsFooter extends StatelessWidget {
  const _TermsFooter({required this.p, required this.brand});
  final _Palette p;
  final BrandConfig brand;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: p.muted, fontSize: 12);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16, top: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          InkWell(
            onTap: () => launchUrl(Uri.parse(brand.termsUrl)),
            child: Text('Terms', style: style),
          ),
          Text(' & ', style: style),
          InkWell(
            onTap: () => launchUrl(Uri.parse(brand.privacyUrl)),
            child: Text('Privacy Policy', style: style),
          ),
        ],
      ),
    );
  }
}
