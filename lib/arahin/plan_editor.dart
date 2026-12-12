import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'building_footprint.dart';
import 'campus.dart';
import 'catalog.dart';
import 'plan_ai_standardizer.dart';
import 'plan_alignment.dart';
import 'plan_architectural_renderer.dart';
import 'plan_drafts.dart';
import 'plan_symbols.dart';
import 'plan_templates.dart';

enum _EditorMode { select, edit, add }

enum _DockTab { symbols, edit, recommend, background }

class PlanDraftBundle {
  const PlanDraftBundle({
    required this.floorNumber,
    required this.name,
    required this.document,
  });

  final int floorNumber;
  final String name;
  final Json document;
}

class PlanEditor extends StatefulWidget {
  const PlanEditor({
    super.key,
    required this.client,
    required this.pin,
    this.row,
    this.draftMode = false,
    this.canPublish = true,
    this.onDraftSaved,
    this.initialFootprint,
    this.openRecommendOnStart = false,
    this.aiStandardizer,
    this.footprintService,
  });

  final SupabaseClient? client;
  final BuildingPin pin;
  final Json? row;
  final VoidCallback? onDraftSaved;

  /// When true (during initial building claim), returns a [PlanDraftBundle]
  /// instead of writing directly to `public.indoor_plans`.
  final bool draftMode;

  /// When false (manager claim not yet approved or offline), saves to
  /// [PlanLocalDraftStore] and lets the user keep working safely in draft mode.
  final bool canPublish;
  final BuildingFootprint? initialFootprint;
  final bool openRecommendOnStart;
  final PlanAiStandardizer? aiStandardizer;
  final BuildingFootprintService? footprintService;

  @override
  State<PlanEditor> createState() => _PlanEditorState();
}

class _PlanEditorState extends State<PlanEditor> {
  late final Json doc = (widget.row?['document'] as Json?) ?? {};
  late List<Map<String, dynamic>> elements = [
    for (final e in doc['elements'] ?? []) Map<String, dynamic>.from(e),
  ];
  late List<CorridorSegment> corridors = CorridorSegment.parseList(
    doc['corridors'],
  );
  final List<List<Map<String, dynamic>>> _undoStack = [];
  final List<List<Map<String, dynamic>>> _redoStack = [];

  late final TextEditingController name = TextEditingController(
    text:
        (widget.row?['name'] as String?) ??
        '${widget.pin.name} · Lantai ${widget.row?['floor_number'] ?? 1}',
  );
  late final TextEditingController floor = TextEditingController(
    text: (widget.row?['floor_number'] ?? 1).toString(),
  );
  final TextEditingController symbolSearch = TextEditingController();

  late Uint8List? base = doc['base'] == null ? null : base64Decode(doc['base']);
  late Json? alignment = doc['alignment'] as Json?;
  BuildingFootprint? footprint;
  String? _newTemplate;
  bool loadingFootprint = true;

  final capture = GlobalKey();
  final surface = GlobalKey();

  /// Stable element-ID multi-selection set (supports single & batch actions).
  final Set<String> selectedIds = <String>{};
  _EditorMode mode = _EditorMode.select;
  late _DockTab dockTab = widget.openRecommendOnStart
      ? _DockTab.recommend
      : _DockTab.symbols;
  String? templateCategoryFilter;
  SymbolCategory activeCategory = SymbolCategory.wall;
  String tool = 'wall';
  String query = '';
  bool showGrid = true, snapGrid = true, showPins = true;
  double baseOpacity = 0.45;
  bool busy = false, rendering = false, hidePins = false, _closing = false;
  bool publishFailed = false;
  String? message;

  // Marquee multi-select rectangle in canvas local coordinates
  Offset? _marqueeStart;
  Offset? _marqueeCurrent;

  PlanAiStandardizer get standardizer =>
      widget.aiStandardizer ?? PlanAiStandardizer(client: widget.client);

  BuildingFootprintService get _fpService =>
      widget.footprintService ?? BuildingFootprintService();

  bool get _hasExistingCloudRow =>
      widget.row != null &&
      widget.row!['revision'] != null &&
      widget.row!['local_draft'] != true &&
      widget.row!['from_implemented'] != true;

  @override
  void initState() {
    super.initState();
    footprint =
        BuildingFootprint.fromDocumentMeta(doc) ??
        widget.initialFootprint ??
        (widget.pin.footprintJson == null
            ? null
            : BuildingFootprint.fromDocumentMeta({
                'alignment': widget.pin.footprintJson,
              }));
    if (footprint != null) {
      alignment ??= footprint!.toAlignmentJson();
      loadingFootprint = false;
    } else {
      _loadBuildingFootprint();
    }
  }

  Future<void> _loadBuildingFootprint() async {
    try {
      final resolved = await _fpService.resolve(
        buildingId: widget.pin.id,
        center: widget.pin.center,
        buildingName: widget.pin.name,
      );
      if (!mounted) return;
      setState(() {
        // Keep saved footprint if row already has verified alignment; otherwise adopt OSM footprint.
        footprint ??= resolved;
        alignment ??= resolved.toAlignmentJson();
        loadingFootprint = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          footprint ??= BuildingFootprint.fallback(
            widget.pin.center,
            buildingName: widget.pin.name,
          );
          alignment ??= footprint!.toAlignmentJson();
          loadingFootprint = false;
        });
      }
    }
  }

  @override
  void dispose() {
    name.dispose();
    floor.dispose();
    symbolSearch.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _snapshot() => [
    for (final e in elements) Map<String, dynamic>.from(e),
  ];

  void _recordUndo() {
    _undoStack.add(_snapshot());
    if (_undoStack.length > 35) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_snapshot());
    setState(() {
      elements = _undoStack.removeLast();
      selectedIds.clear();
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_snapshot());
    setState(() {
      elements = _redoStack.removeLast();
      selectedIds.clear();
    });
  }

  double _snapCoord(double value) => snapGrid
      ? ((value * 40).round() / 40).clamp(0.02, 0.98)
      : value.clamp(0.01, 0.99);

  Map<String, dynamic>? get _singleSelected {
    if (selectedIds.length != 1) return null;
    final id = selectedIds.first;
    for (final e in elements) {
      if (e['id'] == id) return e;
    }
    return null;
  }

  List<Map<String, dynamic>> get _selectedElements => [
    for (final e in elements)
      if (selectedIds.contains(e['id'])) e,
  ];

  void _toggleSelect(String id, {bool additive = false}) {
    setState(() {
      if (additive || mode == _EditorMode.select && selectedIds.length > 1) {
        if (!selectedIds.remove(id)) selectedIds.add(id);
      } else if (selectedIds.length == 1 && selectedIds.contains(id)) {
        // Keep selected for quick editing; user taps empty canvas to clear.
      } else {
        selectedIds
          ..clear()
          ..add(id);
      }
    });
  }

  void _selectAll() {
    setState(() {
      selectedIds
        ..clear()
        ..addAll(elements.map((e) => e['id'] as String));
      mode = _EditorMode.select;
    });
  }

  void _deleteSelected() {
    if (selectedIds.isEmpty) return;
    _recordUndo();
    setState(() {
      elements.removeWhere((e) => selectedIds.contains(e['id']));
      selectedIds.clear();
    });
  }

  void _duplicateSelected() {
    final chosen = _selectedElements;
    if (chosen.isEmpty) return;
    if (elements.length + chosen.length > 250) {
      setState(() => message = 'Maksimal 250 elemen per lantai.');
      return;
    }
    _recordUndo();
    final newIds = <String>{};
    var seq = 0;
    setState(() {
      for (final e in chosen) {
        seq++;
        final newId = '${DateTime.now().microsecondsSinceEpoch}_dup_$seq';
        final copy = Map<String, dynamic>.from(e)
          ..['id'] = newId
          ..['x'] = ((e['x'] as num).toDouble() + 0.04).clamp(0.02, 0.98)
          ..['y'] = ((e['y'] as num).toDouble() + 0.04).clamp(0.02, 0.98);
        elements.add(copy);
        newIds.add(newId);
      }
      selectedIds
        ..clear()
        ..addAll(newIds);
    });
  }

  void _rotateSelected(double deltaDeg) {
    final chosen = _selectedElements;
    if (chosen.isEmpty) return;
    _recordUndo();
    setState(() {
      for (final e in chosen) {
        e['angle'] =
            ((((e['angle'] as num?)?.toDouble() ?? 0.0) + deltaDeg) % 360 +
                360) %
            360;
      }
    });
  }

  void _rotateWholePlan90Cw() {
    if (elements.isEmpty) return;
    _recordUndo();
    setState(() {
      for (final e in elements) {
        final rot = BuildingFootprint.rotateUvCw(
          (e['x'] as num).toDouble(),
          (e['y'] as num).toDouble(),
          90,
        );
        e['x'] = double.parse(rot.u.toStringAsFixed(4));
        e['y'] = double.parse(rot.v.toStringAsFixed(4));
        e['angle'] = (((e['angle'] as num?)?.toDouble() ?? 0.0) + 90) % 360;
      }
      message = 'Seluruh elemen diputar 90° searah jarum jam.';
    });
  }

  void _fitElementsToFootprint() {
    final fp = footprint;
    if (fp == null || elements.isEmpty) return;
    _recordUndo();
    setState(() {
      for (final e in elements) {
        final clamped = fp.clampToFootprint(
          (e['x'] as num).toDouble(),
          (e['y'] as num).toDouble(),
          inset: 0.045,
        );
        e['x'] = double.parse(clamped.u.toStringAsFixed(4));
        e['y'] = double.parse(clamped.v.toStringAsFixed(4));
      }
      alignment = fp.toAlignmentJson();
      message =
          'Elemen dan sudut peta diselaraskan ke siluet gedung (${fp.widthM.round()}m x ${fp.lengthM.round()}m).';
    });
  }

  Future<void> _editMetaDialog() async {
    var draftName = name.text;
    var draftFloor = floor.text;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Info lantai denah'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: draftName,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Nama berkas denah'),
              onChanged: (v) => draftName = v,
            ),
            const SizedBox(height: 8),
            TextFormField(
              initialValue: draftFloor,
              enabled: !_hasExistingCloudRow,
              keyboardType: const TextInputType.numberWithOptions(signed: true),
              decoration: const InputDecoration(
                labelText: 'Nomor lantai (-20 s.d. 300)',
              ),
              onChanged: (v) => draftFloor = v,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(() {
        name.text = draftName.trim();
        if (_hasExistingCloudRow) return;
        final previous = int.tryParse(floor.text.trim());
        final next = int.tryParse(draftFloor.trim());
        floor.text = draftFloor.trim();
        if (_newTemplate != null &&
            footprint != null &&
            previous != null &&
            next != null &&
            previous != next) {
          _updateTemplateNumbers(previous, next);
        }
      });
    }
  }

  // Hanya sesuaikan label bawaan template yang baru dipasang di sesi ini.
  void _updateTemplateNumbers(int previous, int next) {
    GeneratedTemplatePlan generate(int number) =>
        PlanTemplateGenerator.generate(
          templateId: _newTemplate!,
          footprint: footprint!,
          floorNumber: number,
          buildingName: widget.pin.name,
        );
    final before = generate(previous);
    final after = generate(next);
    if (name.text == before.suggestedName) name.text = after.suggestedName;
    final defaults = {for (final e in before.elements) e['id']: e['label']};
    final labels = {for (final e in after.elements) e['id']: e['label']};
    for (final e in elements) {
      final id = e['id'];
      if (e['tool'] == 'pin' &&
          e['label'] == defaults[id] &&
          labels[id] != null) {
        e['label'] = labels[id];
      }
    }
  }

  Future<({String label, String? roomKind, String? description})?> _labelDialog({
    required String kind,
    String initialLabel = '',
    String initialRoomKind = 'classroom',
    String initialDescription = '',
  }) async {
    var text = initialLabel;
    var roomKind = initialRoomKind;
    var description = initialDescription;
    return showDialog<({String label, String? roomKind, String? description})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
            kind == 'pin' ? 'Pin ruangan / checkpoint' : 'Teks pada denah',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  initialValue: initialLabel,
                  maxLength: 60,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: kind == 'pin'
                        ? 'Nama ruang (mis. Kelas 704, Kamar Tidur)'
                        : 'Isi teks label',
                  ),
                  onChanged: (v) => text = v,
                ),
                if (kind == 'pin') ...[
                  const SizedBox(height: 8),
                  TextFormField(
                    initialValue: initialDescription,
                    maxLines: 3,
                    maxLength: 240,
                    decoration: const InputDecoration(
                      labelText: 'Deskripsi ruang (opsional)',
                      hintText: 'Contoh: Ruang co-working space dosen',
                    ),
                    onChanged: (v) => description = v,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Kategori pin ruangan',
                    style: Theme.of(ctx).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final rk in roomKinds)
                        ChoiceChip(
                          avatar: Icon(rk.icon, size: 16, color: rk.color),
                          label: Text(rk.label),
                          selected: roomKind == rk.id,
                          onSelected: (_) =>
                              setDialogState(() => roomKind = rk.id),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                if (text.trim().isNotEmpty) {
                  final cleanDesc = description.trim();
                  Navigator.pop(ctx, (
                    label: text.trim(),
                    roomKind: kind == 'pin' ? roomKind : null,
                    description: kind == 'pin' && cleanDesc.isNotEmpty
                        ? cleanDesc
                        : null,
                  ));
                }
              },
              child: const Text('Gunakan'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> place(String kind, Offset local, Size size) async {
    if (elements.length >= 250) {
      setState(() => message = 'Maksimal 250 elemen per lantai.');
      return;
    }
    tool = kind;
    String label;
    String? roomKind;
    String? description;
    if (kind == 'text' || kind == 'pin') {
      final result = await _labelDialog(kind: kind);
      if (!mounted || result == null) return;
      label = result.label;
      roomKind = result.roomKind;
      description = result.description;
    } else {
      label = planSymbolsById[kind]?.label ?? kind;
    }
    final rawU = _snapCoord(local.dx / size.width);
    final rawV = _snapCoord(local.dy / size.height);
    final pt = footprint != null && footprint!.isNonRectangular
        ? footprint!.clampToFootprint(rawU, rawV, inset: 0.03)
        : (u: rawU, v: rawV);
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    _recordUndo();
    setState(() {
      elements.add({
        'id': id,
        'tool': kind,
        'label': label,
        'x': pt.u,
        'y': pt.v,
        'scale': 1.0,
        'wScale': 1.0,
        'hScale': 1.0,
        'angle': 0.0,
        'roomKind': ?roomKind,
        'description': ?description,
      });
      selectedIds
        ..clear()
        ..add(id);
      mode = _EditorMode.edit;
      message = null;
    });
  }

  Future<Uint8List?> _pickFloorImage() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 84,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    if (await file.length() > 2500000) {
      throw const FormatException('Pilih gambar di bawah 2,5 MB.');
    }
    final bytes = await file.readAsBytes();
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 960,
      allowUpscaling: false,
    );
    try {
      final frame = await codec.getNextFrame();
      frame.image.dispose();
    } finally {
      codec.dispose();
    }
    return bytes;
  }

  /// Crops and rotates an uploaded floor plan photo to match [cropBox] and
  /// [rotationCwDeg] so the background trace aligns 1:1 with generated vectors.
  Future<Uint8List> _rectifyTraceImage(
    Uint8List sourceBytes, {
    PlanCropBox? cropBox,
    int rotationCwDeg = 0,
  }) async {
    if (cropBox == null && rotationCwDeg == 0) return sourceBytes;
    final codec = await ui.instantiateImageCodec(sourceBytes);
    ui.Image? srcImg;
    try {
      final frame = await codec.getNextFrame();
      srcImg = frame.image;
      final sw = srcImg.width.toDouble();
      final sh = srcImg.height.toDouble();
      final srcRect = cropBox == null
          ? Rect.fromLTWH(0, 0, sw, sh)
          : Rect.fromLTRB(
              cropBox.xMin * sw,
              cropBox.yMin * sh,
              cropBox.xMax * sw,
              cropBox.yMax * sh,
            );
      final swap = rotationCwDeg == 90 || rotationCwDeg == 270;
      final outW = (swap ? srcRect.height : srcRect.width).round().clamp(64, 960);
      final outH = (swap ? srcRect.width : srcRect.height).round().clamp(64, 960);

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.translate(outW / 2, outH / 2);
      canvas.rotate(rotationCwDeg * math.pi / 180.0);
      final drawW = swap ? outH.toDouble() : outW.toDouble();
      final drawH = swap ? outW.toDouble() : outH.toDouble();
      canvas.drawImageRect(
        srcImg,
        srcRect,
        Rect.fromCenter(center: Offset.zero, width: drawW, height: drawH),
        Paint()..filterQuality = FilterQuality.high,
      );
      final pic = recorder.endRecording();
      final outImg = await pic.toImage(outW, outH);
      try {
        final bd = await outImg.toByteData(format: ui.ImageByteFormat.png);
        return bd?.buffer.asUint8List() ?? sourceBytes;
      } finally {
        outImg.dispose();
        pic.dispose();
      }
    } catch (_) {
      return sourceBytes;
    } finally {
      srcImg?.dispose();
      codec.dispose();
    }
  }

  Future<void> uploadTraceOnly() async {
    final bytes = await _pickFloorImage();
    if (bytes == null || !mounted) return;
    setState(() {
      base = bytes;
      baseOpacity = 0.65;
      message = 'Gambar dipasang sebagai latar trace. Tarik simbol di atasnya.';
    });
  }

  Future<void> uploadAndStandardizeAi() async {
    final bytes = await _pickFloorImage();
    if (bytes == null || !mounted) return;
    final fp = footprint;
    setState(() {
      base = bytes;
      baseOpacity = 0.28;
      message =
          'AI sedang memotong bingkai, membaca kompas, dan menyelaraskan denah ke gedung...';
    });
    try {
      final result = await standardizer.standardize(
        imageBytes: bytes,
        footprint: fp,
      );
      final rectifiedBase = await _rectifyTraceImage(
        bytes,
        cropBox: result.cropBox,
        rotationCwDeg: result.appliedRotationCwDeg,
      );
      if (!mounted) return;
      _recordUndo();
      setState(() {
        base = rectifiedBase;
        baseOpacity = 0.22;
        _newTemplate = null;
        elements = result.elements;
        if (result.corridors.isNotEmpty) corridors = result.corridors;
        selectedIds.clear();
        if (fp != null) alignment ??= fp.toAlignmentJson();
        if (result.suggestedFloorName != null && name.text.trim().isEmpty) {
          name.text = result.suggestedFloorName!;
        }
        if (result.detectedFloorNumber != null && !_hasExistingCloudRow) {
          floor.text = result.detectedFloorNumber.toString();
        }
        final rotNote = result.appliedRotationCwDeg == 0
            ? ''
            : ' (diputar otomatis ${result.appliedRotationCwDeg}° mengikuti orientasi peta)';
        message =
            'AI selesai menghasilkan ${result.elements.length} elemen sesuai bentuk gedung$rotNote. Silakan periksa atau sesuaikan.';
      });
    } on PlanAiException catch (e) {
      if (mounted) {
        setState(() {
          baseOpacity = 0.58;
          message = e.message;
        });
      }
    }
  }

  Future<void> generateRecommendedPlan({String? templateId}) async {
    final fp =
        footprint ??
        BuildingFootprint.fallback(
          widget.pin.center,
          buildingName: widget.pin.name,
        );
    final floorNum = int.tryParse(floor.text.trim()) ?? 1;
    final chosenTemplate =
        templateId ??
        PlanTemplateGenerator.recommendTemplateId(
          fp,
          category: widget.pin.category,
          floorNumber: floorNum,
        );
    setState(() {
      message =
          'Menyusun denah arsitektur ${widget.pin.name} (${fp.widthM.round()}m x ${fp.lengthM.round()}m)...';
    });
    final result = await standardizer.recommendForFootprint(
      footprint: fp,
      buildingName: widget.pin.name,
      floorNumber: floorNum,
      templateId: chosenTemplate,
    );
    Uint8List? renderedPlate;
    if (result.source == 'template_offline') {
      renderedPlate = await ArchitecturalFloorplateRenderer.render(
        templateId: chosenTemplate,
        footprint: fp,
      );
    }
    if (!mounted) return;
    _recordUndo();
    setState(() {
      if (renderedPlate != null) {
        base = renderedPlate;
        baseOpacity = 1.0;
      }
      _newTemplate = renderedPlate == null ? null : chosenTemplate;
      elements = result.elements;
      if (result.corridors.isNotEmpty) corridors = result.corridors;
      alignment = fp.toAlignmentJson();
      selectedIds.clear();
      if (result.suggestedFloorName != null) {
        name.text = result.suggestedFloorName!;
      }
      message = result.source == 'template_offline'
          ? 'Template arsitektur ${fp.shapeLabel} diterapkan (${result.elements.length} pin ruang). Anda tetap dapat menggeser atau menambah simbol.'
          : 'Rekomendasi AI selesai (${result.elements.length} elemen menyesuaikan bentuk ${fp.shapeLabel}).';
    });
  }

  Future<void> applyTemplateOffline(String templateId) async {
    final fp =
        footprint ??
        BuildingFootprint.fallback(
          widget.pin.center,
          buildingName: widget.pin.name,
        );
    final floorNum = int.tryParse(floor.text.trim()) ?? 1;
    final generated = PlanTemplateGenerator.generate(
      templateId: templateId,
      footprint: fp,
      floorNumber: floorNum,
      buildingName: widget.pin.name,
    );
    final plate = await ArchitecturalFloorplateRenderer.render(
      templateId: templateId,
      footprint: fp,
    );
    if (!mounted) return;
    _recordUndo();
    setState(() {
      base = plate;
      baseOpacity = 1.0;
      _newTemplate = templateId;
      elements = generated.elements;
      corridors = generated.corridors;
      alignment = fp.toAlignmentJson();
      selectedIds.clear();
      name.text = generated.suggestedName;
      message =
          'Template arsitektur dipasang (${fp.widthM.round()}m x ${fp.lengthM.round()}m). Geser pin atau tambah simbol sesuka Anda.';
    });
  }

  Future<Uint8List> render() async {
    RenderRepaintBoundary? boundary;
    for (var attempt = 0; attempt < 6; attempt++) {
      final ctx = capture.currentContext;
      final ro = ctx?.findRenderObject();
      if (ro is RenderRepaintBoundary &&
          ro.hasSize &&
          !ro.size.isEmpty &&
          !ro.debugNeedsPaint) {
        boundary = ro;
        break;
      }
      await WidgetsBinding.instance.endOfFrame;
    }
    boundary ??=
        capture.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null || !boundary.hasSize || boundary.size.isEmpty) {
      if (base != null) return base!;
      throw StateError('Kanvas denah belum selesai dirender.');
    }
    final pixelRatio = (960 / math.max(1.0, boundary.size.width)).clamp(
      1.5,
      4.0,
    );
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
          .asUint8List();
    } finally {
      image.dispose();
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      publishFailed = false;
      message = null;
    });
    try {
      await action();
    } on FormatException catch (e) {
      if (mounted) setState(() => message = e.message);
    } on PostgrestException catch (e) {
      debugPrint(
        'PlanEditor PostgrestException: code=${e.code} message=${e.message} details=${e.details}',
      );
      if (mounted) {
        setState(() {
          publishFailed = true;
          message = switch (e.code) {
            '23505' =>
              'Nomor lantai sudah dipakai. Buka lantai tersebut untuk mengedit.',
            '42501' =>
              'Izin penerbitan server ditolak. Ketuk Simpan draf agar perubahan tidak hilang.',
            '23514' =>
              'Format atau ukuran denah melewati batas server. Ketuk Simpan draf atau perkecil gambar.',
            'PGRST205' =>
              'Tabel denah di server belum siap. Ketuk Simpan draf untuk menyimpan sementara.',
            _ =>
              'Denah belum terbit di server. Ketuk Simpan draf agar perubahan tetap tersimpan.',
          };
        });
      }
    } catch (e) {
      debugPrint('PlanEditor action error: $e');
      if (mounted) {
        setState(
          () => message =
              'Perubahan belum tersimpan. Periksa berkas atau koneksi lalu coba lagi.',
        );
      }
    } finally {
      if (mounted && !_closing) {
        setState(() {
          busy = false;
          rendering = false;
          hidePins = false;
        });
      }
    }
  }

  Json _buildDocumentPayload(Uint8List backgroundPng) {
    final fp = footprint;
    return {
      'elements': elements,
      'base': base == null ? null : base64Encode(base!),
      'preview': base64Encode(backgroundPng),
      'alignment': alignment ?? fp?.toAlignmentJson(),
      if (fp != null) 'widthM': double.parse(fp.widthM.toStringAsFixed(2)),
      if (fp != null) 'lengthM': double.parse(fp.lengthM.toStringAsFixed(2)),
      if (fp != null) 'footprint': fp.toDocumentMeta(),
      if (corridors.isNotEmpty)
        'corridors': [for (final c in corridors) c.toJson()],
    };
  }

  Future<void> saveLocalDraftOnly({bool closeOnSave = false}) async {
    final title = name.text.trim();
    final number = int.tryParse(floor.text.trim());
    if (title.isEmpty || number == null || number < -20 || number > 300) {
      throw const FormatException(
        'Isi nama denah dan nomor lantai antara -20 dan 300.',
      );
    }
    if (title.length > 80) {
      throw const FormatException('Nama denah maksimal 80 karakter.');
    }
    setState(() {
      selectedIds.clear();
      rendering = true;
      hidePins = true;
    });
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    final backgroundPng = await render();
    final document = _buildDocumentPayload(backgroundPng);
    final syncedCloud = await PlanDraftRepository.saveDraft(
      client: widget.client,
      buildingId: widget.pin.id,
      buildingName: widget.pin.name,
      floorNumber: number,
      name: title,
      document: document,
    );
    await PlaceMetadataOverrideStore.finishEditorSave(
      widget.pin.id,
      number,
      widget.row,
    );
    if (!mounted) return;
    widget.onDraftSaved?.call();
    if (closeOnSave) {
      _closing = true;
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      publishFailed = false;
      message = syncedCloud
          ? 'Draf Lantai $number tersimpan di database akun dan siap dipilih saat pengajuan klaim.'
          : 'Draf Lantai $number tersimpan di perangkat dan siap dipilih saat pengajuan klaim.';
    });
  }

  Future<void> preview() async {
    final title = name.text.trim(), number = int.tryParse(floor.text.trim());
    if (title.isEmpty || number == null || number < -20 || number > 300) {
      throw const FormatException(
        'Isi nama denah dan nomor lantai antara -20 dan 300.',
      );
    }
    if (title.length > 80) {
      throw const FormatException('Nama denah maksimal 80 karakter.');
    }
    if (elements.isEmpty && base == null) {
      throw const FormatException(
        'Tambahkan elemen, pilih template, atau unggah gambar denah dahulu.',
      );
    }
    // Capture BOTH the pin-annotated preview PNG and the clean pin-free
    // background PNG while PlanEditor is onscreen & painted, BEFORE pushing
    // _PlanPreviewPage (avoids RenderRepaintBoundary.debugNeedsPaint failures
    // during route pop transitions on real Android devices).
    setState(() {
      selectedIds.clear();
      rendering = true;
      hidePins = false;
    });
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    final png = await render();
    if (!mounted) return;
    setState(() => hidePins = true);
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    final backgroundPng = await render();
    if (!mounted) return;
    setState(() {
      rendering = false;
      hidePins = false;
    });
    final pins = elements.where((e) => e['tool'] == 'pin').toList();

    final previewOutcome = await Navigator.push<({String action, Json? alignment})>(
      context,
      MaterialPageRoute(
        builder: (_) => _PlanPreviewPage(
          title: title,
          buildingId: widget.pin.id,
          buildingName: widget.pin.name,
          buildingCenter: widget.pin.center,
          floorNumber: number,
          png: png,
          elementCount: elements.length,
          pinCount: pins.length,
          footprint: footprint,
          initialAlignment: alignment,
          draftMode: widget.draftMode,
          canPublish: widget.canPublish && widget.client != null,
        ),
      ),
    );
    if (!mounted || previewOutcome == null) return;
    if (previewOutcome.alignment != null) {
      alignment = previewOutcome.alignment;
    }
    final action = previewOutcome.action;

    final document = _buildDocumentPayload(backgroundPng);
    if (utf8.encode(jsonEncode(document)).length > 5900000) {
      throw const FormatException(
        'Denah terlalu besar. Perkecil gambar latar dan ulangi.',
      );
    }

    if (widget.draftMode) {
      await PlanLocalDraftStore.saveDraft(
        buildingId: widget.pin.id,
        floorNumber: number,
        name: title,
        document: document,
        buildingName: widget.pin.name,
      );
      if (mounted) {
        _closing = true;
        Navigator.pop(
          context,
          PlanDraftBundle(
            floorNumber: number,
            name: title,
            document: document,
          ),
        );
      }
      return;
    }

    if (action == 'draft' || !widget.canPublish || widget.client == null) {
      await PlanDraftRepository.saveDraft(
        client: widget.client,
        buildingId: widget.pin.id,
        buildingName: widget.pin.name,
        floorNumber: number,
        name: title,
        document: document,
      );
      await PlaceMetadataOverrideStore.finishEditorSave(
        widget.pin.id,
        number,
        widget.row,
      );
      if (mounted) {
        _closing = true;
        Navigator.pop(context, true);
      }
      return;
    }

    final table = widget.client!.from('indoor_plans');
    final data = {'name': title, 'document': document};
    if (!_hasExistingCloudRow) {
      // Use plain INSERT first so PostgreSQL does not require column-level
      // UPDATE privileges on primary key columns (building_id, floor_number).
      // Fall back to column-scoped UPDATE only if the floor already exists.
      try {
        await table
            .insert({
              ...data,
              'building_id': widget.pin.id,
              'floor_number': number,
            })
            .timeout(const Duration(seconds: 12));
      } on PostgrestException catch (e) {
        if (e.code != '23505') rethrow;
        await table
            .update(data)
            .eq('building_id', widget.pin.id)
            .eq('floor_number', number)
            .timeout(const Duration(seconds: 12));
      }
    } else {
      final updated = await table
          .update(data)
          .eq('building_id', widget.pin.id)
          .eq('floor_number', number)
          .eq('revision', widget.row!['revision'])
          .select('revision')
          .maybeSingle()
          .timeout(const Duration(seconds: 12));
      if (updated == null) {
        throw const FormatException(
          'Versi lantai berubah. Buka kembali lantai sebelum mengedit.',
        );
      }
    }
    await PlaceMetadataOverrideStore.finishEditorSave(
      widget.pin.id,
      number,
      widget.row,
    );
    await PlanDraftRepository.deleteDraft(
      client: widget.client,
      buildingId: widget.pin.id,
      floorNumber: number,
    );
    if (mounted) {
      _closing = true;
      Navigator.pop(context, true);
    }
  }

  String _compactEditorPinLabel(Json e) =>
      compactRoomLabel(e['id'] as String? ?? '', e['label'] as String? ?? '');

  Widget _buildElementWidget(Json e, double width) {
    final scale = (e['scale'] as num?)?.toDouble() ?? 1.0;
    final wScale = (e['wScale'] as num?)?.toDouble() ?? 1.0;
    final hScale = (e['hScale'] as num?)?.toDouble() ?? 1.0;
    final angle = (e['angle'] as num?)?.toDouble() ?? 0.0;
    final isPin = e['tool'] == 'pin';
    final size = width * (isPin ? 0.048 : 0.068) * scale;
    return Transform.rotate(
      angle: angle * math.pi / 180,
      child: FloorSymbolWidget(
        tool: e['tool'] as String,
        baseSize: size,
        label: e['tool'] == 'pin'
            ? _compactEditorPinLabel(e)
            : ((e['label'] as String?) ?? ''),
        roomKind: (e['roomKind'] as String?) ?? 'checkpoint',
        wScale: wScale,
        hScale: hScale,
      ),
    );
  }

  Widget _buildCanvasStage() {
    final p = ArahinPalette.of(context);
    final fp = footprint;
    final aspect = fp?.aspectRatio ?? (4 / 3);
    final single = _singleSelected;

    return Container(
      color: const Color(0xffEFEAE0),
      child: Stack(
        children: [
          // Main interactive canvas centered in stage
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 48, 10, 44),
              child: Center(
                child: AspectRatio(
                  aspectRatio: aspect,
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final size = box.biggest;
                      return DragTarget<String>(
                        onAcceptWithDetails: (d) {
                          final rb =
                              surface.currentContext!.findRenderObject()
                                  as RenderBox;
                          final local = rb.globalToLocal(d.offset);
                          // Offset slightly toward finger center of dragged badge
                          place(d.data, local + const Offset(28, 22), size);
                        },
                        builder: (_, candidate, _) => GestureDetector(
                          key: surface,
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (d) {
                            if (mode == _EditorMode.add) {
                              place(tool, d.localPosition, size);
                            } else {
                              setState(() => selectedIds.clear());
                            }
                          },
                          onPanStart: mode == _EditorMode.select
                              ? (d) => setState(() {
                                  _marqueeStart = d.localPosition;
                                  _marqueeCurrent = d.localPosition;
                                })
                              : null,
                          onPanUpdate: mode == _EditorMode.select
                              ? (d) => setState(() {
                                  _marqueeCurrent = d.localPosition;
                                })
                              : null,
                          onPanEnd: mode == _EditorMode.select
                              ? (_) {
                                  if (_marqueeStart != null &&
                                      _marqueeCurrent != null) {
                                    final rect = Rect.fromPoints(
                                      _marqueeStart!,
                                      _marqueeCurrent!,
                                    );
                                    if (rect.width > 8 || rect.height > 8) {
                                      setState(() {
                                        selectedIds.clear();
                                        for (final e in elements) {
                                          final pt = Offset(
                                            size.width *
                                                (e['x'] as num).toDouble(),
                                            size.height *
                                                (e['y'] as num).toDouble(),
                                          );
                                          if (rect.contains(pt)) {
                                            selectedIds.add(e['id'] as String);
                                          }
                                        }
                                      });
                                    }
                                  }
                                  setState(() {
                                    _marqueeStart = null;
                                    _marqueeCurrent = null;
                                  });
                                }
                              : null,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: candidate.isNotEmpty
                                    ? p.terracotta
                                    : p.border,
                                width: candidate.isNotEmpty ? 2.4 : 1.4,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: RepaintBoundary(
                              key: capture,
                              child: ClipPath(
                                clipper: rendering &&
                                        fp != null &&
                                        fp.isNonRectangular
                                    ? _FootprintPolygonClipper(fp.uvPolygon)
                                    : null,
                                child: ColoredBox(
                                  // Transparent exterior when rendering non-rectangular L/U buildings!
                                  color: rendering &&
                                          fp != null &&
                                          fp.isNonRectangular
                                      ? Colors.transparent
                                      : const Color(0xffF7F6EE),
                                  child: Stack(
                                    clipBehavior: Clip.hardEdge,
                                    children: [
                                      if (fp != null)
                                        Positioned.fill(
                                          child: IgnorePointer(
                                            child: CustomPaint(
                                              painter: _FootprintShellPainter(
                                                uvPolygon: fp.uvPolygon,
                                                isNonRectangular:
                                                    fp.isNonRectangular,
                                                rendering: rendering,
                                              ),
                                            ),
                                          ),
                                        ),
                                      if (showGrid && !rendering)
                                        const Positioned.fill(
                                          child: IgnorePointer(
                                            child: CustomPaint(
                                              painter: _CanvasGridPainter(),
                                            ),
                                          ),
                                        ),
                                      if (base != null)
                                        Positioned.fill(
                                          child: Opacity(
                                            opacity: rendering
                                                ? 1.0
                                                : baseOpacity,
                                            child: Image.memory(
                                              base!,
                                              fit: BoxFit.fill,
                                            ),
                                          ),
                                        ),
                                      for (final e in elements)
                                        if ((!hidePins && showPins) ||
                                            e['tool'] != 'pin')
                                          _buildPositionedElement(
                                            e,
                                            size,
                                            isSingleSelected:
                                                single != null &&
                                                single['id'] == e['id'],
                                          ),
                                      if (_marqueeStart != null &&
                                          _marqueeCurrent != null &&
                                          !rendering)
                                        Positioned.fromRect(
                                          rect: Rect.fromPoints(
                                            _marqueeStart!,
                                            _marqueeCurrent!,
                                          ),
                                          child: IgnorePointer(
                                            child: Container(
                                              decoration: BoxDecoration(
                                                color: p.forest.withValues(
                                                  alpha: 0.14,
                                                ),
                                                border: Border.all(
                                                  color: p.forest,
                                                  width: 1.6,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),

          // Top floating mode & canvas utility bar
          Positioned(
            top: 6,
            left: 10,
            right: 10,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _ModePill(
                    icon: Icons.select_all_rounded,
                    label: 'Pilih',
                    active: mode == _EditorMode.select,
                    onTap: () => setState(() => mode = _EditorMode.select),
                  ),
                  const SizedBox(width: 6),
                  _ModePill(
                    icon: Icons.open_with_rounded,
                    label: 'Edit',
                    active: mode == _EditorMode.edit,
                    onTap: () => setState(() {
                      mode = _EditorMode.edit;
                      dockTab = _DockTab.edit;
                    }),
                  ),
                  const SizedBox(width: 6),
                  _ModePill(
                    icon: Icons.add_box_outlined,
                    label: 'Tambah',
                    active: mode == _EditorMode.add,
                    onTap: () => setState(() {
                      mode = _EditorMode.add;
                      dockTab = _DockTab.symbols;
                    }),
                  ),
                  const SizedBox(width: 6),
                  _ModePill(
                    icon: Icons.dashboard_customize_outlined,
                    label: 'Rekomendasi',
                    active: dockTab == _DockTab.recommend,
                    accent: true,
                    onTap: () => setState(() => dockTab = _DockTab.recommend),
                  ),
                  const SizedBox(width: 8),
                  _MiniToggleChip(
                    label: 'Grid',
                    active: showGrid,
                    onTap: () => setState(() => showGrid = !showGrid),
                  ),
                  const SizedBox(width: 4),
                  _MiniToggleChip(
                    label: 'Snap',
                    active: snapGrid,
                    onTap: () => setState(() => snapGrid = !snapGrid),
                  ),
                  const SizedBox(width: 4),
                  _MiniToggleChip(
                    label: 'Pin',
                    active: showPins,
                    onTap: () => setState(() => showPins = !showPins),
                  ),
                  if (fp != null) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: p.cardSurface.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: p.border),
                      ),
                      child: Text(
                        '${fp.widthM.round()}m×${fp.lengthM.round()}m · ${elements.length}/250',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: p.mutedInk,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // Bottom floating contextual action bar (like EditMap2.png dark pill)
          if (selectedIds.isNotEmpty)
            Positioned(
              left: 10,
              right: 10,
              bottom: 6,
              child: Center(
                child: Material(
                  color: p.ink,
                  elevation: 4,
                  borderRadius: BorderRadius.circular(999),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            selectedIds.length == 1
                                ? (single?['label'] as String? ?? '1 objek')
                                : '${selectedIds.length} objek dipilih',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (single != null &&
                              (single['tool'] == 'pin' ||
                                  single['tool'] == 'text'))
                            _DarkPillBtn(
                              icon: Icons.edit_outlined,
                              tooltip: 'Ubah label',
                              onTap: () async {
                                final next = await _labelDialog(
                                  kind: single['tool'] as String,
                                  initialLabel: single['label'] as String,
                                  initialRoomKind:
                                      (single['roomKind'] as String?) ??
                                      'classroom',
                                  initialDescription:
                                      (single['description'] as String?) ?? '',
                                );
                                if (next != null && mounted) {
                                  _recordUndo();
                                  setState(() {
                                    single['label'] = next.label;
                                    if (next.roomKind != null) {
                                      single['roomKind'] = next.roomKind;
                                    }
                                    if (next.description != null) {
                                      single['description'] = next.description;
                                    } else {
                                      single.remove('description');
                                    }
                                  });
                                }
                              },
                            ),
                          _DarkPillBtn(
                            icon: Icons.copy_rounded,
                            tooltip: 'Duplikat',
                            onTap: _duplicateSelected,
                          ),
                          _DarkPillBtn(
                            icon: Icons.rotate_right_rounded,
                            tooltip: 'Putar 90°',
                            onTap: () => _rotateSelected(90),
                          ),
                          _DarkPillBtn(
                            icon: Icons.delete_outline_rounded,
                            tooltip: 'Hapus terpilih',
                            color: const Color(0xffFF9A76),
                            onTap: _deleteSelected,
                          ),
                          _DarkPillBtn(
                            icon: Icons.close_rounded,
                            tooltip: 'Batal pilih',
                            onTap: () => setState(() => selectedIds.clear()),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            )
          else if (message != null)
            Positioned(
              left: 10,
              right: 10,
              bottom: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: p.cardSurface.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        message!,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    if (publishFailed && !widget.draftMode) ...[
                      const SizedBox(width: 6),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: p.forest,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          minimumSize: const Size(0, 34),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: busy
                            ? null
                            : () => run(
                                () => saveLocalDraftOnly(closeOnSave: true),
                              ),
                        child: const Text('Simpan draf'),
                      ),
                    ],
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: () => setState(() {
                        message = null;
                        publishFailed = false;
                      }),
                      child: Icon(Icons.close_rounded, size: 16, color: p.mutedInk),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPositionedElement(
    Map<String, dynamic> e,
    Size size, {
    required bool isSingleSelected,
  }) {
    final p = ArahinPalette.of(context);
    final id = e['id'] as String;
    final isSelected = selectedIds.contains(id);
    final showHandles = isSingleSelected && !rendering;
    final spec = planSymbolsById[e['tool'] as String];
    final canExtendAxes = spec?.resizableAxes == true;
    final baseDim = size.width * 0.068 * ((e['scale'] as num?)?.toDouble() ?? 1.0);

    return Positioned(
      left: size.width * (e['x'] as num).toDouble(),
      top: size.height * (e['y'] as num).toDouble(),
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            GestureDetector(
              onTap: () => _toggleSelect(
                id,
                additive: mode == _EditorMode.select && selectedIds.isNotEmpty,
              ),
              onPanStart: (_) {
                _recordUndo();
                if (!selectedIds.contains(id)) {
                  setState(() {
                    selectedIds
                      ..clear()
                      ..add(id);
                  });
                }
              },
              onPanUpdate: (d) {
                final targets = selectedIds.contains(id)
                    ? _selectedElements
                    : [e];
                setState(() {
                  for (final item in targets) {
                    item['x'] = ((item['x'] as num).toDouble() +
                            d.delta.dx / size.width)
                        .clamp(0.01, 0.99);
                    item['y'] = ((item['y'] as num).toDouble() +
                            d.delta.dy / size.height)
                        .clamp(0.01, 0.99);
                  }
                });
              },
              onPanEnd: (_) {
                if (!snapGrid) return;
                final targets = selectedIds.contains(id)
                    ? _selectedElements
                    : [e];
                setState(() {
                  for (final item in targets) {
                    item['x'] = _snapCoord((item['x'] as num).toDouble());
                    item['y'] = _snapCoord((item['y'] as num).toDouble());
                  }
                });
              },
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: isSelected && !rendering
                      ? p.terracotta.withValues(alpha: 0.09)
                      : Colors.transparent,
                  border: Border.all(
                    width: isSelected && !rendering ? 2.0 : 0.0,
                    color: isSelected && !rendering
                        ? p.terracotta
                        : Colors.transparent,
                  ),
                ),
                child: Padding(
                  padding: EdgeInsets.all(showHandles ? 6 : 2),
                  child: _buildElementWidget(e, size.width),
                ),
              ),
            ),

            // Generous 48x48dp direct on-canvas EXTEND / RESIZE handles (Item #4)
            if (showHandles && canExtendAxes)
              Positioned(
                right: -24,
                child: _CanvasResizeHandle(
                  tooltip: 'Tarik untuk perpanjang',
                  icon: Icons.open_in_full_rounded,
                  horizontal: true,
                  onDragStart: _recordUndo,
                  onDragDelta: (delta) {
                    final angleRad =
                        ((e['angle'] as num?)?.toDouble() ?? 0.0) *
                        math.pi /
                        180.0;
                    final along =
                        delta.dx * math.cos(angleRad) +
                        delta.dy * math.sin(angleRad);
                    final unit = math.max(
                      12.0,
                      baseDim * (spec?.widthFactor ?? 1.0),
                    );
                    setState(() {
                      final cur = (e['wScale'] as num?)?.toDouble() ?? 1.0;
                      e['wScale'] = (cur + (along * 2.0 / unit)).clamp(0.3, 8.0);
                    });
                  },
                ),
              ),
            if (showHandles && canExtendAxes)
              Positioned(
                bottom: -24,
                child: _CanvasResizeHandle(
                  tooltip: 'Tarik untuk perlebar',
                  icon: Icons.height_rounded,
                  horizontal: false,
                  onDragStart: _recordUndo,
                  onDragDelta: (delta) {
                    final angleRad =
                        ((e['angle'] as num?)?.toDouble() ?? 0.0) *
                        math.pi /
                        180.0;
                    final perp =
                        -delta.dx * math.sin(angleRad) +
                        delta.dy * math.cos(angleRad);
                    final unit = math.max(
                      12.0,
                      baseDim * (spec?.heightFactor ?? 1.0),
                    );
                    setState(() {
                      final cur = (e['hScale'] as num?)?.toDouble() ?? 1.0;
                      e['hScale'] = (cur + (perp * 2.0 / unit)).clamp(0.3, 8.0);
                    });
                  },
                ),
              ),
            if (showHandles)
              Positioned(
                right: -22,
                bottom: -22,
                child: _CanvasResizeHandle(
                  tooltip: 'Ubah skala keseluruhan',
                  icon: Icons.aspect_ratio_rounded,
                  horizontal: true,
                  corner: true,
                  onDragStart: _recordUndo,
                  onDragDelta: (delta) {
                    setState(() {
                      final cur = (e['scale'] as num?)?.toDouble() ?? 1.0;
                      e['scale'] = (cur + (delta.dx + delta.dy) / 140.0).clamp(
                        0.4,
                        4.0,
                      );
                    });
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomDock() {
    final p = ArahinPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.cardSurface,
        border: Border(top: BorderSide(color: p.border, width: 1.2)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 10,
            offset: Offset(0, -2),
          ),
        ],
      ),
      child: Column(
        children: [
          // Clean docked tab bar (EditMap.png Step 2 & EditMap2.png)
          Row(
            children: [
              _DockTabBtn(
                label: 'Simbol',
                icon: Icons.widgets_outlined,
                active: dockTab == _DockTab.symbols,
                onTap: () => setState(() => dockTab = _DockTab.symbols),
              ),
              _DockTabBtn(
                label: selectedIds.isEmpty
                    ? 'Edit'
                    : 'Edit (${selectedIds.length})',
                icon: Icons.tune_rounded,
                active: dockTab == _DockTab.edit,
                onTap: () => setState(() => dockTab = _DockTab.edit),
              ),
              _DockTabBtn(
                label: 'Template AI',
                icon: Icons.dashboard_customize_outlined,
                active: dockTab == _DockTab.recommend,
                onTap: () => setState(() => dockTab = _DockTab.recommend),
              ),
              _DockTabBtn(
                label: 'Latar',
                icon: Icons.image_outlined,
                active: dockTab == _DockTab.background,
                onTap: () => setState(() => dockTab = _DockTab.background),
              ),
            ],
          ),
          Divider(height: 1, color: p.border),
          Expanded(
            child: switch (dockTab) {
              _DockTab.symbols => _buildSymbolsDock(),
              _DockTab.edit => _buildEditDock(),
              _DockTab.recommend => _buildRecommendDock(),
              _DockTab.background => _buildBackgroundDock(),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSymbolsDock() {
    final p = ArahinPalette.of(context);
    final filtered = query.isEmpty
        ? symbolsForCategory(activeCategory)
        : planSymbols
              .where(
                (s) =>
                    s.label.toLowerCase().contains(query) ||
                    s.category.label.toLowerCase().contains(query),
              )
              .toList(growable: false);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: TextField(
                    controller: symbolSearch,
                    onChanged: (v) =>
                        setState(() => query = v.trim().toLowerCase()),
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      hintText: 'Cari simbol (tarik ke kanvas di atas)',
                      hintStyle: const TextStyle(fontSize: 12.5),
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded, size: 16),
                              onPressed: () {
                                symbolSearch.clear();
                                setState(() => query = '');
                              },
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (query.isEmpty)
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final cat in SymbolCategory.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(cat.label, style: const TextStyle(fontSize: 12)),
                      selected: activeCategory == cat,
                      onSelected: (_) => setState(() => activeCategory = cat),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 6),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Text(
                    'Simbol tidak ditemukan.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 94,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 1.04,
                  ),
                  itemCount: filtered.length,
                  itemBuilder: (context, i) {
                    final sym = filtered[i];
                    final isCurrentTool = tool == sym.id;
                    // Instant Draggable (no slow long-press wait!) so dragging any
                    // icon straight up onto the canvas immediately spawns it!
                    return Draggable<String>(
                      data: sym.id,
                      dragAnchorStrategy: pointerDragAnchorStrategy,
                      feedback: Material(
                        color: Colors.transparent,
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: p.terracotta, width: 2),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x33000000),
                                blurRadius: 8,
                                offset: Offset(0, 3),
                              ),
                            ],
                          ),
                          child: FloorSymbolWidget(
                            tool: sym.id,
                            baseSize: 24,
                            label: sym.id == 'pin' ? 'Ruang' : sym.label,
                          ),
                        ),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setState(() {
                          tool = sym.id;
                          mode = _EditorMode.add;
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: isCurrentTool ? p.forestSoft : p.warmPaper,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isCurrentTool ? p.forest : p.border,
                              width: isCurrentTool ? 1.6 : 1,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                height: 32,
                                child: Center(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: FloorSymbolWidget(
                                      tool: sym.id,
                                      baseSize: 22,
                                      label: sym.id == 'pin'
                                          ? 'Pin'
                                          : sym.id == 'text'
                                          ? 'Aa'
                                          : '',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                sym.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: isCurrentTool
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: p.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildEditDock() {
    final p = ArahinPalette.of(context);
    final single = _singleSelected;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 42)),
              onPressed: elements.isEmpty ? null : _selectAll,
              icon: const Icon(Icons.select_all_rounded, size: 18),
              label: const Text('Pilih semua'),
            ),
            if (selectedIds.isNotEmpty) ...[
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 42),
                  backgroundColor: p.terracottaSoft,
                  foregroundColor: p.terracotta,
                ),
                onPressed: _deleteSelected,
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: Text('Hapus (${selectedIds.length})'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 42)),
                onPressed: _duplicateSelected,
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Duplikat'),
              ),
            ],
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 42)),
              onPressed: elements.isEmpty ? null : _rotateWholePlan90Cw,
              icon: const Icon(Icons.rotate_90_degrees_cw_rounded, size: 18),
              label: const Text('Putar denah 90°'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 42)),
              onPressed: elements.isEmpty ? null : _fitElementsToFootprint,
              icon: const Icon(Icons.fit_screen_rounded, size: 18),
              label: const Text('Sesuaikan siluet'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (single == null)
          Text(
            selectedIds.isEmpty
                ? 'Pilih 1 objek untuk mengatur panjang/lebar/rotasi, atau seret kotak di kanvas (mode Pilih) untuk multi-select.'
                : '${selectedIds.length} objek terpilih. Seret salah satu di kanvas untuk menggeser bersama, atau tekan Hapus/Duplikat.',
            style: Theme.of(context).textTheme.bodySmall,
          )
        else ...[
          _SliderRow(
            label: 'Ukuran',
            value: ((single['scale'] as num?)?.toDouble() ?? 1.0).clamp(0.4, 4.0),
            min: 0.4,
            max: 4.0,
            onChanged: (v) => setState(() => single['scale'] = v),
          ),
          if (planSymbolsById[single['tool']]?.resizableAxes == true) ...[
            _SliderRow(
              label: 'Panjang',
              value: ((single['wScale'] as num?)?.toDouble() ?? 1.0).clamp(
                0.3,
                8.0,
              ),
              min: 0.3,
              max: 8.0,
              onChanged: (v) => setState(() => single['wScale'] = v),
            ),
            _SliderRow(
              label: 'Lebar',
              value: ((single['hScale'] as num?)?.toDouble() ?? 1.0).clamp(
                0.3,
                8.0,
              ),
              min: 0.3,
              max: 8.0,
              onChanged: (v) => setState(() => single['hScale'] = v),
            ),
          ],
          _SliderRow(
            label: 'Rotasi',
            value: (((single['angle'] as num?)?.toDouble() ?? 0.0) % 360).clamp(
              0.0,
              360.0,
            ),
            min: 0.0,
            max: 360.0,
            suffix: '°',
            onChanged: (v) => setState(() => single['angle'] = v),
          ),
        ],
      ],
    );
  }

  Widget _buildRecommendDock() {
    final p = ArahinPalette.of(context);
    final fp = footprint;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 44),
                backgroundColor: p.forest,
              ),
              onPressed: busy ? null : () => run(() => generateRecommendedPlan()),
              icon: const Icon(Icons.architecture_rounded, size: 18),
              label: const Text('Rekomendasi AI Sesuai Gedung'),
            ),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 44),
                backgroundColor: p.terracottaSoft,
                foregroundColor: p.terracotta,
              ),
              onPressed: busy ? null : () => run(uploadAndStandardizeAi),
              icon: const Icon(Icons.add_a_photo_outlined, size: 18),
              label: const Text('Upload Foto & Rapikan AI'),
            ),
          ],
        ),
        if (fp != null) ...[
          const SizedBox(height: 8),
          Text(
            'Kotak acuan: ${fp.widthM.round()} m x ${fp.lengthM.round()} m · Sebelum simpan, Anda wajib menentukan arah Utara dan menepatkan posisi denah di peta.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          children: [
            for (final filter in const <(String?, String)>[
              (null, 'Semua'),
              ('house', 'Rumah & Hunian'),
              ('campus', 'Kampus & Kantor'),
            ])
              ChoiceChip(
                label: Text(filter.$2),
                visualDensity: VisualDensity.compact,
                selected: templateCategoryFilter == filter.$1,
                onSelected: (_) =>
                    setState(() => templateCategoryFilter = filter.$1),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Builder(
          builder: (context) {
            final filteredTemplates = templateCategoryFilter == null
                ? floorPlanTemplates
                : floorPlanTemplates
                      .where((t) => t.category == templateCategoryFilter)
                      .toList();
            return SizedBox(
              height: 108,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: filteredTemplates.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, i) {
                  final tpl = filteredTemplates[i];
              return SizedBox(
                width: 210,
                child: Material(
                  color: p.warmPaper,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: p.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => run(() => applyTemplateOffline(tpl.id)),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(tpl.icon, size: 18, color: p.forest),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  tpl.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(color: p.ink),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Expanded(
                            child: Text(
                              tpl.subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Ketuk pakai',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: p.forest,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              InkWell(
                                onTap: busy
                                    ? null
                                    : () => run(
                                        () => generateRecommendedPlan(
                                          templateId: tpl.id,
                                        ),
                                      ),
                                child: Text(
                                  'AI Fit',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: p.terracotta,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
          },
        ),
      ],
    );
  }

  Widget _buildBackgroundDock() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 44)),
              onPressed: busy ? null : () => run(uploadTraceOnly),
              icon: const Icon(Icons.image_outlined, size: 18),
              label: const Text('Unggah latar trace'),
            ),
            if (base != null)
              TextButton.icon(
                onPressed: () => setState(() => base = null),
                icon: const Icon(Icons.layers_clear_outlined, size: 18),
                label: const Text('Hapus latar'),
              ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 44)),
              onPressed: busy ? null : () => run(saveLocalDraftOnly),
              icon: const Icon(Icons.save_outlined, size: 18),
              label: const Text('Simpan draf lokal'),
            ),
          ],
        ),
        if (base != null) ...[
          const SizedBox(height: 8),
          _SliderRow(
            label: 'Opasitas',
            value: baseOpacity,
            min: 0.1,
            max: 1.0,
            onChanged: (v) => setState(() => baseOpacity = v),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _editMetaDialog,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.text.trim().isEmpty
                            ? widget.pin.name
                            : name.text.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        'Lantai ${floor.text.trim().isEmpty ? "?" : floor.text.trim()} · ketuk ubah info',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.edit_outlined, size: 16, color: p.mutedInk),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Urungkan',
            onPressed: _undoStack.isEmpty ? null : _undo,
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            tooltip: 'Ulangi',
            onPressed: _redoStack.isEmpty ? null : _redo,
            icon: const Icon(Icons.redo_rounded),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(64, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: busy ? null : () => run(preview),
              child: const Text('Pratinjau'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: AbsorbPointer(
          absorbing: busy,
          child: Column(
            children: [
              SizedBox(
                height: 3,
                child: (busy || loadingFootprint)
                    ? const LinearProgressIndicator(minHeight: 3)
                    : null,
              ),
              Expanded(
                key: const ValueKey('plan-editor-workspace'),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth > 760) {
                      return Row(
                        children: [
                          SizedBox(width: 340, child: _buildBottomDock()),
                          Expanded(child: _buildCanvasStage()),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        Expanded(flex: 58, child: _buildCanvasStage()),
                        Expanded(flex: 42, child: _buildBottomDock()),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModePill extends StatelessWidget {
  const _ModePill({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.accent = false,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final bg = active
        ? (accent ? p.terracotta : p.forest)
        : p.cardSurface.withValues(alpha: 0.96);
    final fg = active ? Colors.white : (accent ? p.terracotta : p.ink);
    return Material(
      color: bg,
      elevation: active ? 2 : 0.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: active ? bg : p.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniToggleChip extends StatelessWidget {
  const _MiniToggleChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Material(
      color: active ? p.forestSoft : p.cardSurface.withValues(alpha: 0.92),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: active ? p.forest : p.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: active ? p.forest : p.mutedInk,
            ),
          ),
        ),
      ),
    );
  }
}

class _DarkPillBtn extends StatelessWidget {
  const _DarkPillBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.color = Colors.white,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: SizedBox(
        width: 40,
        height: 40,
        child: Icon(icon, size: 19, color: color),
      ),
    ),
  );
}

class _DockTabBtn extends StatelessWidget {
  const _DockTabBtn({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 46,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: active ? p.forest : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: active ? p.forest : p.mutedInk),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                    color: active ? p.forest : p.mutedInk,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Wide >= 48x48dp touch-target on-canvas resize / extend handle.
class _CanvasResizeHandle extends StatelessWidget {
  const _CanvasResizeHandle({
    required this.tooltip,
    required this.icon,
    required this.horizontal,
    required this.onDragStart,
    required this.onDragDelta,
    this.corner = false,
  });

  final String tooltip;
  final IconData icon;
  final bool horizontal;
  final bool corner;
  final VoidCallback onDragStart;
  final ValueChanged<Offset> onDragDelta;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => onDragStart(),
        onPanUpdate: (d) => onDragDelta(d.delta),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: corner ? 26 : (horizontal ? 24 : 32),
              height: corner ? 26 : (horizontal ? 32 : 24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(corner ? 999 : 8),
                border: Border.all(color: p.terracotta, width: 2.2),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 4,
                    offset: Offset(0, 1.5),
                  ),
                ],
              ),
              child: Icon(icon, size: 14, color: p.terracotta),
            ),
          ),
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.suffix = 'x',
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final String suffix;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 62,
        child: Text(label, style: Theme.of(context).textTheme.bodySmall),
      ),
      Expanded(
        child: Slider(min: min, max: max, value: value, onChanged: onChanged),
      ),
      SizedBox(
        width: 44,
        child: Text(
          suffix == '°'
              ? '${value.round()}°'
              : '${value.toStringAsFixed(1)}$suffix',
          textAlign: TextAlign.end,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ],
  );
}

class _FootprintPolygonClipper extends CustomClipper<Path> {
  const _FootprintPolygonClipper(this.uvPolygon);
  final List<UvPoint> uvPolygon;

  @override
  Path getClip(Size size) {
    final path = Path();
    if (uvPolygon.length < 3) {
      return path..addRect(Offset.zero & size);
    }
    path.moveTo(uvPolygon.first.u * size.width, uvPolygon.first.v * size.height);
    for (var i = 1; i < uvPolygon.length; i++) {
      path.lineTo(uvPolygon[i].u * size.width, uvPolygon[i].v * size.height);
    }
    return path..close();
  }

  @override
  bool shouldReclip(_FootprintPolygonClipper old) => old.uvPolygon != uvPolygon;
}

class _FootprintShellPainter extends CustomPainter {
  const _FootprintShellPainter({
    required this.uvPolygon,
    required this.isNonRectangular,
    required this.rendering,
  });

  final List<UvPoint> uvPolygon;
  final bool isNonRectangular;
  final bool rendering;

  @override
  void paint(Canvas canvas, Size size) {
    if (uvPolygon.length < 3) return;
    final path = Path()
      ..moveTo(uvPolygon.first.u * size.width, uvPolygon.first.v * size.height);
    for (var i = 1; i < uvPolygon.length; i++) {
      path.lineTo(uvPolygon[i].u * size.width, uvPolygon[i].v * size.height);
    }
    path.close();

    if (isNonRectangular && !rendering) {
      // Shade exterior outside the L/U/T footprint while editing
      final outside = Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        path,
      );
      canvas.drawPath(outside, Paint()..color = const Color(0x28AE3E15));
    }

    canvas.drawPath(path, Paint()..color = const Color(0xffF7F6EE));
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xff536D60)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.0
        ..strokeJoin = StrokeJoin.miter,
    );
  }

  @override
  bool shouldRepaint(_FootprintShellPainter old) =>
      old.uvPolygon != uvPolygon || old.rendering != rendering;
}

class _CanvasGridPainter extends CustomPainter {
  const _CanvasGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final minor = Paint()
      ..color = const Color(0xFFE5DFD5)
      ..strokeWidth = 0.8;
    final major = Paint()
      ..color = const Color(0xFFD2C9BA)
      ..strokeWidth = 1.1;
    const cols = 20;
    const rows = 20;
    for (var i = 1; i < cols; i++) {
      final x = size.width * i / cols;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        i % 5 == 0 ? major : minor,
      );
    }
    for (var j = 1; j < rows; j++) {
      final y = size.height * j / rows;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        j % 5 == 0 ? major : minor,
      );
    }
  }

  @override
  bool shouldRepaint(_CanvasGridPainter oldDelegate) => false;
}

/// Dedicated StatefulWidget for floor plan preview so [TextEditingController]
/// is safely owned and disposed in its own [State.dispose] lifecycle (never
/// racing with [Navigator.pop] transitions).
class _PlanPreviewPage extends StatefulWidget {
  const _PlanPreviewPage({
    required this.title,
    required this.buildingId,
    required this.buildingName,
    required this.buildingCenter,
    required this.floorNumber,
    required this.png,
    required this.elementCount,
    required this.pinCount,
    required this.footprint,
    required this.initialAlignment,
    required this.draftMode,
    required this.canPublish,
  });

  final String title;
  final String buildingId;
  final String buildingName;
  final dynamic buildingCenter;
  final int floorNumber;
  final Uint8List png;
  final int elementCount;
  final int pinCount;
  final BuildingFootprint? footprint;
  final Json? initialAlignment;
  final bool draftMode;
  final bool canPublish;

  @override
  State<_PlanPreviewPage> createState() => _PlanPreviewPageState();
}

class _PlanPreviewPageState extends State<_PlanPreviewPage> {
  late final TextEditingController _fileNameController = TextEditingController(
    text: widget.title,
  );
  bool _openingAlignment = false;

  @override
  void dispose() {
    _fileNameController.dispose();
    super.dispose();
  }

  Future<void> _alignAndFinish(String action) async {
    if (_openingAlignment) return;
    setState(() => _openingAlignment = true);
    try {
      final next = await Navigator.push<Json>(
        context,
        MaterialPageRoute(
          builder: (_) => PlanAlignmentPage(
            center: widget.buildingCenter,
            preview: widget.png,
            initial: widget.initialAlignment,
            footprint: widget.footprint,
            buildingId: widget.buildingId,
            buildingName: widget.buildingName,
          ),
        ),
      );
      if (!mounted || next == null) return;
      // Wait for the popped PlanAlignmentPage route frame to settle cleanly
      // before popping this preview route to avoid teardown races.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      Navigator.pop(context, (action: action, alignment: next));
    } finally {
      if (mounted) setState(() => _openingAlignment = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final fp = widget.footprint;
    final hasConfirmedDir =
        widget.initialAlignment?['orientationConfirmed'] == true;

    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(title: const Text('Pratinjau denah')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.headlineMedium),
            Text(
              '${widget.buildingName} · Lantai ${widget.floorNumber}${fp != null ? " · ${fp.widthM.round()}m x ${fp.lengthM.round()}m" : ""}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xffEFEAE0),
                  border: Border.all(color: p.border),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: AspectRatio(
                  aspectRatio: fp?.aspectRatio ?? (4 / 3),
                  child: Image.memory(widget.png, fit: BoxFit.contain),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ArahinStatusPill(
                  label: '${widget.elementCount} elemen',
                  background: p.forestSoft,
                  foreground: p.forest,
                  icon: Icons.layers_outlined,
                ),
                ArahinStatusPill(
                  label: '${widget.pinCount} pin ruangan',
                  background: p.terracottaSoft,
                  foreground: p.terracotta,
                  icon: Icons.location_on_rounded,
                ),
                if (fp != null)
                  ArahinStatusPill(
                    label: fp.shapeLabel,
                    background: p.gpsBlueSoft,
                    foreground: p.gpsBlue,
                    icon: Icons.pentagon_outlined,
                  ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.layers_rounded),
              label: Text(
                widget.draftMode
                    ? 'Pasang ke peta & lampirkan ke klaim'
                    : widget.canPublish
                    ? 'Pasang ke peta & terbitkan'
                    : 'Pasang ke peta & simpan denah',
              ),
              onPressed: _openingAlignment
                  ? null
                  : () => _alignAndFinish(
                      widget.canPublish || widget.draftMode
                          ? 'publish'
                          : 'draft',
                    ),
            ),
            const SizedBox(height: 8),
            Text(
              widget.canPublish && !widget.draftMode
                  ? 'Tentukan arah Utara dan posisi denah di peta sebelum menerbitkan ke pengunjung, atau simpan sebagai draf terlebih dahulu.'
                  : 'Denah akan tersimpan di draf akun Anda sehingga langsung muncul di peta dan siap dipilih saat mengajukan klaim bangunan (tidak perlu unduh atau unggah ulang PNG).',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (!widget.draftMode && widget.canPublish) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                icon: const Icon(Icons.save_outlined),
                label: Text(
                  hasConfirmedDir
                      ? 'Simpan draf tanpa ubah arah peta'
                      : 'Pasang ke peta & simpan sebagai draf',
                ),
                onPressed: _openingAlignment
                    ? null
                    : () => hasConfirmedDir
                        ? Navigator.pop(context, (
                            action: 'draft',
                            alignment: widget.initialAlignment,
                          ))
                        : _alignAndFinish('draft'),
              ),
            ] else if (!widget.draftMode && hasConfirmedDir) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                icon: const Icon(Icons.save_outlined),
                label: const Text('Simpan draf tanpa ubah arah peta'),
                onPressed: _openingAlignment
                    ? null
                    : () => Navigator.pop(context, (
                        action: 'draft',
                        alignment: widget.initialAlignment,
                      )),
              ),
            ],
            const SizedBox(height: 16),
            ArahinSectionCard(
              children: [
                ExpansionTile(
                  leading: Icon(Icons.download_outlined, color: p.mutedInk),
                  title: Text(
                    'Ekspor gambar PNG ke perangkat (opsional)',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  children: [
                    TextField(
                      controller: _fileNameController,
                      decoration: const InputDecoration(
                        labelText: 'Nama berkas ekspor PNG',
                        suffixText: '.png',
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.download_rounded),
                      label: const Text('Unduh berkas PNG'),
                      onPressed: () async {
                        final exportName =
                            _fileNameController.text.trim().isEmpty
                            ? widget.title
                            : _fileNameController.text.trim();
                        try {
                          final ok = await const MethodChannel(
                            'id.arahin.campus/export',
                          ).invokeMethod<bool>('savePng', {
                            'name': exportName.endsWith('.png')
                                ? exportName
                                : '$exportName.png',
                            'bytes': widget.png,
                          });
                          if (context.mounted && ok == true) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Berkas PNG tersimpan'),
                              ),
                            );
                          }
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('PNG gagal disimpan'),
                              ),
                            );
                          }
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
