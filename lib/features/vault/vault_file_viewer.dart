import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';

import '../../core/security/window_security.dart';
import '../../core/theme.dart';
import '../../core/vault/vault_store.dart';
import '../../l10n/generated/app_localizations.dart';

/// Full-screen in-memory viewer for private Vault files (PDFs and Images).
///
/// Features:
/// 1. Zero disk writes — renders directly from in-memory plaintext bytes.
/// 2. Screen capture protection — enables FLAG_SECURE on Android while open.
/// 3. Interactive zoom & page navigation for PDFs and Images.
/// 4. Optional escape hatch to external apps with an explicit privacy warning.
class VaultFileViewer extends StatefulWidget {
  const VaultFileViewer({
    super.key,
    required this.item,
    required this.bytes,
    required this.isPdf,
    required this.onSaveBack,
    required this.onRemove,
    required this.onOpenExternal,
  });

  final VaultItem item;
  final Uint8List bytes;
  final bool isPdf;
  final VoidCallback onSaveBack;
  final VoidCallback onRemove;
  final VoidCallback onOpenExternal;

  @override
  State<VaultFileViewer> createState() => _VaultFileViewerState();
}

class _VaultFileViewerState extends State<VaultFileViewer> {
  // PDF state
  PdfControllerPinch? _pdfController;
  int _currentPage = 1;
  int _pageCount = 0;
  String? _pdfError;

  // Image state
  final TransformationController _transformationController =
      TransformationController();
  TapDownDetails? _doubleTapDetails;

  // UI state
  bool _showControls = true;

  @override
  void initState() {
    super.initState();
    // Enable screen capture and task-switcher thumbnail protection
    WindowSecurity.setSecure(true);

    if (widget.isPdf) {
      _initPdf();
    }
  }

  void _initPdf() {
    try {
      _pdfController = PdfControllerPinch(
        document: PdfDocument.openData(widget.bytes),
      );
    } catch (e) {
      setState(() {
        _pdfError = e.toString();
      });
    }
  }

  @override
  void dispose() {
    // Restore normal window security flags
    WindowSecurity.setSecure(false);
    _pdfController?.dispose();
    _transformationController.dispose();
    super.dispose();
  }

  void _handleDoubleTap() {
    if (_transformationController.value != Matrix4.identity()) {
      _transformationController.value = Matrix4.identity();
    } else if (_doubleTapDetails != null) {
      final position = _doubleTapDetails!.localPosition;
      _transformationController.value = Matrix4.identity()
        ..translate(-position.dx * 1.5, -position.dy * 1.5)
        ..scale(2.5);
    }
  }

  Future<void> _confirmExternalOpen() async {
    final loc = AppLocalizations.of(context)!;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(loc.vaultViewerExternalTitle),
        content: Text(loc.vaultViewerExternalBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: PfColors.warning,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(loc.open),
          ),
        ],
      ),
    );

    if (proceed == true && mounted) {
      widget.onOpenExternal();
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;

    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: _showControls
          ? AppBar(
              backgroundColor: Colors.black.withValues(alpha: 0.75),
              elevation: 0,
              leading: IconButton(
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
              ),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Row(
                    children: [
                      const Icon(
                        Icons.lock_rounded,
                        size: 11,
                        color: PfColors.primaryDark,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          loc.vaultViewerInMemoryNote,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: PfColors.primaryDark,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
                  color: const Color(0xFF262626),
                  onSelected: (action) {
                    switch (action) {
                      case 'save':
                        widget.onSaveBack();
                        break;
                      case 'external':
                        _confirmExternalOpen();
                        break;
                      case 'remove':
                        Navigator.of(context).pop();
                        widget.onRemove();
                        break;
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'save',
                      child: Row(
                        children: [
                          const Icon(Icons.download_rounded, color: Colors.white70, size: 20),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              loc.vaultSaveBack,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'external',
                      child: Row(
                        children: [
                          const Icon(Icons.open_in_new_rounded, color: Colors.amberAccent, size: 20),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              loc.vaultViewerExternalTitle,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'remove',
                      child: Row(
                        children: [
                          const Icon(Icons.delete_outline_rounded, color: PfColors.error, size: 20),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              loc.vaultRemoveTitle,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: PfColors.error),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            )
          : null,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _showControls = !_showControls),
        child: widget.isPdf ? _buildPdfView(loc) : _buildImageView(),
      ),
      bottomNavigationBar: (widget.isPdf && _showControls && _pageCount > 0)
          ? SafeArea(
              child: Container(
                margin: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: Colors.white24),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.chevron_left_rounded, color: Colors.white),
                      onPressed: _currentPage > 1
                          ? () => _pdfController?.previousPage(
                                duration: const Duration(milliseconds: 200),
                                curve: Curves.easeOut,
                              )
                          : null,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      loc.vaultViewerPageIndicator(_currentPage, _pageCount),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.chevron_right_rounded, color: Colors.white),
                      onPressed: _currentPage < _pageCount
                          ? () => _pdfController?.nextPage(
                                duration: const Duration(milliseconds: 200),
                                curve: Curves.easeOut,
                              )
                          : null,
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildPdfView(AppLocalizations loc) {
    if (_pdfError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, color: PfColors.error, size: 48),
              const SizedBox(height: 16),
              Text(
                _pdfError!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _confirmExternalOpen,
                icon: const Icon(Icons.open_in_new_rounded),
                label: Text(loc.open),
              ),
            ],
          ),
        ),
      );
    }

    if (_pdfController == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return PdfViewPinch(
      controller: _pdfController!,
      scrollDirection: Axis.vertical,
      onDocumentLoaded: (doc) {
        if (mounted) {
          setState(() {
            _pageCount = doc.pagesCount;
          });
        }
      },
      onPageChanged: (page) {
        if (mounted) {
          setState(() => _currentPage = page);
        }
      },
      builders: PdfViewPinchBuilders<DefaultBuilderOptions>(
        options: const DefaultBuilderOptions(),
        documentLoaderBuilder: (_) => const Center(child: CircularProgressIndicator()),
        pageLoaderBuilder: (_) => const Center(child: CircularProgressIndicator()),
      ),
    );
  }

  Widget _buildImageView() {
    return GestureDetector(
      onDoubleTapDown: (details) => _doubleTapDetails = details,
      onDoubleTap: _handleDoubleTap,
      child: Center(
        child: InteractiveViewer(
          transformationController: _transformationController,
          minScale: 0.5,
          maxScale: 5.0,
          clipBehavior: Clip.none,
          child: Image.memory(
            widget.bytes,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => const Center(
              child: Icon(Icons.broken_image_rounded, color: Colors.white54, size: 64),
            ),
          ),
        ),
      ),
    );
  }
}
