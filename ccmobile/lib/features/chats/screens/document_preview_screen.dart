import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'package:pdfx/pdfx.dart';

import '../../../core/utils/formatters.dart';

/// A document to send, as picked or shared from another app.
class DocumentToSend {
  const DocumentToSend({required this.file, required this.name});
  final File file;
  final String name;

  bool get isPdf =>
      name.toLowerCase().endsWith('.pdf') || (lookupMimeType(file.path) ?? '') == 'application/pdf';
}

/// See a document before it is sent (like photos and videos): PDFs page by
/// page, other files as a card with their name, type and size. Returns the
/// caption when the user taps Send (empty if none), or null when they close it.
Future<String?> showDocumentPreview(BuildContext context, {required List<DocumentToSend> documents, required String recipient}) =>
    Navigator.of(context, rootNavigator: true).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => DocumentPreviewScreen(documents: documents, recipient: recipient),
      ),
    );

class DocumentPreviewScreen extends StatefulWidget {
  const DocumentPreviewScreen({super.key, required this.documents, required this.recipient});
  final List<DocumentToSend> documents;

  /// Who it goes to, shown above the caption ("Naledi" or "3 chats").
  final String recipient;

  @override
  State<DocumentPreviewScreen> createState() => _DocumentPreviewScreenState();
}

class _DocumentPreviewScreenState extends State<DocumentPreviewScreen> {
  final _caption = TextEditingController();
  int _index = 0;

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  void _send() {
    HapticFeedback.lightImpact();
    Navigator.of(context).pop(_caption.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.documents[_index];
    final many = widget.documents.length > 1;
    return Scaffold(
      backgroundColor: const Color(0xFF0B0F14),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0F14),
        foregroundColor: Colors.white,
        leading: IconButton(icon: const Icon(Icons.close_rounded), tooltip: 'Close', onPressed: () => Navigator.of(context).pop()),
        title: Text(doc.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      ),
      body: SafeArea(
        top: false,
        child: Column(children: [
          Expanded(
            child: KeyedSubtree(
              key: ValueKey(doc.file.path),
              child: doc.isPdf ? _PdfPages(file: doc.file) : _FileCard(doc: doc),
            ),
          ),
          if (many)
            SizedBox(
              height: 64,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                scrollDirection: Axis.horizontal,
                itemCount: widget.documents.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, i) {
                  final d = widget.documents[i];
                  final on = i == _index;
                  return GestureDetector(
                    onTap: () => setState(() => _index = i),
                    child: Container(
                      width: 140,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: on ? const Color(0xFF1E3A5F) : const Color(0xFF1A2129),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: on ? const Color(0xFF3E92CC) : Colors.transparent, width: 2),
                      ),
                      child: Row(children: [
                        Icon(d.isPdf ? Icons.picture_as_pdf_rounded : Icons.insert_drive_file_rounded, color: d.isPdf ? const Color(0xFFE5484D) : Colors.white70, size: 20),
                        const SizedBox(width: 6),
                        Expanded(child: Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12))),
                      ]),
                    ),
                  );
                },
              ),
            ),
          // Caption and send, like the photo editor.
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            color: const Color(0xFF12181F),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 6),
                child: Text(
                  many ? '${widget.documents.length} documents to ${widget.recipient}' : 'To ${widget.recipient}',
                  style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                ),
              ),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _caption,
                    style: const TextStyle(color: Colors.white),
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 2000,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: 'Add a caption…',
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: const Color(0xFF222B35),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Send',
                  onPressed: _send,
                  style: IconButton.styleFrom(backgroundColor: const Color(0xFF3E92CC), foregroundColor: Colors.white, padding: const EdgeInsets.all(14)),
                  icon: const Icon(Icons.send_rounded),
                ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// The PDF, swipe through the pages; pinch with the page counter.
class _PdfPages extends StatefulWidget {
  const _PdfPages({required this.file});
  final File file;

  @override
  State<_PdfPages> createState() => _PdfPagesState();
}

class _PdfPagesState extends State<_PdfPages> {
  late final PdfController _controller = PdfController(document: openPdfForPreview(widget.file));
  Object? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    if (error != null) {
      final locked = error is PdfNeedsPassword;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(locked ? Icons.lock_outline_rounded : Icons.picture_as_pdf_rounded, color: Colors.white54, size: 48),
            const SizedBox(height: 12),
            Text(
              locked
                  ? 'This PDF is password-protected, so it cannot be previewed. You can still send it.'
                  : 'This PDF cannot be previewed, but you can still send it.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
          ]),
        ),
      );
    }
    return Stack(children: [
      PdfView(
        controller: _controller,
        backgroundDecoration: const BoxDecoration(color: Color(0xFF0B0F14)),
        onDocumentError: (e) => setState(() => _error = e),
        builders: PdfViewBuilders<DefaultBuilderOptions>(
          options: const DefaultBuilderOptions(),
          documentLoaderBuilder: (_) => const Center(child: CircularProgressIndicator(color: Colors.white)),
          pageLoaderBuilder: (_) => const Center(child: CircularProgressIndicator(color: Colors.white)),
        ),
      ),
      Positioned(
        top: 12,
        right: 12,
        child: ValueListenableBuilder<int>(
          valueListenable: _controller.pageListenable,
          builder: (context, page, _) {
            final total = _controller.pagesCount;
            if (total == null) return const SizedBox.shrink();
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
              child: Text('$page / $total', style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
            );
          },
        ),
      ),
    ]);
  }
}

/// The PDF genuinely needs a password to open.
class PdfNeedsPassword implements Exception {
  const PdfNeedsPassword();
}

/// Open a PDF for the preview. pdfx's Apple code rejects every PDF marked
/// "encrypted" when opened by path, although most such PDFs (statements,
/// invoices, tickets) only restrict editing or printing and open without a
/// password. Opening the same bytes uses Apple's "is it unlocked" check
/// instead, so those PDFs preview; only real password PDFs fail.
Future<PdfDocument> openPdfForPreview(File file) async {
  try {
    return await PdfDocument.openFile(file.path);
  } catch (first) {
    debugPrint('[pdf] openFile failed (${file.path}): $first; trying bytes');
    final bytes = await file.readAsBytes();
    try {
      return await PdfDocument.openData(bytes);
    } catch (second) {
      debugPrint('[pdf] openData failed: $second');
      // Encrypted PDFs carry an /Encrypt entry in their trailer; if even the
      // bytes cannot be opened, that one needs a password.
      if (pdfIsEncrypted(bytes)) throw const PdfNeedsPassword();
      rethrow;
    }
  }
}

/// Whether the PDF has an /Encrypt dictionary (looked for in its last 64 KB,
/// where the trailer is, and its first 64 KB for linearised files).
bool pdfIsEncrypted(List<int> bytes) {
  const needle = [0x2F, 0x45, 0x6E, 0x63, 0x72, 0x79, 0x70, 0x74]; // "/Encrypt"
  bool search(int from, int to) {
    for (var i = from; i <= to - needle.length; i++) {
      var hit = true;
      for (var j = 0; j < needle.length; j++) {
        if (bytes[i + j] != needle[j]) {
          hit = false;
          break;
        }
      }
      if (hit) return true;
    }
    return false;
  }

  const window = 64 * 1024;
  final n = bytes.length;
  return search(n > window ? n - window : 0, n) || search(0, n < window ? n : window);
}

/// Any other document: what it is and how big, before it is sent.
class _FileCard extends StatelessWidget {
  const _FileCard({required this.doc});
  final DocumentToSend doc;

  @override
  Widget build(BuildContext context) {
    final dot = doc.name.lastIndexOf('.');
    final ext = dot > 0 ? doc.name.substring(dot + 1).toUpperCase() : 'FILE';
    final size = doc.file.existsSync() ? fileSizeLabel(doc.file.lengthSync()) : '';
    return Center(
      child: Container(
        width: 260,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(color: const Color(0xFF1A2129), borderRadius: BorderRadius.circular(20)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 72,
            height: 88,
            alignment: Alignment.bottomCenter,
            padding: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(color: const Color(0xFF3E92CC), borderRadius: BorderRadius.circular(10)),
            child: Text(ext.length > 5 ? ext.substring(0, 5) : ext, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 16),
          Text(doc.name, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
          if (size.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('$ext · $size', style: const TextStyle(color: Colors.white60, fontSize: 13)),
          ],
        ]),
      ),
    );
  }
}
