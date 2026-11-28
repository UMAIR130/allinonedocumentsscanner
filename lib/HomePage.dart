import 'dart:io';

import 'package:allinonedocumentsscanner/viewers/PdfViewerPage.dart';
import 'package:allinonedocumentsscanner/viewers/image_viewer.dart';
import 'package:allinonedocumentsscanner/viewers/text_viewer.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:allinonedocumentsscanner/viewers/cad_viewer.dart';

import 'storage_permission.dart';

import 'package:get/get.dart';
import 'document_controller.dart';


class Homepage extends StatefulWidget {
  const Homepage({super.key});

  @override
  State<Homepage> createState() => _HomepageState();


}

class _HomepageState extends State<Homepage> {
  late final DocumentController controller;

  @override
  void initState() {
    super.initState();
    controller = Get.put(DocumentController());

    WidgetsBinding.instance.addPostFrameCallback((_) {
      checkPermissionAndScan();
    });
  }

  // ======================================================
  // CHECK PERMISSION AND SCAN
  // ======================================================

  Future<void> checkPermissionAndScan() async {
    final granted = await StoragePermission.isGranted();

    if (granted) {
      await scanFiles();
      return;
    }

    if (!mounted) return;

    await showPermissionDialog();
  }

  // ======================================================
  // PERMISSION DIALOG
  // ======================================================

  Future<void> showPermissionDialog() async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.folder_open),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Storage Access Required',
                ),
              ),
            ],
          ),
          content: const Text(
            'All Documents ko aapke documents aur files '
                'automatically scan karne ke liye storage access '
                'permission chahiye.',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
              },
              child: const Text('Later'),
            ),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(dialogContext);

                await StoragePermission.requestPermission();

                // User Android settings mein permission ON karega.
                // App wapas aane ke baad permission check karein.
                await Future.delayed(
                  const Duration(milliseconds: 500),
                );

                if (!mounted) return;

                final granted =
                await StoragePermission.isGranted();

                if (granted) {
                  await scanFiles();
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Storage permission allow karein.',
                      ),
                    ),
                  );
                }
              },
              child: const Text('Allow Access'),
            ),
          ],
        );
      },
    );
  }

  // ======================================================
  // SCAN ALL FILES
  // ======================================================




  Future<void> scanFiles() => controller.scanFiles();

  String getExtension(String fileName) {
    final index = fileName.lastIndexOf('.');

    if (index == -1) {
      return '';
    }

    return fileName
        .substring(index + 1)
        .toLowerCase();
  }

  // ======================================================
  // SUPPORTED EXTENSIONS
  // ======================================================

  bool isSupportedExtension(String extension) {
    const supported = {
      'pdf',

      'doc',
      'docx',

      'xls',
      'xlsx',

      'ppt',
      'pptx',

      'txt',
      'md',
      'csv',
      'json',
      'xml',

      'jpg',
      'jpeg',
      'png',
      'webp',
      'svg',

      'dwg',
      'dxf',

      'zip',
      'rar',
      '7z',
    };

    return supported.contains(extension);
  }

  // ======================================================
  // CATEGORY
  // ======================================================

  String getCategory(String extension) {
    switch (extension) {
      case 'pdf':
        return 'PDF';

      case 'doc':
      case 'docx':
        return 'Word';

      case 'xls':
      case 'xlsx':
        return 'Excel';

      case 'ppt':
      case 'pptx':
        return 'PowerPoint';

      case 'dwg':
      case 'dxf':
        return 'CAD';

      case 'md':
      case 'txt':
      case 'csv':
      case 'json':
      case 'xml':
        return 'Text';

      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'webp':
      case 'svg':
        return 'Images';

      case 'zip':
      case 'rar':
      case '7z':
        return 'Archives';

      default:
        return 'Other';
    }
  }

  // ======================================================
  // ICON
  // ======================================================

  IconData getIcon(String extension) {
    switch (getCategory(extension)) {
      case 'PDF':
        return Icons.picture_as_pdf;

      case 'Word':
        return Icons.description;

      case 'Excel':
        return Icons.table_chart;

      case 'PowerPoint':
        return Icons.slideshow;

      case 'CAD':
        return Icons.architecture;

      case 'Images':
        return Icons.image;

      case 'Archives':
        return Icons.folder_zip;

      case 'Text':
        return Icons.text_snippet;

      default:
        return Icons.insert_drive_file;
    }
  }

  // ======================================================
  // OPEN FILE
  // ======================================================

  Future<void> openFile(
      DocumentFile file,
      )
  async {
    final extension =
    file.extension.toLowerCase();

    // =========================
    // PDF
    // =========================

    // if (extension == 'pdf') {
    //   Navigator.push(
    //     context,
    //     MaterialPageRoute(
    //       builder: (context) =>
    //           PdfViewerPage(
    //             filePath: file.path,
    //             fileName: file.name,
    //           ),
    //     ),
    //   );
    //
    //   return;
    // }

    if (extension == 'pdf') {
      final deleted = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (context) => PdfViewerPage(
            filePath: file.path,
            fileName: file.name,
          ),
        ),
      );

      if (deleted == true && mounted) {
        await scanFiles();
      }

      return;
    }

    // =========================
    // TEXT
    // =========================

    if ([
      'txt',
      'md',
      'csv',
      'json',
      'xml',
    ].contains(extension)) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) =>
              TextViewerPage(
                filePath: file.path,
                fileName: file.name,
              ),
        ),
      );

      return;
    }

    // =========================
    // IMAGES
    // =========================

    if ([
      'jpg',
      'jpeg',
      'png',
      'webp',
    ].contains(extension)) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) =>
              ImageViewerPage(
                filePath: file.path,
                fileName: file.name,
              ),
        ),
      );

      return;
    }

    // =========================
    // CAD
    // =========================

    if ([
      'dxf',
      'dwg',
    ].contains(extension)) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) =>
              CadViewerPage(
                filePath: file.path,
                fileName: file.name,
                extension: extension,
              ),
        ),
      );

      return;
    }

    // =========================
    // OTHER FILES
    // =========================

    await OpenFilex.open(
      file.path,
    );
  }


  // ======================================================
  // CATEGORY COUNT
  // ======================================================

  int countCategory(String category) {
    return controller.files
        .where(
          (file) =>
      getCategory(file.extension) ==
          category,
    )
        .length;
  }

  // ======================================================
  // BUILD
  // ======================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'All Documents',
          style: TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          IconButton(
            onPressed: controller.scanning.value
                ? null
                : checkPermissionAndScan,
            icon: const Icon(
              Icons.refresh,
            ),
          ),
        ],
      ),

      // ==================================================
      // BODY
      // ==================================================

      body: Obx(() => controller.scanning.value
          ? const Center(
        child: Column(
          mainAxisAlignment:
          MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(),

            SizedBox(
              height: 20,
            ),

            Text(
              'Scanning documents...',
              style: TextStyle(
                fontSize: 16,
              ),
            ),
          ],
        ),
      )
          : RefreshIndicator(
        onRefresh: checkPermissionAndScan,

        child: ListView(
          padding: const EdgeInsets.all(16),

          children: [

            // =========================
            // TOTAL FILES
            // =========================

            Text(
              '${controller.files.length} Files Found',
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(
              height: 20,
            ),

            // =========================
            // CATEGORIES GRID
            // =========================

            GridView.count(
              shrinkWrap: true,

              physics:
              const NeverScrollableScrollPhysics(),

              crossAxisCount: 2,

              crossAxisSpacing: 12,

              mainAxisSpacing: 12,

              childAspectRatio: 1.1,

              children: [

                buildCategoryCard(
                  'PDF',
                  Icons.picture_as_pdf,
                  countCategory('PDF'),
                ),

                buildCategoryCard(
                  'Word',
                  Icons.description,
                  countCategory('Word'),
                ),

                buildCategoryCard(
                  'Excel',
                  Icons.table_chart,
                  countCategory('Excel'),
                ),

                buildCategoryCard(
                  'PowerPoint',
                  Icons.slideshow,
                  countCategory('PowerPoint'),
                ),

                buildCategoryCard(
                  'CAD',
                  Icons.architecture,
                  countCategory('CAD'),
                ),

                buildCategoryCard(
                  'Text',
                  Icons.text_snippet,
                  countCategory('Text'),
                ),

                buildCategoryCard(
                  'Images',
                  Icons.image,
                  countCategory('Images'),
                ),

                buildCategoryCard(
                  'Archives',
                  Icons.folder_zip,
                  countCategory('Archives'),
                ),
                buildCategoryCard(
                  'Umair',
                  Icons.folder_zip,
                  countCategory('Umair'),
                ),
              ],
            ),
          ],
        ),      )),
    );
  }

  // ======================================================
  // CATEGORY CARD
  // ======================================================

  Widget buildCategoryCard(
      String title,
      IconData icon,
      int count,
      ) {
    return Card(
      elevation: 2,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          final categoryFiles = controller.files
              .where(
                (file) =>
            getCategory(file.extension) == title,
          )
              .toList();

          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => FileListPage(
                title: title,
                files: categoryFiles,
                getIcon: getIcon,
                onOpen: openFile,
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [

              // =========================
              // ICON
              // =========================

              Icon(
                icon,
                size: 32,
              ),

              const SizedBox(
                width: 12,
              ),

              // =========================
              // TEXT
              // =========================

              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [

                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(
                      height: 4,
                    ),

                    Text(
                      '$count Files',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }


}




// ======================================================
// FILE LIST PAGE
// ======================================================


// ======================================================
// PROFESSIONAL FILE LIST PAGE
// ======================================================

class FileListPage extends StatefulWidget {
  final String title;
  final List<DocumentFile> files;
  final IconData Function(String) getIcon;
  final Future<void> Function(DocumentFile) onOpen;

  const FileListPage({
    super.key,
    required this.title,
    required this.files,
    required this.getIcon,
    required this.onOpen,
  });

  @override
  State<FileListPage> createState() => _FileListPageState();
}

class _FileListPageState extends State<FileListPage> {
  late RxList<DocumentFile> currentFiles;

  @override
  void initState() {
    super.initState();

    currentFiles = List<DocumentFile>.from(widget.files).obs;
  }

  // ======================================================
  // OPEN FILE
  // ======================================================

  Future<void> openSelectedFile(
      DocumentFile file,
      ) async {
    await widget.onOpen(file);

    if (!mounted) return;

    // Agar file delete ho chuki hai
    if (!File(file.path).existsSync()) {
      currentFiles.removeWhere(
            (item) => item.path == file.path,
      );


      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${file.name} deleted successfully',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  // ======================================================
  // FILE ICON BACKGROUND
  // ======================================================

  Color getFileBackground(String extension) {
    switch (extension.toLowerCase()) {
      case 'pdf':
        return Colors.red.withOpacity(0.10);

      case 'doc':
      case 'docx':
        return Colors.blue.withOpacity(0.10);

      case 'xls':
      case 'xlsx':
      case 'csv':
        return Colors.green.withOpacity(0.10);

      case 'ppt':
      case 'pptx':
        return Colors.orange.withOpacity(0.10);

      case 'dwg':
      case 'dxf':
        return Colors.purple.withOpacity(0.10);

      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'webp':
      case 'svg':
        return Colors.pink.withOpacity(0.10);

      case 'zip':
      case 'rar':
      case '7z':
        return Colors.amber.withOpacity(0.12);

      case 'txt':
      case 'md':
      case 'json':
      case 'xml':
        return Colors.blueGrey.withOpacity(0.10);

      default:
        return Colors.grey.withOpacity(0.10);
    }
  }

  // ======================================================
  // FILE ICON COLOR
  // ======================================================

  Color getFileIconColor(String extension) {
    switch (extension.toLowerCase()) {
      case 'pdf':
        return Colors.red;

      case 'doc':
      case 'docx':
        return Colors.blue;

      case 'xls':
      case 'xlsx':
      case 'csv':
        return Colors.green;

      case 'ppt':
      case 'pptx':
        return Colors.orange;

      case 'dwg':
      case 'dxf':
        return Colors.purple;

      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'webp':
      case 'svg':
        return Colors.pink;

      case 'zip':
      case 'rar':
      case '7z':
        return Colors.amber.shade800;

      case 'txt':
      case 'md':
      case 'json':
      case 'xml':
        return Colors.blueGrey;

      default:
        return Colors.grey.shade700;
    }
  }

  // ======================================================
  // BUILD
  // ======================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FA),

      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,

        titleSpacing: 18,

        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),

            Text(
              '${currentFiles.length} files',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey.shade600,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),

      body: Obx(() => currentFiles.isEmpty
          ? _buildEmptyState()
          : ListView.builder(
        padding: const EdgeInsets.fromLTRB(
          14,
          14,
          14,
          24,
        ),

        itemCount: currentFiles.length,

        itemBuilder: (
            context,
            index,
            ) {
          final file = currentFiles[index];

          return _buildFileCard(
            file,
            index,
          );
        },
      )),
    );
  }

  // ======================================================
  // FILE CARD
  // ======================================================

  Widget _buildFileCard(
      DocumentFile file,
      int index,
      ) {
    final extension =
    file.extension.toLowerCase();

    final iconColor =
    getFileIconColor(extension);

    final iconBackground =
    getFileBackground(extension);

    return Container(
      margin: const EdgeInsets.only(
        bottom: 10,
      ),

      decoration: BoxDecoration(
        color: Colors.white,

        borderRadius:
        BorderRadius.circular(16),

        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(
              0.045,
            ),
            blurRadius: 10,
            offset: const Offset(
              0,
              3,
            ),
          ),
        ],
      ),

      child: Material(
        color: Colors.transparent,

        borderRadius:
        BorderRadius.circular(16),

        child: InkWell(
          borderRadius:
          BorderRadius.circular(16),

          onTap: () async {
            await openSelectedFile(file);
          },

          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 13,
            ),

            child: Row(
              children: [

                // ========================================
                // FILE ICON
                // ========================================

                Container(
                  width: 52,
                  height: 52,

                  decoration: BoxDecoration(
                    color: iconBackground,

                    borderRadius:
                    BorderRadius.circular(14),
                  ),

                  child: Center(
                    child: Icon(
                      widget.getIcon(
                        extension,
                      ),

                      size: 28,

                      color: iconColor,
                    ),
                  ),
                ),

                const SizedBox(
                  width: 14,
                ),

                // ========================================
                // FILE INFORMATION
                // ========================================

                Expanded(
                  child: Column(
                    crossAxisAlignment:
                    CrossAxisAlignment.start,

                    children: [

                      Text(
                        file.name,

                        maxLines: 2,

                        overflow:
                        TextOverflow.ellipsis,

                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight:
                          FontWeight.w600,
                          color:
                          Colors.black87,
                        ),
                      ),

                      const SizedBox(
                        height: 6,
                      ),

                      Row(
                        children: [

                          // EXTENSION
                          Container(
                            padding:
                            const EdgeInsets
                                .symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),

                            decoration:
                            BoxDecoration(
                              color: iconBackground,

                              borderRadius:
                              BorderRadius
                                  .circular(6),
                            ),

                            child: Text(
                              extension
                                  .toUpperCase(),

                              style: TextStyle(
                                fontSize: 10,
                                fontWeight:
                                FontWeight.w700,
                                color:
                                iconColor,
                              ),
                            ),
                          ),

                          const SizedBox(
                            width: 8,
                          ),

                          // DOCUMENT TYPE
                          Flexible(
                            child: Text(
                              _getFileType(
                                extension,
                              ),

                              maxLines: 1,

                              overflow:
                              TextOverflow
                                  .ellipsis,

                              style: TextStyle(
                                fontSize: 12,
                                color:
                                Colors.grey
                                    .shade600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(
                  width: 8,
                ),

                // ========================================
                // ARROW
                // ========================================

                Container(
                  width: 34,
                  height: 34,

                  decoration: BoxDecoration(
                    color:
                    Colors.grey.shade100,

                    shape: BoxShape.circle,
                  ),

                  child: Icon(
                    Icons
                        .arrow_forward_ios_rounded,

                    size: 15,

                    color:
                    Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ======================================================
  // FILE TYPE
  // ======================================================

  String _getFileType(
      String extension,
      ) {
    switch (extension) {
      case 'pdf':
        return 'PDF Document';

      case 'doc':
      case 'docx':
        return 'Word Document';

      case 'xls':
      case 'xlsx':
        return 'Excel Spreadsheet';

      case 'csv':
        return 'CSV File';

      case 'ppt':
      case 'pptx':
        return 'PowerPoint Presentation';

      case 'dwg':
        return 'AutoCAD Drawing';

      case 'dxf':
        return 'CAD Drawing';

      case 'txt':
        return 'Text Document';

      case 'md':
        return 'Markdown Document';

      case 'json':
        return 'JSON File';

      case 'xml':
        return 'XML File';

      case 'jpg':
      case 'jpeg':
        return 'JPEG Image';

      case 'png':
        return 'PNG Image';

      case 'webp':
        return 'WebP Image';

      case 'svg':
        return 'SVG Image';

      case 'zip':
        return 'ZIP Archive';

      case 'rar':
        return 'RAR Archive';

      case '7z':
        return '7-Zip Archive';

      default:
        return 'Document';
    }
  }

  // ======================================================
  // EMPTY STATE
  // ======================================================

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),

        child: Column(
          mainAxisAlignment:
          MainAxisAlignment.center,

          children: [

            Container(
              width: 90,
              height: 90,

              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                shape: BoxShape.circle,
              ),

              child: Icon(
                Icons.folder_open_rounded,
                size: 45,
                color: Colors.grey.shade500,
              ),
            ),

            const SizedBox(
              height: 20,
            ),

            const Text(
              'No files found',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
              ),
            ),

            const SizedBox(
              height: 8,
            ),

            Text(
              'There are no ${widget.title} files available.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey.shade600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
