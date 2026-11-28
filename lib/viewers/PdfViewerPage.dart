import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

class PdfViewerPage extends StatefulWidget {
  final String filePath;
  final String fileName;

  const PdfViewerPage({
    super.key,
    required this.filePath,
    required this.fileName,
  });

  @override
  State<PdfViewerPage> createState() =>
      _PdfViewerPageState();
}

class _PdfViewerPageState
    extends State<PdfViewerPage> {
  static const MethodChannel _channel =
  MethodChannel('all_documents/storage');

  final ScrollController _scrollController =
  ScrollController();

  final Map<int, Future<Uint8List>> _pageCache = {};

  int _totalPages = 0;
  int _currentPage = 1;

  double _pageRatio = 1.414;

  bool _loading = true;
  bool _deleting = false;

  String? _error;

  @override
  void initState() {
    super.initState();

    _loadPdfInfo();

    _scrollController.addListener(
      _onScroll,
    );
  }

  // =========================================================
  // LOAD PDF INFO
  // =========================================================

  Future<void> _loadPdfInfo() async {
    try {
      final file =
      File(widget.filePath);

      if (!await file.exists()) {
        throw Exception(
          'PDF file not found.',
        );
      }

      final result =
      await _channel.invokeMethod(
        'getPdfInfo',
        {
          'path': widget.filePath,
        },
      );

      if (!mounted) return;

      final pageCount =
      (result['pageCount'] as num).toInt();

      final width =
      (result['width'] as num).toDouble();

      final height =
      (result['height'] as num).toDouble();

      setState(() {
        _totalPages = pageCount;

        if (width > 0) {
          _pageRatio =
              height / width;
        }

        _loading = false;
      });

      // Preload first pages.
      _preloadAroundPage(0);
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  // =========================================================
  // RENDER PAGE
  // =========================================================

  Future<Uint8List> _renderPage(
      int pageIndex,
      ) {
    final existing =
    _pageCache[pageIndex];

    if (existing != null) {
      return existing;
    }

    final future =
    _renderPageFromNative(pageIndex);

    _pageCache[pageIndex] = future;

    return future;
  }

  Future<Uint8List> _renderPageFromNative(
      int pageIndex,
      ) async {
    final bytes =
    await _channel.invokeMethod<Uint8List>(
      'renderPdfPage',
      {
        'path': widget.filePath,
        'pageIndex': pageIndex,

        // Good quality while keeping
        // scrolling/rendering fast.
        'width': 1080,
      },
    );

    if (bytes == null) {
      throw Exception(
        'Unable to render page.',
      );
    }

    return bytes;
  }

  // =========================================================
  // PRELOAD NEARBY PAGES
  // =========================================================

  void _preloadAroundPage(
      int pageIndex,
      ) {
    for (
    int i = pageIndex - 1;
    i <= pageIndex + 2;
    i++
    ) {
      if (
      i >= 0 &&
          i < _totalPages
      ) {
        _renderPage(i);
      }
    }

    // Keep cache small.
    // This prevents a 100+ page PDF from
    // filling RAM.
    if (_pageCache.length > 8) {
      final keys =
      _pageCache.keys.toList();

      for (
      int i = 0;
      i < keys.length - 6;
      i++
      ) {
        _pageCache.remove(
          keys[i],
        );
      }
    }
  }

  // =========================================================
  // SCROLL LISTENER
  // =========================================================

  void _onScroll() {
    if (!_scrollController.hasClients) {
      return;
    }

    if (_totalPages <= 0) {
      return;
    }

    final max =
        _scrollController
            .position
            .maxScrollExtent;

    if (max <= 0) return;

    final percentage =
    (_scrollController
        .position
        .pixels /
        max)
        .clamp(0.0, 1.0);

    final page =
    (percentage *
        (_totalPages - 1))
        .round();

    final newPage =
        page + 1;

    if (newPage != _currentPage) {
      setState(() {
        _currentPage =
            newPage;
      });

      _preloadAroundPage(
        page,
      );
    }
  }

  // =========================================================
  // GO TO PAGE
  // =========================================================

  void _goToPage() {
    if (_totalPages <= 0) {
      return;
    }

    final controller =
    TextEditingController(
      text: _currentPage.toString(),
    );

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text(
            'Go to page',
          ),
          content: TextField(
            controller: controller,
            autofocus: true,
            keyboardType:
            TextInputType.number,
            decoration:
            InputDecoration(
              hintText:
              'Page number',
              border:
              OutlineInputBorder(
                borderRadius:
                BorderRadius.circular(
                  12,
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(
                  context,
                );
              },
              child:
              const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final page =
                int.tryParse(
                  controller.text,
                );

                if (page == null) {
                  return;
                }

                if (
                page < 1 ||
                    page > _totalPages
                ) {
                  return;
                }

                Navigator.pop(
                  context,
                );

                _jumpToPage(
                  page - 1,
                );
              },
              child:
              const Text('Go'),
            ),
          ],
        );
      },
    );
  }

  void _jumpToPage(
      int pageIndex,
      ) {
    if (!_scrollController.hasClients) {
      return;
    }

    // Because every page has the same
    // approximate ratio, calculate position.
    final viewportWidth =
        MediaQuery.of(context).size.width -
            16;

    final pageHeight =
        viewportWidth *
            _pageRatio;

    final offset =
        pageIndex *
            (pageHeight + 12);

    _scrollController.animateTo(
      offset.clamp(
        0.0,
        _scrollController
            .position
            .maxScrollExtent,
      ),
      duration:
      const Duration(
        milliseconds: 300,
      ),
      curve:
      Curves.easeOutCubic,
    );
  }

  // =========================================================
  // SHARE
  // =========================================================

  Future<void> _sharePdf() async {
    final file =
    File(widget.filePath);

    if (!await file.exists()) {
      return;
    }

    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile(
            widget.filePath,
          ),
        ],
        subject:
        widget.fileName,
      ),
    );
  }

  // =========================================================
  // DELETE
  // =========================================================


  Future<void> _deletePdf() async {
    final confirm =
    await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text(
            'Delete PDF',
          ),
          content: Text(
            'Are you sure you want to delete "${widget.fileName}"?',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(
                  context,
                  false,
                );
              },
              child: const Text(
                'Cancel',
              ),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(
                  context,
                  true,
                );
              },
              child: const Text(
                'Delete',
              ),
            ),
          ],
        );
      },
    );

    if (confirm != true) {
      return;
    }

    setState(() {
      _deleting = true;
    });

    try {
      final file = File(
        widget.filePath,
      );

      if (await file.exists()) {
        await file.delete();
      }

      if (!mounted) return;

      // PDF delete ho gaya
      Navigator.pop(
        context,
        true,
      );

    } catch (e) {
      if (!mounted) return;

      setState(() {
        _deleting = false;
      });

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(
        const SnackBar(
          content: Text(
            'Unable to delete PDF.',
          ),
        ),
      );
    }
  }

  // =========================================================
  // DISPOSE
  // =========================================================

  @override
  void dispose() {
    _scrollController.removeListener(
      _onScroll,
    );

    _scrollController.dispose();

    super.dispose();
  }

  // =========================================================
  // BUILD
  // =========================================================

  @override
  Widget build(
      BuildContext context,
      ) {
    return Scaffold(
      backgroundColor:
      const Color(0xffeeeeee),

      appBar: AppBar(
        elevation: 0,
        titleSpacing: 0,

        leading:
        IconButton(
          icon: const Icon(
            Icons.arrow_back,
          ),
          onPressed: () {
            Navigator.pop(
              context,
            );
          },
        ),

        title: Row(
          children: [
            const Icon(
              Icons
                  .picture_as_pdf_rounded,
              color: Colors.red,
            ),

            const SizedBox(
              width: 10,
            ),

            Expanded(
              child: Text(
                widget.fileName,
                maxLines: 1,
                overflow:
                TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),

      body:
      _buildBody(),

      bottomNavigationBar:
      SafeArea(
        child: Container(
          padding:
          const EdgeInsets.fromLTRB(
            12,
            8,
            12,
            10,
          ),

          decoration:
          BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                blurRadius: 10,
                offset:
                const Offset(
                  0,
                  -2,
                ),
                color:
                Colors.black.withValues(
                  alpha: 0.08,
                ),
              ),
            ],
          ),

          child: Row(
            children: [
              Expanded(
                child:
                OutlinedButton.icon(
                  onPressed:
                  _totalPages > 0
                      ? _goToPage
                      : null,

                  icon:
                  const Icon(
                    Icons
                        .menu_book_rounded,
                  ),

                  label: Text(
                    _totalPages > 0
                        ? '$_currentPage / $_totalPages'
                        : 'Page',
                  ),

                  style:
                  OutlinedButton.styleFrom(
                    minimumSize:
                    const Size(
                      0,
                      50,
                    ),
                    shape:
                    RoundedRectangleBorder(
                      borderRadius:
                      BorderRadius
                          .circular(
                        14,
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(
                width: 10,
              ),

              Expanded(
                child:
                FilledButton.icon(
                  onPressed:
                  _loading
                      ? null
                      : _sharePdf,

                  icon:
                  const Icon(
                    Icons.share_rounded,
                  ),

                  label:
                  const Text(
                    'Share',
                  ),

                  style:
                  FilledButton.styleFrom(
                    minimumSize:
                    const Size(
                      0,
                      50,
                    ),
                    shape:
                    RoundedRectangleBorder(
                      borderRadius:
                      BorderRadius
                          .circular(
                        14,
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(
                width: 10,
              ),

              Expanded(
                child:
                FilledButton.icon(
                  onPressed:
                  _deleting
                      ? null
                      : _deletePdf,

                  icon:
                  _deleting
                      ? const SizedBox(
                    width: 18,
                    height: 18,
                    child:
                    CircularProgressIndicator(
                      strokeWidth: 2,
                    ),
                  )
                      : const Icon(
                    Icons
                        .delete_outline_rounded,
                  ),

                  label:
                  const Text(
                    'Delete',
                  ),

                  style:
                  FilledButton.styleFrom(
                    minimumSize:
                    const Size(
                      0,
                      50,
                    ),
                    backgroundColor:
                    Colors.red,
                    shape:
                    RoundedRectangleBorder(
                      borderRadius:
                      BorderRadius
                          .circular(
                        14,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // =========================================================
  // BODY
  // =========================================================

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize:
          MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(
              height: 14,
            ),
            Text(
              'Preparing PDF...',
              style:
              TextStyle(
                fontSize: 15,
                fontWeight:
                FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding:
          const EdgeInsets.all(
            24,
          ),
          child: Column(
            mainAxisSize:
            MainAxisSize.min,
            children: [
              const Icon(
                Icons
                    .error_outline_rounded,
                size: 55,
                color: Colors.red,
              ),
              const SizedBox(
                height: 15,
              ),
              const Text(
                'Unable to open PDF',
                style:
                TextStyle(
                  fontSize: 18,
                  fontWeight:
                  FontWeight.bold,
                ),
              ),
              const SizedBox(
                height: 8,
              ),
              Text(
                _error!,
                textAlign:
                TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    if (_totalPages == 0) {
      return const Center(
        child: Text(
          'PDF has no pages.',
        ),
      );
    }

    return ListView.builder(
      controller:
      _scrollController,

      // Keep a reasonable amount
      // of pages ready around viewport.
      cacheExtent: 1200,

      physics:
      const ClampingScrollPhysics(),

      itemCount:
      _totalPages,

      itemBuilder:
          (context, index) {
        return _PdfPage(
          key: ValueKey(index),
          pageIndex: index,
          pageRatio:
          _pageRatio,
          renderPage:
          _renderPage,
        );
      },
    );
  }
}

// ===========================================================
// INDIVIDUAL PDF PAGE
// ===========================================================

class _PdfPage
    extends StatefulWidget {
  final int pageIndex;
  final double pageRatio;

  final Future<Uint8List> Function(
      int pageIndex,
      ) renderPage;

  const _PdfPage({
    super.key,
    required this.pageIndex,
    required this.pageRatio,
    required this.renderPage,
  });

  @override
  State<_PdfPage> createState() =>
      _PdfPageState();
}

class _PdfPageState
    extends State<_PdfPage>
    with AutomaticKeepAliveClientMixin {

  late Future<Uint8List> _future;

  @override
  void initState() {
    super.initState();

    _future =
        widget.renderPage(
          widget.pageIndex,
        );
  }

  @override
  bool get wantKeepAlive =>
      true;

  @override
  Widget build(
      BuildContext context,
      ) {
    super.build(context);

    final width =
        MediaQuery.of(context)
            .size
            .width -
            16;

    final height =
        width *
            widget.pageRatio;

    return RepaintBoundary(
      child: Container(
        width: double.infinity,
        margin:
        const EdgeInsets.only(
          left: 8,
          right: 8,
          bottom: 8,
        ),

        color: Colors.white,

        child:
        FutureBuilder<Uint8List>(
          future: _future,

          builder:
              (context, snapshot) {
            if (
            snapshot.connectionState ==
                ConnectionState
                    .waiting
            ) {
              return SizedBox(
                height: height,
                child:
                const Center(
                  child:
                  SizedBox(
                    width: 28,
                    height: 28,
                    child:
                    CircularProgressIndicator(
                      strokeWidth: 2.5,
                    ),
                  ),
                ),
              );
            }

            if (snapshot.hasError) {
              return SizedBox(
                height: height,
                child:
                Center(
                  child: Column(
                    mainAxisSize:
                    MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons
                            .error_outline,
                        color: Colors.red,
                      ),
                      const SizedBox(
                        height: 8,
                      ),
                      Text(
                        'Page ${widget.pageIndex + 1} failed',
                      ),
                    ],
                  ),
                ),
              );
            }

            final bytes =
                snapshot.data;

            if (bytes == null) {
              return SizedBox(
                height: height,
              );
            }

            return Image.memory(
              bytes,

              width: width,
              height: height,

              fit:
              BoxFit.fitWidth,

              // Faster image filtering
              // during scrolling.
              filterQuality:
              FilterQuality.low,

              gaplessPlayback:
              true,

              isAntiAlias:
              false,
            );
          },
        ),
      ),
    );
  }
}