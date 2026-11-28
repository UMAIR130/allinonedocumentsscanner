
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../src/rust/api/document.dart' as rust;

class CadViewerPage extends StatefulWidget {
  final String filePath;
  final String fileName;
  final String extension;

  const CadViewerPage({
    super.key,
    required this.filePath,
    required this.fileName,
    required this.extension,
  });

  @override
  State<CadViewerPage> createState() => _CadViewerPageState();
}

enum CadTool {
  select,
  distance,
  area,
  angle,
  line,
  circle,
  polyline,
}

class _CadViewerPageState extends State<CadViewerPage> {
  BigInt? sessionId;

  bool loading = true;
  String? errorMessage;

  Map<String, dynamic>? documentJson;

  double zoom = 1.0;
  Offset pan = Offset.zero;

  double lineThickness = 1.0;

  bool darkBackground = true;
  bool showGrid = true;
  bool snapToGrid = false;
  bool showCrosshair = true;
  bool showCenterMarker = true;
  bool showText = true;
  bool showObjectColors = true;

  final Set<int> hiddenLayers = {};

  CadTool activeTool = CadTool.select;

  final List<Offset> measurementPoints = [];

// In-memory editor history. Saving to the source CAD file requires Rust APIs.
  final List<String> _undoStack = [];
  final List<String> _redoStack = [];
  static const int _maxHistory = 100;

  Offset? cursorScreenPosition;
  Offset? cursorCadPosition;

  Map<String, dynamic>? selectedEntity;

  double _gestureStartZoom = 1.0;
  Offset _gestureStartPan = Offset.zero;

  @override
  void initState() {
    super.initState();
    _openCadFile();
  }

  Future<void> _openCadFile() async {
    try {
      setState(() {
        loading = true;
        errorMessage = null;
      });

      final result = await rust.openDocument(
        path: widget.filePath,
      );

      sessionId = result.sessionId;

      if (result.documentJson.isEmpty) {
        throw Exception('CAD document data empty hai.');
      }

      final decoded = jsonDecode(result.documentJson);

      if (decoded is! Map<String, dynamic>) {
        throw Exception('CAD document JSON invalid hai.');
      }

      if (!mounted) return;

      setState(() {
        documentJson = decoded;
        loading = false;
      });

      debugPrint(
        'CAD loaded: ${result.displayName} '
            'entities=${result.totalEntityCount} '
            'format=${result.formatId}',
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
        errorMessage = 'CAD file open nahi ho saki.\n\n$e';
      });
    }
  }

  Map<String, dynamic>? get _sceneData {
    final scene = documentJson?['scene'];
    if (scene is! Map<String, dynamic>) return null;
    final data = scene['scene'];
    return data is Map<String, dynamic> ? data : null;
  }

  List<dynamic>? get _entities {
    final entities = _sceneData?['entities'];
    return entities is List ? entities : null;
  }

  int get _activeLayerId {
    final layers = _sceneData?['layers'];
    if (layers is List) {
      for (final layer in layers) {
        if (layer is Map<String, dynamic>) {
          final id = _intValue(layer['id']);
          if (id != null) return id;
        }
      }
    }
    return 0;
  }

  void _saveHistory() {
    if (documentJson == null) return;
    _undoStack.add(jsonEncode(documentJson));
    if (_undoStack.length > _maxHistory) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty || documentJson == null) return;
    final current = jsonEncode(documentJson);
    final previous = _undoStack.removeLast();
    _redoStack.add(current);
    setState(() {
      documentJson = jsonDecode(previous) as Map<String, dynamic>;
      selectedEntity = null;
      measurementPoints.clear();
    });
  }

  void _redo() {
    if (_redoStack.isEmpty || documentJson == null) return;
    final current = jsonEncode(documentJson);
    final next = _redoStack.removeLast();
    _undoStack.add(current);
    setState(() {
      documentJson = jsonDecode(next) as Map<String, dynamic>;
      selectedEntity = null;
      measurementPoints.clear();
    });
  }

  int _generateEntityId() {
    var maxId = 0;
    for (final entity in _entities ?? <dynamic>[]) {
      if (entity is Map<String, dynamic>) {
        final id = _intValue(entity['id']);
        if (id != null && id > maxId) maxId = id;
      }
    }
    return maxId + 1;
  }

  Map<String, dynamic> _makeEntity(Map<String, dynamic> geometry) => {
    'id': _generateEntityId(),
    'layer_id': _activeLayerId,
    'color_argb': 0xFFFFFFFF,
    'geometry': geometry,
  };

  void _addLine(Offset a, Offset b) {
    if ((b - a).distance < 0.000001 || _entities == null) return;
    _saveHistory();
    setState(() {
      _entities!.add(_makeEntity({'kind': 'line', 'start': {'x': a.dx, 'y': a.dy}, 'end': {'x': b.dx, 'y': b.dy}}));
      measurementPoints.clear();
    });
  }

  void _addCircle(Offset center, Offset edge) {
    final radius = (edge - center).distance;
    if (radius < 0.000001 || _entities == null) return;
    _saveHistory();
    setState(() {
      _entities!.add(_makeEntity({'kind': 'circle', 'center': {'x': center.dx, 'y': center.dy}, 'radius': radius}));
      measurementPoints.clear();
    });
  }

  void _addPolyline(List<Offset> points, {bool closed = false}) {
    if (points.length < 2 || _entities == null) return;
    _saveHistory();
    setState(() {
      _entities!.add(_makeEntity({
        'kind': 'polyline',
        'points': points.map((p) => {'x': p.dx, 'y': p.dy}).toList(),
        'closed': closed,
      }));
      measurementPoints.clear();
      activeTool = CadTool.select;
    });
  }

  void _finishPolyline() {
    if (activeTool == CadTool.polyline && measurementPoints.length >= 2) {
      _addPolyline(List<Offset>.from(measurementPoints));
    }
  }

  void _deleteSelectedEntity() {
    final id = _intValue(selectedEntity?['id']);
    if (id == null || _entities == null) return;
    _saveHistory();
    setState(() {
      _entities!.removeWhere((item) => item is Map<String, dynamic> && _intValue(item['id']) == id);
      selectedEntity = null;
    });
  }

  void _showDrawingTools() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1A1D23),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Drawing Tools', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
            _measurementButton(Icons.ads_click, 'Select', CadTool.select),
            _measurementButton(Icons.show_chart, 'Line (tap start, then end)', CadTool.line),
            _measurementButton(Icons.circle_outlined, 'Circle (tap center, then edge)', CadTool.circle),
            _measurementButton(Icons.polyline, 'Polyline (tap points)', CadTool.polyline),
            ListTile(leading: const Icon(Icons.check, color: Colors.white), title: const Text('Finish Polyline', style: TextStyle(color: Colors.white)), onTap: () { Navigator.pop(sheetContext); _finishPolyline(); }),
          ]),
        ),
      ),
    );
  }

  void _zoomIn() {
    setState(() {
      zoom = math.min(zoom * 1.25, 100.0);
    });
  }

  void _zoomOut() {
    setState(() {
      zoom = math.max(zoom / 1.25, 0.05);
    });
  }

  void _resetView() {
    setState(() {
      zoom = 1.0;
      pan = Offset.zero;
    });
  }

  void _fitDrawing() {
    setState(() {
      zoom = 1.0;
      pan = Offset.zero;
    });
  }

  void _clearMeasurement() {
    setState(() {
      measurementPoints.clear();
      activeTool = CadTool.select;
    });
  }

  void _setTool(CadTool tool) {
    setState(() {
      activeTool = tool;
      measurementPoints.clear();
      selectedEntity = null;
    });
  }

  @override
  void dispose() {
    final currentSession = sessionId;

    if (currentSession != null) {
      try {
        rust.closeDocument(
          sessionId: currentSession,
        );
      } catch (_) {}
    }

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: darkBackground
          ? const Color(0xFF101216)
          : Colors.white,
      appBar: AppBar(
        backgroundColor: const Color(0xFF17191F),
        foregroundColor: Colors.white,
        elevation: 0,
        titleSpacing: 8,
        title: Row(
          children: [
            const Icon(
              Icons.architecture,
              size: 22,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Undo',
            onPressed: loading || _undoStack.isEmpty ? null : _undo,
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: 'Redo',
            onPressed: loading || _redoStack.isEmpty ? null : _redo,
            icon: const Icon(Icons.redo),
          ),
          IconButton(
            tooltip: 'Draw Tools',
            onPressed: loading ? null : _showDrawingTools,
            icon: const Icon(Icons.draw),
          ),
          IconButton(
            tooltip: 'Delete Selected',
            onPressed: loading || selectedEntity == null ? null : _deleteSelectedEntity,
            icon: const Icon(Icons.delete_outline),
          ),
          IconButton(
            tooltip: 'Layers',
            onPressed: loading ? null : _showLayers,
            icon: const Icon(Icons.layers),
          ),
          IconButton(
            tooltip: 'Display',
            onPressed: loading ? null : _showDisplaySettings,
            icon: const Icon(Icons.tune),
          ),
          IconButton(
            tooltip: 'Measure',
            onPressed: loading ? null : _showMeasurementTools,
            icon: const Icon(Icons.straighten),
          ),
        ],
      ),
      body: Stack(
        children: [
          _buildBody(),

          if (!loading && errorMessage == null)
            Positioned(
              right: 14,
              bottom: 14,
              child: _buildFloatingControls(),
            ),

          if (!loading && errorMessage == null)
            Positioned(
              left: 14,
              bottom: 14,
              child: _buildStatusBar(),
            ),

          if (!loading &&
              errorMessage == null &&
              activeTool != CadTool.select)
            Positioned(
              top: 14,
              left: 14,
              right: 14,
              child: _buildMeasurementBanner(),
            ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text(
              'CAD file loading...',
              style: TextStyle(
                color: Colors.white70,
              ),
            ),
          ],
        ),
      );
    }

    if (errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            errorMessage!,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
            ),
          ),
        ),
      );
    }

    if (documentJson == null) {
      return const Center(
        child: Text(
          'CAD document available nahi hai.',
          style: TextStyle(
            color: Colors.white,
          ),
        ),
      );
    }

    return Listener(
      onPointerDown: (_) {},
      onPointerUp: (_) {},
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,

        onScaleStart: (details) {
          _gestureStartZoom = zoom;
          _gestureStartPan = pan;
        },

        onScaleUpdate: (details) {
          setState(() {
            zoom = (_gestureStartZoom * details.scale)
                .clamp(0.05, 100.0);

            pan =
                _gestureStartPan +
                    details.focalPointDelta;
          });
        },

        onTapUp: (details) {
          _handleTap(details.localPosition);
        },

        onDoubleTap: activeTool == CadTool.polyline ? _finishPolyline : _resetView,

        child: MouseRegion(
          cursor: activeTool == CadTool.select
              ? SystemMouseCursors.grab
              : SystemMouseCursors.precise,

          onHover: (event) {
            _updateCursor(event.localPosition);
          },

          child: Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent) {
                final delta = event.scrollDelta.dy;

                setState(() {
                  if (delta < 0) {
                    zoom = math.min(
                      zoom * 1.12,
                      100.0,
                    );
                  } else {
                    zoom = math.max(
                      zoom / 1.12,
                      0.05,
                    );
                  }
                });
              }
            },

            child: CustomPaint(
              painter: _CadPainter(
                document: documentJson!,
                zoom: zoom,
                pan: pan,
                lineThickness: lineThickness,
                darkBackground: darkBackground,
                showGrid: showGrid,
                showCrosshair: showCrosshair,
                showCenterMarker: showCenterMarker,
                showText: showText,
                showObjectColors: showObjectColors,
                hiddenLayers: hiddenLayers,
                measurementPoints: measurementPoints,
                cursorScreenPosition: cursorScreenPosition,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }

  void _updateCursor(Offset screenPosition) {
    final result = _screenToCad(
      screenPosition,
      context.size ?? Size.zero,
    );

    setState(() {
      cursorScreenPosition = screenPosition;
      cursorCadPosition = result;
    });
  }

  Offset? _screenToCad(
      Offset screen,
      Size size,
      ) {
    final scene = documentJson?['scene'];

    if (scene is! Map<String, dynamic>) {
      return null;
    }

    final sceneData = scene['scene'];

    if (sceneData is! Map<String, dynamic>) {
      return null;
    }

    final bounds = sceneData['bounds'];

    if (bounds is! Map<String, dynamic>) {
      return null;
    }

    final min = bounds['min'];
    final max = bounds['max'];

    if (min is! Map<String, dynamic> ||
        max is! Map<String, dynamic>) {
      return null;
    }

    final minX = _number(min['x']);
    final minY = _number(min['y']);
    final maxX = _number(max['x']);
    final maxY = _number(max['y']);

    if (minX == null ||
        minY == null ||
        maxX == null ||
        maxY == null) {
      return null;
    }

    final cadBounds = Rect.fromLTRB(
      minX,
      minY,
      maxX,
      maxY,
    );

    if (cadBounds.width <= 0 ||
        cadBounds.height <= 0) {
      return null;
    }

    final scaleX =
        size.width / cadBounds.width;

    final scaleY =
        size.height / cadBounds.height;

    final fitScale =
        math.min(scaleX, scaleY) * 0.90;

    final finalScale =
        fitScale * zoom;

    if (finalScale == 0) {
      return null;
    }

    final screenCenter = Offset(
      size.width / 2,
      size.height / 2,
    );

    final cadCenter = Offset(
      cadBounds.center.dx,
      cadBounds.center.dy,
    );

    final x =
        ((screen.dx - screenCenter.dx - pan.dx) /
            finalScale) +
            cadCenter.dx;

    final y =
        ((screenCenter.dy + pan.dy - screen.dy) /
            finalScale) +
            cadCenter.dy;

    return Offset(
      x,
      y,
    );
  }

  void _handleTap(Offset screenPosition) {
    final size = context.size ?? Size.zero;

    final cadPoint = _screenToCad(
      screenPosition,
      size,
    );

    if (cadPoint == null) return;

    if (activeTool == CadTool.line || activeTool == CadTool.circle || activeTool == CadTool.polyline) {
      final point = snapToGrid ? _snapPoint(cadPoint) : cadPoint;
      if (activeTool == CadTool.polyline) {
        setState(() => measurementPoints.add(point));
      } else {
        setState(() => measurementPoints.add(point));
        if (measurementPoints.length == 2) {
          final points = List<Offset>.from(measurementPoints);
          if (activeTool == CadTool.line) _addLine(points[0], points[1]);
          if (activeTool == CadTool.circle) _addCircle(points[0], points[1]);
        }
      }
      return;
    }

    if (activeTool == CadTool.select) {
      final entity = _findNearestEntity(
        cadPoint,
      );

      setState(() {
        selectedEntity = entity;
      });

      if (entity != null) {
        _showEntityInfo(entity);
      }

      return;
    }

    Offset point = cadPoint;

    if (snapToGrid) {
      point = _snapPoint(point);
    }

    setState(() {
      measurementPoints.add(point);
    });

    if (activeTool == CadTool.distance &&
        measurementPoints.length >= 2) {
      _showDistanceResult();
    }

    if (activeTool == CadTool.area &&
        measurementPoints.length >= 3) {
      _showAreaResult();
    }

    if (activeTool == CadTool.angle &&
        measurementPoints.length >= 3) {
      _showAngleResult();
    }
  }

  Offset _snapPoint(Offset point) {
    const gridSize = 10.0;

    return Offset(
      (point.dx / gridSize).round() *
          gridSize,
      (point.dy / gridSize).round() *
          gridSize,
    );
  }

  Map<String, dynamic>? _findNearestEntity(
      Offset point,
      ) {
    final scene = documentJson?['scene'];

    if (scene is! Map<String, dynamic>) {
      return null;
    }

    final sceneData = scene['scene'];

    if (sceneData is! Map<String, dynamic>) {
      return null;
    }

    final entities = sceneData['entities'];

    if (entities is! List) {
      return null;
    }

    Map<String, dynamic>? nearest;
    double nearestDistance = double.infinity;

    for (final item in entities) {
      if (item is! Map<String, dynamic>) {
        continue;
      }

      final layerId =
      _intValue(item['layer_id']);

      if (layerId != null &&
          hiddenLayers.contains(layerId)) {
        continue;
      }

      final geometry = item['geometry'];

      if (geometry is! Map<String, dynamic>) {
        continue;
      }

      final kind = geometry['kind'];

      Offset? center;

      if (kind == 'point') {
        center = _point(
          geometry['position'],
        );
      } else if (kind == 'line') {
        final a = _point(
          geometry['start'],
        );

        final b = _point(
          geometry['end'],
        );

        if (a != null && b != null) {
          center = Offset(
            (a.dx + b.dx) / 2,
            (a.dy + b.dy) / 2,
          );
        }
      } else if (kind == 'circle' ||
          kind == 'arc') {
        center = _point(
          geometry['center'],
        );
      } else if (kind == 'polyline') {
        final points =
        geometry['points'];

        if (points is List &&
            points.isNotEmpty) {
          center = _point(
            points.first,
          );
        }
      } else if (kind == 'text') {
        center = _point(
          geometry['origin'],
        );
      }

      if (center == null) {
        continue;
      }

      final distance =
          (center - point).distance;

      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearest = item;
      }
    }

    return nearest;
  }

  void _showDistanceResult() {
    if (measurementPoints.length < 2) {
      return;
    }

    final a = measurementPoints[
    measurementPoints.length - 2];

    final b = measurementPoints[
    measurementPoints.length - 1];

    final distance =
        (b - a).distance;

    _showResultDialog(
      'Distance',
      'Distance: ${_formatNumber(distance)}',
    );
  }

  void _showAreaResult() {
    if (measurementPoints.length < 3) {
      return;
    }

    double area = 0;

    for (int i = 0;
    i < measurementPoints.length;
    i++) {
      final current =
      measurementPoints[i];

      final next =
      measurementPoints[
      (i + 1) %
          measurementPoints.length];

      area +=
          current.dx * next.dy -
              next.dx * current.dy;
    }

    area = area.abs() / 2;

    _showResultDialog(
      'Area',
      'Area: ${_formatNumber(area)}',
    );
  }

  void _showAngleResult() {
    if (measurementPoints.length < 3) {
      return;
    }

    final a = measurementPoints[
    measurementPoints.length - 3];

    final b = measurementPoints[
    measurementPoints.length - 2];

    final c = measurementPoints[
    measurementPoints.length - 1];

    final ba = a - b;
    final bc = c - b;

    final denominator =
        ba.distance * bc.distance;

    if (denominator == 0) {
      return;
    }

    var cosine =
        (ba.dx * bc.dx +
            ba.dy * bc.dy) /
            denominator;

    cosine =
        cosine.clamp(-1.0, 1.0);

    final angle =
        math.acos(cosine) *
            180 /
            math.pi;

    _showResultDialog(
      'Angle',
      'Angle: ${_formatNumber(angle)}°',
    );
  }

  void _showResultDialog(
      String title,
      String message,
      ) {
    showDialog(
      context: context,
      builder: (_) {
        return AlertDialog(
          title: Text(title),
          content: Text(
            message,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
              },
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  void _showEntityInfo(
      Map<String, dynamic> entity,
      ) {
    final geometry =
    entity['geometry'];

    if (geometry is! Map<String, dynamic>) {
      return;
    }

    final kind =
        geometry['kind'] ?? 'unknown';

    final layerId =
    entity['layer_id'];

    final entityId =
    entity['id'];

    String details =
        'Entity ID: $entityId\n'
        'Type: $kind\n'
        'Layer ID: $layerId';

    if (kind == 'line') {
      final start =
      _point(geometry['start']);

      final end =
      _point(geometry['end']);

      if (start != null && end != null) {
        details +=
        '\n\nStart: '
            '${_formatNumber(start.dx)}, '
            '${_formatNumber(start.dy)}';

        details +=
        '\nEnd: '
            '${_formatNumber(end.dx)}, '
            '${_formatNumber(end.dy)}';

        details +=
        '\nLength: '
            '${_formatNumber((end - start).distance)}';
      }
    }

    if (kind == 'circle') {
      final radius =
      _number(geometry['radius']);

      if (radius != null) {
        details +=
        '\n\nRadius: '
            '${_formatNumber(radius)}';

        details +=
        '\nDiameter: '
            '${_formatNumber(radius * 2)}';
      }
    }

    if (kind == 'text') {
      details +=
      '\n\nText: '
          '${geometry['value'] ?? ''}';
    }

    _showResultDialog(
      'Entity Information',
      details,
    );
  }

  void _showLayers() {
    final scene = documentJson?['scene'];

    if (scene is! Map<String, dynamic>) {
      return;
    }

    final sceneData =
    scene['scene'];

    if (sceneData is! Map<String, dynamic>) {
      return;
    }

    final layers =
    sceneData['layers'];

    if (layers is! List) {
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1D23),
      isScrollControlled: true,
      builder: (_) {
        return StatefulBuilder(
          builder: (
              context,
              modalSetState,
              ) {
            return SafeArea(
              child: SizedBox(
                height:
                MediaQuery.of(context)
                    .size
                    .height *
                    0.75,
                child: Column(
                  children: [
                    const Padding(
                      padding:
                      EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Icon(
                            Icons.layers,
                            color: Colors.white,
                          ),
                          SizedBox(width: 10),
                          Text(
                            'Layers',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight:
                              FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(
                      color: Colors.white12,
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount:
                        layers.length,
                        itemBuilder:
                            (_, index) {
                          final layer =
                          layers[index];

                          if (layer
                          is! Map<String, dynamic>) {
                            return const SizedBox();
                          }

                          final id =
                          _intValue(
                            layer['id'],
                          );

                          if (id == null) {
                            return const SizedBox();
                          }

                          final name =
                              layer['name'] ??
                                  'Unnamed Layer';

                          final color =
                          _cadColor(
                            layer[
                            'color_argb'],
                          );

                          final visible =
                          !hiddenLayers
                              .contains(id);

                          return ListTile(
                            leading:
                            Container(
                              width: 28,
                              height: 28,
                              decoration:
                              BoxDecoration(
                                color: color,
                                shape:
                                BoxShape.circle,
                                border:
                                Border.all(
                                  color:
                                  Colors.white38,
                                ),
                              ),
                            ),
                            title: Text(
                              name.toString(),
                              style:
                              const TextStyle(
                                color:
                                Colors.white,
                              ),
                            ),
                            subtitle: Text(
                              'Layer ID: $id',
                              style:
                              const TextStyle(
                                color:
                                Colors.white54,
                              ),
                            ),
                            trailing:
                            Switch(
                              value: visible,
                              onChanged:
                                  (value) {
                                setState(() {
                                  if (value) {
                                    hiddenLayers
                                        .remove(
                                        id);
                                  } else {
                                    hiddenLayers
                                        .add(id);
                                  }
                                });

                                modalSetState(
                                      () {},
                                );
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showDisplaySettings() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1D23),
      isScrollControlled: true,
      builder: (_) {
        return StatefulBuilder(
          builder: (
              context,
              modalSetState,
              ) {
            return SafeArea(
              child: SingleChildScrollView(
                child: Padding(
                  padding:
                  const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment:
                    CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Display',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight:
                          FontWeight.bold,
                        ),
                      ),

                      const SizedBox(
                        height: 18,
                      ),

                      SwitchListTile(
                        title: const Text(
                          'Black Background',
                          style: TextStyle(
                            color: Colors.white,
                          ),
                        ),
                        value:
                        darkBackground,
                        onChanged: (value) {
                          setState(() {
                            darkBackground =
                                value;
                          });

                          modalSetState(
                                () {},
                          );
                        },
                      ),

                      SwitchListTile(
                        title: const Text(
                          'Grid',
                          style: TextStyle(
                            color: Colors.white,
                          ),
                        ),
                        value: showGrid,
                        onChanged: (value) {
                          setState(() {
                            showGrid = value;
                          });

                          modalSetState(
                                () {},
                          );
                        },
                      ),

                      SwitchListTile(
                        title: const Text(
                          'Snap to Grid',
                          style: TextStyle(
                            color: Colors.white,
                          ),
                        ),
                        value: snapToGrid,
                        onChanged: (value) {
                          setState(() {
                            snapToGrid =
                                value;
                          });

                          modalSetState(
                                () {},
                          );
                        },
                      ),

                      SwitchListTile(
                        title: const Text(
                          'Crosshair',
                          style: TextStyle(
                            color: Colors.white,
                          ),
                        ),
                        value:
                        showCrosshair,
                        onChanged: (value) {
                          setState(() {
                            showCrosshair =
                                value;
                          });

                          modalSetState(
                                () {},
                          );
                        },
                      ),

                      SwitchListTile(
                        title: const Text(
                          'Center Marker',
                          style: TextStyle(
                            color: Colors.white,
                          ),
                        ),
                        value:
                        showCenterMarker,
                        onChanged: (value) {
                          setState(() {
                            showCenterMarker =
                                value;
                          });

                          modalSetState(
                                () {},
                          );
                        },
                      ),

                      SwitchListTile(
                        title: const Text(
                          'Text Visibility',
                          style: TextStyle(
                            color: Colors.white,
                          ),
                        ),
                        value: showText,
                        onChanged: (value) {
                          setState(() {
                            showText = value;
                          });

                          modalSetState(
                                () {},
                          );
                        },
                      ),

                      SwitchListTile(
                        title: const Text(
                          'Object Colors',
                          style: TextStyle(
                            color: Colors.white,
                          ),
                        ),
                        value:
                        showObjectColors,
                        onChanged: (value) {
                          setState(() {
                            showObjectColors =
                                value;
                          });

                          modalSetState(
                                () {},
                          );
                        },
                      ),

                      const SizedBox(
                        height: 12,
                      ),

                      const Text(
                        'Line Thickness',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight:
                          FontWeight.w600,
                        ),
                      ),

                      Slider(
                        min: 0.5,
                        max: 5.0,
                        divisions: 18,
                        value:
                        lineThickness,
                        label:
                        lineThickness
                            .toStringAsFixed(
                            1),
                        onChanged: (value) {
                          setState(() {
                            lineThickness =
                                value;
                          });

                          modalSetState(
                                () {},
                          );
                        },
                      ),

                      const SizedBox(
                        height: 10,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showMeasurementTools() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1D23),
      builder: (_) {
        return SafeArea(
          child: Padding(
            padding:
            const EdgeInsets.all(18),
            child: Column(
              mainAxisSize:
              MainAxisSize.min,
              children: [
                const Text(
                  'Measurement',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight:
                    FontWeight.bold,
                  ),
                ),

                const SizedBox(
                  height: 15,
                ),

                _measurementButton(
                  Icons.ads_click,
                  'Select / Entity Info',
                  CadTool.select,
                ),

                _measurementButton(
                  Icons.straighten,
                  'Measure Distance',
                  CadTool.distance,
                ),

                _measurementButton(
                  Icons.square_foot,
                  'Measure Area',
                  CadTool.area,
                ),

                _measurementButton(
                  Icons.architecture,
                  'Measure Angle',
                  CadTool.angle,
                ),

                ListTile(
                  leading: const Icon(
                    Icons.clear_all,
                    color: Colors.white,
                  ),
                  title: const Text(
                    'Clear Measurement',
                    style: TextStyle(
                      color: Colors.white,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    _clearMeasurement();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _measurementButton(
      IconData icon,
      String title,
      CadTool tool,
      ) {
    return ListTile(
      leading: Icon(
        icon,
        color: Colors.white,
      ),
      title: Text(
        title,
        style: const TextStyle(
          color: Colors.white,
        ),
      ),
      onTap: () {
        Navigator.pop(context);
        _setTool(tool);
      },
    );
  }

  Widget _buildFloatingControls() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xDD1B1E24),
        borderRadius:
        BorderRadius.circular(14),
        border: Border.all(
          color: Colors.white12,
        ),
        boxShadow: const [
          BoxShadow(
            blurRadius: 12,
            color: Colors.black54,
          ),
        ],
      ),
      child: Column(
        children: [
          _controlButton(
            icon: Icons.add,
            tooltip: 'Zoom In',
            onPressed: _zoomIn,
          ),
          _controlDivider(),
          _controlButton(
            icon: Icons.remove,
            tooltip: 'Zoom Out',
            onPressed: _zoomOut,
          ),
          _controlDivider(),
          _controlButton(
            icon: Icons.fit_screen,
            tooltip: 'Fit Drawing',
            onPressed: _fitDrawing,
          ),
          _controlDivider(),
          _controlButton(
            icon: Icons.refresh,
            tooltip: 'Reset',
            onPressed: _resetView,
          ),
        ],
      ),
    );
  }

  Widget _controlButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius:
        BorderRadius.circular(14),
        onTap: onPressed,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(
            icon,
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  Widget _controlDivider() {
    return Container(
      width: 30,
      height: 1,
      color: Colors.white12,
    );
  }

  Widget _buildStatusBar() {
    String text =
        '${(zoom * 100).round()}%';

    if (cursorCadPosition != null) {
      text +=
      '   X: ${_formatNumber(cursorCadPosition!.dx)}'
          '   Y: ${_formatNumber(cursorCadPosition!.dy)}';
    }

    return Container(
      padding:
      const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 7,
      ),
      decoration: BoxDecoration(
        color: const Color(0xDD1B1E24),
        borderRadius:
        BorderRadius.circular(20),
        border: Border.all(
          color: Colors.white12,
        ),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white70,
          fontSize: 12,
          fontWeight:
          FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildMeasurementBanner() {
    String text;

    switch (activeTool) {
      case CadTool.distance:
        text =
        'DISTANCE: Select 2 points';
        break;

      case CadTool.area:
        text =
        'AREA: Select 3 or more points';
        break;

      case CadTool.angle:
        text =
        'ANGLE: Select 3 points';
        break;

      case CadTool.select:
        text =
        'SELECT: Tap an entity';
        break;

      case CadTool.line:
        text = 'LINE: Tap start point, then end point';
        break;

      case CadTool.circle:
        text = 'CIRCLE: Tap center, then radius point';
        break;

      case CadTool.polyline:
        text = 'POLYLINE: Tap points; double-tap or Finish to complete';
        break;
    }

    return Center(
      child: Container(
        padding:
        const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 9,
        ),
        decoration: BoxDecoration(
          color: const Color(0xDD1B1E24),
          borderRadius:
          BorderRadius.circular(20),
          border: Border.all(
            color: Colors.white12,
          ),
        ),
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight:
            FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Offset? _point(dynamic value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }

    final x = _number(value['x']);
    final y = _number(value['y']);

    if (x == null || y == null) {
      return null;
    }

    return Offset(x, y);
  }

  double? _number(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }

    return null;
  }

  int? _intValue(dynamic value) {
    if (value is num) {
      return value.toInt();
    }

    return null;
  }

  Color _cadColor(dynamic value) {
    if (value is num) {
      return Color(value.toInt());
    }

    return Colors.white;
  }

  String _formatNumber(double value) {
    if (value.abs() >= 1000) {
      return value.toStringAsFixed(2);
    }

    if (value.abs() >= 1) {
      return value.toStringAsFixed(3);
    }

    return value.toStringAsFixed(4);
  }
}

class _CadPainter extends CustomPainter {
  final Map<String, dynamic> document;

  final double zoom;
  final Offset pan;

  final double lineThickness;

  final bool darkBackground;
  final bool showGrid;
  final bool showCrosshair;
  final bool showCenterMarker;
  final bool showText;
  final bool showObjectColors;

  final Set<int> hiddenLayers;

  final List<Offset> measurementPoints;

  final Offset? cursorScreenPosition;

  _CadPainter({
    required this.document,
    required this.zoom,
    required this.pan,
    required this.lineThickness,
    required this.darkBackground,
    required this.showGrid,
    required this.showCrosshair,
    required this.showCenterMarker,
    required this.showText,
    required this.showObjectColors,
    required this.hiddenLayers,
    required this.measurementPoints,
    required this.cursorScreenPosition,
  });

  @override
  void paint(
      Canvas canvas,
      Size size,
      ) {
    final background =
    darkBackground
        ? const Color(0xFF101216)
        : Colors.white;

    canvas.drawColor(
      background,
      BlendMode.srcOver,
    );

    final scene = document['scene'];

    if (scene is! Map<String, dynamic>) {
      _drawMessage(
        canvas,
        size,
        'CAD scene available nahi hai',
      );
      return;
    }

    if (scene['scene_kind'] != 'two_d') {
      _drawMessage(
        canvas,
        size,
        'Ye CAD file 2D viewer ke liye supported nahi hai.',
      );
      return;
    }

    final sceneData =
    scene['scene'];

    if (sceneData is! Map<String, dynamic>) {
      _drawMessage(
        canvas,
        size,
        '2D CAD scene invalid hai.',
      );
      return;
    }

    final entities =
    sceneData['entities'];

    if (entities is! List ||
        entities.isEmpty) {
      _drawMessage(
        canvas,
        size,
        'CAD mein renderable entities nahi milin.',
      );
      return;
    }

    final bounds =
    sceneData['bounds'];

    if (bounds is! Map<String, dynamic>) {
      _drawMessage(
        canvas,
        size,
        'CAD bounds invalid hain.',
      );
      return;
    }

    final min = bounds['min'];
    final max = bounds['max'];

    if (min is! Map<String, dynamic> ||
        max is! Map<String, dynamic>) {
      _drawMessage(
        canvas,
        size,
        'CAD bounds invalid hain.',
      );
      return;
    }

    final minX =
    _number(min['x']);

    final minY =
    _number(min['y']);

    final maxX =
    _number(max['x']);

    final maxY =
    _number(max['y']);

    if (minX == null ||
        minY == null ||
        maxX == null ||
        maxY == null) {
      _drawMessage(
        canvas,
        size,
        'CAD bounds invalid hain.',
      );
      return;
    }

    final cadBounds =
    Rect.fromLTRB(
      minX,
      minY,
      maxX,
      maxY,
    );

    if (cadBounds.width <= 0 ||
        cadBounds.height <= 0) {
      _drawMessage(
        canvas,
        size,
        'CAD bounds invalid hain.',
      );
      return;
    }

    final scaleX =
        size.width /
            cadBounds.width;

    final scaleY =
        size.height /
            cadBounds.height;

    final fitScale =
        math.min(
          scaleX,
          scaleY,
        ) *
            0.90;

    final finalScale =
        fitScale * zoom;

    final screenCenter =
    Offset(
      size.width / 2,
      size.height / 2,
    );

    final cadCenter =
    Offset(
      cadBounds.center.dx,
      cadBounds.center.dy,
    );

    if (showGrid) {
      _drawGrid(
        canvas,
        size,
        finalScale,
        screenCenter,
        cadCenter,
      );
    }

    canvas.save();

    canvas.translate(
      screenCenter.dx + pan.dx,
      screenCenter.dy + pan.dy,
    );

    canvas.scale(
      finalScale,
      -finalScale,
    );

    canvas.translate(
      -cadCenter.dx,
      -cadCenter.dy,
    );

    for (final item in entities) {
      if (item is! Map<String, dynamic>) {
        continue;
      }

      final layerId =
      _intValue(item['layer_id']);

      if (layerId != null &&
          hiddenLayers.contains(layerId)) {
        continue;
      }

      _drawEntity(
        canvas,
        item,
        finalScale,
      );
    }

    for (int i = 0;
    i < measurementPoints.length;
    i++) {
      final point =
      measurementPoints[i];

      final paint = Paint()
        ..color = Colors.orange
        ..style =
            PaintingStyle.fill;

      canvas.drawCircle(
        point,
        5 / finalScale,
        paint,
      );

      if (i > 0) {
        final previous =
        measurementPoints[i - 1];

        final linePaint = Paint()
          ..color = Colors.orange
          ..style =
              PaintingStyle.stroke
          ..strokeWidth =
              2 / finalScale;

        canvas.drawLine(
          previous,
          point,
          linePaint,
        );
      }
    }

    if (measurementPoints.length >= 3) {
      final areaPaint = Paint()
        ..color = Colors.orange
            .withOpacity(0.08)
        ..style =
            PaintingStyle.fill;

      final path = Path();

      path.moveTo(
        measurementPoints.first.dx,
        measurementPoints.first.dy,
      );

      for (final point
      in measurementPoints.skip(1)) {
        path.lineTo(
          point.dx,
          point.dy,
        );
      }

      path.close();

      canvas.drawPath(
        path,
        areaPaint,
      );
    }

    canvas.restore();

    if (showCenterMarker) {
      _drawCenterMarker(
        canvas,
        screenCenter,
      );
    }

    if (showCrosshair &&
        cursorScreenPosition != null) {
      _drawCrosshair(
        canvas,
        size,
        cursorScreenPosition!,
      );
    }
  }

  void _drawEntity(
      Canvas canvas,
      Map<String, dynamic> entity,
      double finalScale,
      ) {
    final geometry =
    entity['geometry'];

    if (geometry
    is! Map<String, dynamic>) {
      return;
    }

    final kind =
    geometry['kind'];

    Color color;

    if (showObjectColors) {
      color =
          _cadColor(
            entity['color_argb'],
          );
    } else {
      color = darkBackground
          ? Colors.white
          : Colors.black;
    }

    if (kind == 'text' &&
        !showText) {
      return;
    }

    final paint = Paint()
      ..color = color
      ..style =
          PaintingStyle.stroke
      ..strokeWidth =
          lineThickness /
              finalScale
      ..isAntiAlias = true
      ..strokeCap =
          StrokeCap.round
      ..strokeJoin =
          StrokeJoin.round;

    switch (kind) {
      case 'point':
        _drawPoint(
          canvas,
          geometry,
          paint,
          finalScale,
        );
        break;

      case 'line':
        _drawLine(
          canvas,
          geometry,
          paint,
        );
        break;

      case 'polyline':
        _drawPolyline(
          canvas,
          geometry,
          paint,
        );
        break;

      case 'circle':
        _drawCircle(
          canvas,
          geometry,
          paint,
        );
        break;

      case 'arc':
        _drawArc(
          canvas,
          geometry,
          paint,
        );
        break;

      case 'text':
        _drawText(
          canvas,
          geometry,
          color,
        );
        break;
    }
  }

  void _drawPoint(
      Canvas canvas,
      Map<String, dynamic> geometry,
      Paint paint,
      double finalScale,
      ) {
    final position =
    _point(
      geometry['position'],
    );

    if (position == null) {
      return;
    }

    canvas.drawCircle(
      position,
      4 / finalScale,
      paint,
    );
  }

  void _drawLine(
      Canvas canvas,
      Map<String, dynamic> geometry,
      Paint paint,
      ) {
    final start =
    _point(geometry['start']);

    final end =
    _point(geometry['end']);

    if (start == null ||
        end == null) {
      return;
    }

    canvas.drawLine(
      start,
      end,
      paint,
    );
  }

  void _drawPolyline(
      Canvas canvas,
      Map<String, dynamic> geometry,
      Paint paint,
      ) {
    final pointsData =
    geometry['points'];

    if (pointsData is! List ||
        pointsData.length < 2) {
      return;
    }

    final path = Path();

    bool first = true;

    for (final item
    in pointsData) {
      final point =
      _point(item);

      if (point == null) {
        continue;
      }

      if (first) {
        path.moveTo(
          point.dx,
          point.dy,
        );

        first = false;
      } else {
        path.lineTo(
          point.dx,
          point.dy,
        );
      }
    }

    if (geometry['closed'] ==
        true) {
      path.close();
    }

    canvas.drawPath(
      path,
      paint,
    );
  }

  void _drawCircle(
      Canvas canvas,
      Map<String, dynamic> geometry,
      Paint paint,
      ) {
    final center =
    _point(
      geometry['center'],
    );

    final radius =
    _number(
      geometry['radius'],
    );

    if (center == null ||
        radius == null ||
        radius <= 0) {
      return;
    }

    canvas.drawCircle(
      center,
      radius,
      paint,
    );
  }

  void _drawArc(
      Canvas canvas,
      Map<String, dynamic> geometry,
      Paint paint,
      ) {
    final center =
    _point(
      geometry['center'],
    );

    final radius =
    _number(
      geometry['radius'],
    );

    final startAngle =
    _number(
      geometry['start_angle'],
    );

    final endAngle =
    _number(
      geometry['end_angle'],
    );

    if (center == null ||
        radius == null ||
        startAngle == null ||
        endAngle == null ||
        radius <= 0) {
      return;
    }

    final rect =
    Rect.fromCircle(
      center: center,
      radius: radius,
    );

    var sweep =
        endAngle - startAngle;

    if (sweep.abs() >
        math.pi * 2) {
      sweep =
          sweep.sign *
              math.pi *
              2;
    }

    canvas.drawArc(
      rect,
      startAngle,
      sweep,
      false,
      paint,
    );
  }

  void _drawText(
      Canvas canvas,
      Map<String, dynamic> geometry,
      Color color,
      ) {
    final origin =
    _point(
      geometry['origin'],
    );

    final value =
    geometry['value'];

    if (origin == null ||
        value is! String ||
        value.isEmpty) {
      return;
    }

    final height =
        _number(
          geometry['height'],
        ) ??
            1.0;

    final rotation =
        _number(
          geometry['rotation'],
        ) ??
            0.0;

    final textPainter =
    TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          color: color,
          fontSize: height,
        ),
      ),
      textDirection:
      TextDirection.ltr,
    );

    textPainter.layout();

    canvas.save();

    canvas.translate(
      origin.dx,
      origin.dy,
    );

    canvas.rotate(
      rotation,
    );

    textPainter.paint(
      canvas,
      Offset.zero,
    );

    canvas.restore();
  }

  void _drawGrid(
      Canvas canvas,
      Size size,
      double finalScale,
      Offset screenCenter,
      Offset cadCenter,
      ) {
    if (finalScale <= 0) {
      return;
    }

    final gridPaint =
    Paint()
      ..color = darkBackground
          ? Colors.white10
          : Colors.black12
      ..strokeWidth = 1;

    const gridSize = 10.0;

    final worldWidth =
        size.width /
            finalScale;

    final worldHeight =
        size.height /
            finalScale;

    final left =
        cadCenter.dx -
            worldWidth / 2 -
            pan.dx / finalScale;

    final right =
        cadCenter.dx +
            worldWidth / 2 -
            pan.dx / finalScale;

    final bottom =
        cadCenter.dy -
            worldHeight / 2 +
            pan.dy / finalScale;

    final top =
        cadCenter.dy +
            worldHeight / 2 +
            pan.dy / finalScale;

    final startX =
        (left / gridSize).floor() *
            gridSize;

    final startY =
        (bottom / gridSize).floor() *
            gridSize;

    for (
    double x = startX;
    x <= right;
    x += gridSize
    ) {
      final screenX =
          screenCenter.dx +
              pan.dx +
              (x - cadCenter.dx) *
                  finalScale;

      canvas.drawLine(
        Offset(
          screenX,
          0,
        ),
        Offset(
          screenX,
          size.height,
        ),
        gridPaint,
      );
    }

    for (
    double y = startY;
    y <= top;
    y += gridSize
    ) {
      final screenY =
          screenCenter.dy +
              pan.dy -
              (y - cadCenter.dy) *
                  finalScale;

      canvas.drawLine(
        Offset(
          0,
          screenY,
        ),
        Offset(
          size.width,
          screenY,
        ),
        gridPaint,
      );
    }
  }

  void _drawCrosshair(
      Canvas canvas,
      Size size,
      Offset position,
      ) {
    final paint = Paint()
      ..color = darkBackground
          ? Colors.white38
          : Colors.black38
      ..strokeWidth = 1;

    canvas.drawLine(
      Offset(
        0,
        position.dy,
      ),
      Offset(
        size.width,
        position.dy,
      ),
      paint,
    );

    canvas.drawLine(
      Offset(
        position.dx,
        0,
      ),
      Offset(
        position.dx,
        size.height,
      ),
      paint,
    );
  }

  void _drawCenterMarker(
      Canvas canvas,
      Offset center,
      ) {
    final paint = Paint()
      ..color = Colors.redAccent
      ..strokeWidth = 1.5;

    const length = 10.0;

    canvas.drawLine(
      Offset(
        center.dx - length,
        center.dy,
      ),
      Offset(
        center.dx + length,
        center.dy,
      ),
      paint,
    );

    canvas.drawLine(
      Offset(
        center.dx,
        center.dy - length,
      ),
      Offset(
        center.dx,
        center.dy + length,
      ),
      paint,
    );
  }

  Offset? _point(dynamic value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }

    final x =
    _number(value['x']);

    final y =
    _number(value['y']);

    if (x == null ||
        y == null) {
      return null;
    }

    return Offset(
      x,
      y,
    );
  }

  double? _number(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }

    return null;
  }

  int? _intValue(dynamic value) {
    if (value is num) {
      return value.toInt();
    }

    return null;
  }

  Color _cadColor(dynamic value) {
    if (value is num) {
      return Color(
        value.toInt(),
      );
    }

    return Colors.white;
  }

  void _drawMessage(
      Canvas canvas,
      Size size,
      String message,
      ) {
    final painter =
    TextPainter(
      text: TextSpan(
        text: message,
        style: TextStyle(
          color: darkBackground
              ? Colors.white70
              : Colors.black87,
          fontSize: 16,
        ),
      ),
      textDirection:
      TextDirection.ltr,
      textAlign:
      TextAlign.center,
    );

    painter.layout(
      maxWidth:
      size.width - 40,
    );

    painter.paint(
      canvas,
      Offset(
        (size.width -
            painter.width) /
            2,
        (size.height -
            painter.height) /
            2,
      ),
    );
  }

  @override
  bool shouldRepaint(
      covariant _CadPainter oldDelegate,
      ) {
    return oldDelegate.document !=
        document ||
        oldDelegate.zoom != zoom ||
        oldDelegate.pan != pan ||
        oldDelegate.lineThickness !=
            lineThickness ||
        oldDelegate.darkBackground !=
            darkBackground ||
        oldDelegate.showGrid !=
            showGrid ||
        oldDelegate.showCrosshair !=
            showCrosshair ||
        oldDelegate.showCenterMarker !=
            showCenterMarker ||
        oldDelegate.showText !=
            showText ||
        oldDelegate.showObjectColors !=
            showObjectColors ||
        oldDelegate.hiddenLayers !=
            hiddenLayers ||
        oldDelegate.measurementPoints !=
            measurementPoints ||
        oldDelegate.cursorScreenPosition !=
            cursorScreenPosition;
  }
}
