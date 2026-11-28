import 'dart:io';

import 'package:flutter/material.dart';

class TextViewerPage extends StatefulWidget {
  final String filePath;
  final String fileName;

  const TextViewerPage({
    super.key,
    required this.filePath,
    required this.fileName,
  });

  @override
  State<TextViewerPage> createState() => _TextViewerPageState();
}

class _TextViewerPageState extends State<TextViewerPage> {
  String content = '';
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    loadFile();
  }

  Future<void> loadFile() async {
    try {
      final file = File(widget.filePath);

      final text = await file.readAsString();

      if (!mounted) return;

      setState(() {
        content = text;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        error = 'File read nahi ho saki.\n\n$e';
        loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: loading
          ? const Center(
        child: CircularProgressIndicator(),
      )
          : error != null
          ? Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            error!,
            textAlign: TextAlign.center,
          ),
        ),
      )
          : SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: SelectableText(
          content,
          style: const TextStyle(
            fontSize: 15,
            height: 1.5,
          ),
        ),
      ),
    );
  }
}