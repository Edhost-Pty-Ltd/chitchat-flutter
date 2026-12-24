import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/widgets/dialogs.dart';
import 'status_composer_screen.dart';

/// A collage template: cells as fractions of a 9:16 canvas.
@immutable
class _Template {
  const _Template(this.name, this.cells);
  final String name;
  final List<Rect> cells;
}

const _templates = [
  _Template('2 stacked', [Rect.fromLTWH(0, 0, 1, .5), Rect.fromLTWH(0, .5, 1, .5)]),
  _Template('2 side by side', [Rect.fromLTWH(0, 0, .5, 1), Rect.fromLTWH(.5, 0, .5, 1)]),
  _Template('3 rows', [Rect.fromLTWH(0, 0, 1, 1 / 3), Rect.fromLTWH(0, 1 / 3, 1, 1 / 3), Rect.fromLTWH(0, 2 / 3, 1, 1 / 3)]),
  _Template('1 + 2', [Rect.fromLTWH(0, 0, 1, .5), Rect.fromLTWH(0, .5, .5, .5), Rect.fromLTWH(.5, .5, .5, .5)]),
  _Template('Grid of 4', [
    Rect.fromLTWH(0, 0, .5, .5),
    Rect.fromLTWH(.5, 0, .5, .5),
    Rect.fromLTWH(0, .5, .5, .5),
    Rect.fromLTWH(.5, .5, .5, .5),
  ]),
  _Template('Big + 3', [
    Rect.fromLTWH(0, 0, 1, .6),
    Rect.fromLTWH(0, .6, 1 / 3, .4),
    Rect.fromLTWH(1 / 3, .6, 1 / 3, .4),
    Rect.fromLTWH(2 / 3, .6, 1 / 3, .4),
  ]),
];

/// Layout status: pick a collage template, fill each cell with a photo
/// (tap a cell, or "Fill" to pick several at once), then continue to the
/// usual photo editor with the flattened collage.
class LayoutStatusScreen extends StatefulWidget {
  const LayoutStatusScreen({super.key});

  @override
  State<LayoutStatusScreen> createState() => _LayoutStatusScreenState();
}

class _LayoutStatusScreenState extends State<LayoutStatusScreen> {
  static const _gap = 3.0;

  final _canvasKey = GlobalKey();
  int _template = 0;
  final Map<int, File> _photos = {};
  bool _busy = false;

  _Template get _t => _templates[_template];
  bool get _complete => List.generate(_t.cells.length, (i) => _photos.containsKey(i)).every((x) => x);

  Future<void> _pickCell(int i) async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 90);
    if (x == null || !mounted) return;
    setState(() => _photos[i] = File(x.path));
  }

  /// Fill the empty cells in order with several photos picked at once.
  Future<void> _fillAll() async {
    final empty = [for (var i = 0; i < _t.cells.length; i++) if (!_photos.containsKey(i)) i];
    if (empty.isEmpty) return;
    final picked = await ImagePicker().pickMultiImage(maxWidth: 1600, imageQuality: 90, limit: empty.length);
    if (!mounted) return;
    setState(() {
      for (var k = 0; k < picked.length && k < empty.length; k++) {
        _photos[empty[k]] = File(picked[k].path);
      }
    });
  }

  Future<void> _next() async {
    if (!_complete || _busy) return;
    setState(() => _busy = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _canvasKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: (1080 / boundary.size.width).clamp(1.0, 4.0));
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File('${(await getTemporaryDirectory()).path}/status_layout_${DateTime.now().millisecondsSinceEpoch}.png');
      await out.writeAsBytes(data!.buffer.asUint8List());
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => StatusMediaComposer(file: out, isVideo: false)),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filled = _photos.keys.where((k) => k < _t.cells.length).length;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
              child: Row(children: [
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  onPressed: () => Navigator.of(context).pop(),
                ),
                Expanded(
                  child: Text(
                    'Layout · $filled/${_t.cells.length}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  onPressed: _complete ? null : _fillAll,
                  child: Text('Fill', style: TextStyle(color: _complete ? Colors.white38 : Colors.white)),
                ),
              ]),
            ),
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: 9 / 16,
                  child: RepaintBoundary(
                    key: _canvasKey,
                    child: ColoredBox(
                      color: Colors.black,
                      child: LayoutBuilder(builder: (_, box) => Stack(children: [
                            for (var i = 0; i < _t.cells.length; i++)
                              Positioned(
                                left: _t.cells[i].left * box.maxWidth + _gap / 2,
                                top: _t.cells[i].top * box.maxHeight + _gap / 2,
                                width: _t.cells[i].width * box.maxWidth - _gap,
                                height: _t.cells[i].height * box.maxHeight - _gap,
                                child: _Cell(photo: _photos[i], onTap: () => _pickCell(i)),
                              ),
                          ])),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 92,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                itemCount: _templates.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, i) => _TemplateChip(
                  template: _templates[i],
                  selected: i == _template,
                  onTap: () => setState(() => _template = i),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
                  onPressed: _complete && !_busy ? _next : null,
                  icon: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                      : const Icon(Icons.arrow_forward_rounded),
                  label: Text(_complete ? 'Next' : 'Add ${_t.cells.length - filled} more', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.photo, required this.onTap});
  final File? photo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: photo == null
              ? const ColoredBox(
                  color: Color(0xFF2C2C2E),
                  child: Center(child: Icon(Icons.add_photo_alternate_outlined, color: Colors.white70, size: 34)),
                )
              : Image.file(photo!, fit: BoxFit.cover, gaplessPlayback: true),
        ),
      );
}

class _TemplateChip extends StatelessWidget {
  const _TemplateChip({required this.template, required this.selected, required this.onTap});
  final _Template template;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: template.name,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 40,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: selected ? Colors.white : Colors.white24, width: selected ? 2 : 1),
            ),
            child: LayoutBuilder(builder: (_, box) => Stack(children: [
                  for (final c in template.cells)
                    Positioned(
                      left: c.left * box.maxWidth + 1,
                      top: c.top * box.maxHeight + 1,
                      width: c.width * box.maxWidth - 2,
                      height: c.height * box.maxHeight - 2,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: selected ? Colors.white70 : Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                ])),
          ),
        ),
      );
}
