import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_spacing.dart';

/// Beautiful PIN code input field (4 or 6 digits)
class PinCodeField extends StatefulWidget {
  const PinCodeField({
    super.key,
    required this.length,
    required this.onCompleted,
    this.onChanged,
    this.obscureText = false,
    this.enabled = true,
    this.autoFocus = true,
    this.error = false,
  });

  final int length;
  final ValueChanged<String> onCompleted;
  final ValueChanged<String>? onChanged;
  final bool obscureText;
  final bool enabled;
  final bool autoFocus;
  final bool error;

  @override
  State<PinCodeField> createState() => PinCodeFieldState();
}

class PinCodeFieldState extends State<PinCodeField>
    with SingleTickerProviderStateMixin {
  late final List<TextEditingController> _controllers;
  late final List<FocusNode> _focusNodes;
  // Backspace listeners (one per box). Created once, not on every build.
  late final List<FocusNode> _listenerNodes;
  late final AnimationController _shakeController;
  late final Animation<Offset> _shakeAnimation;

  @override
  void initState() {
    super.initState();
    _controllers = List.generate(widget.length, (_) => TextEditingController());
    _focusNodes = List.generate(widget.length, (_) => FocusNode());
    _listenerNodes = List.generate(widget.length, (_) => FocusNode(skipTraversal: true));

    _shakeController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );
    _shakeAnimation =
        Tween<Offset>(begin: Offset.zero, end: const Offset(0.05, 0)).animate(
          CurvedAnimation(parent: _shakeController, curve: Curves.elasticIn),
        );

    if (widget.autoFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focusNodes.first.canRequestFocus) {
          _focusNodes.first.requestFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    for (final node in [..._focusNodes, ..._listenerNodes]) {
      node.dispose();
    }
    _shakeController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(PinCodeField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.error && !oldWidget.error) {
      _shake();
    }
  }

  void _shake() {
    _shakeController.forward(from: 0).then((_) {
      _shakeController.reverse();
    });
  }

  String get _pin => _controllers.map((c) => c.text).join();

  void _onChanged(int index, String value) {
    if (value.length > 1) {
      // Pasted multiple digits
      final digits = value.split('');
      for (int i = 0; i < digits.length && (index + i) < widget.length; i++) {
        _controllers[index + i].text = digits[i];
      }
      final lastIndex = (index + digits.length - 1).clamp(0, widget.length - 1);
      if (lastIndex < widget.length - 1) {
        _focusNodes[lastIndex + 1].requestFocus();
      } else {
        _focusNodes[lastIndex].unfocus();
      }
    } else if (value.isNotEmpty) {
      // Single digit entered
      if (index < widget.length - 1) {
        _focusNodes[index + 1].requestFocus();
      } else {
        _focusNodes[index].unfocus();
      }
    }

    final pin = _pin;
    widget.onChanged?.call(pin);
    if (pin.length == widget.length) {
      widget.onCompleted(pin);
    }
  }

  void _onKeyEvent(int index, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.backspace) {
      if (_controllers[index].text.isEmpty && index > 0) {
        _focusNodes[index - 1].requestFocus();
        _controllers[index - 1].clear();
      }
    }
  }

  void clear() {
    for (final controller in _controllers) {
      controller.clear();
    }
    if (widget.autoFocus && mounted) {
      _focusNodes.first.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final boxSize = 56.0;
    final spacing = Gap.md;

    return SlideTransition(
      position: _shakeAnimation,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(widget.length, (index) {
          final isLast = index == widget.length - 1;

          return Padding(
            padding: EdgeInsets.only(right: isLast ? 0 : spacing),
            child: SizedBox(
              width: boxSize,
              height: boxSize,
              child: KeyboardListener(
                focusNode: _listenerNodes[index],
                onKeyEvent: (event) => _onKeyEvent(index, event),
                child: TextField(
                  controller: _controllers[index],
                  focusNode: _focusNodes[index],
                  enabled: widget.enabled,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  obscureText: widget.obscureText,
                  obscuringCharacter: '●',
                  maxLength: 1,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0,
                  ),
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    counterText: '',
                    contentPadding: EdgeInsets.zero,
                    filled: true,
                    fillColor: widget.error
                        ? theme.colorScheme.errorContainer.withValues(alpha: 0.3)
                        : theme.colorScheme.surfaceContainerHighest.withValues(
                            alpha: 0.5,
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(Radii.md),
                      borderSide: BorderSide(
                        color: widget.error
                            ? theme.colorScheme.error
                            : theme.colorScheme.outline.withValues(alpha: 0.3),
                        width: 2,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(Radii.md),
                      borderSide: BorderSide(
                        color: widget.error
                            ? theme.colorScheme.error
                            : theme.colorScheme.outline.withValues(alpha: 0.3),
                        width: 2,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(Radii.md),
                      borderSide: BorderSide(
                        color: widget.error
                            ? theme.colorScheme.error
                            : theme.colorScheme.primary,
                        width: 2.5,
                      ),
                    ),
                    errorBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(Radii.md),
                      borderSide: BorderSide(
                        color: theme.colorScheme.error,
                        width: 2,
                      ),
                    ),
                  ),
                  onChanged: (value) => _onChanged(index, value),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}
