import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'campus.dart';
import 'catalog.dart';
import 'plan_ai_standardizer.dart';
import 'plan_alignment.dart';
import 'plan_symbols.dart';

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
    this.aiStandardizer,
  });

  final SupabaseClient client;
  final BuildingPin pin;
  final Json? row;

  /// When true (during initial building claim), returns a [PlanDraftBundle]
  /// instead of writing directly to `public.indoor_plans`.
  final bool draftMode;
  final PlanAiStandardizer? aiStandardizer;

  @override
  State<PlanEditor> createState() => _PlanEditorState();
}

class _PlanEditorState extends State<PlanEditor> {
  late final Json doc = widget.row?['document'] ?? {};
  late List<Map<String, dynamic>> elements = [
    for (final e in doc['elements'] ?? []) Map<String, dynamic>.from(e),
  ];
  final List<List<Map<String, dynamic>>> _undoStack = [];
  final List<List<Map<String, dynamic>>> _redoStack = [];

  late final name = TextEditingController(text: widget.row?['name'] ?? '');
  late final floor = TextEditingController(
    text: widget.row?['floor_number']?.toString() ?? '',
  );
  final symbolSearch = TextEditingController();

  late Uint8List? base = doc['base'] == null ? null : base64Decode(doc['base']);
  late Json? alignment = doc['alignment'];
  final capture = GlobalKey(), surface = GlobalKey();

  int? selected;
  SymbolCategory activeCategory = SymbolCategory.wall;
  String tool = 'wall';
  String query = '';
  bool showGrid = true, snapGrid = true;
  double baseOpacity = 0.45;
  bool busy = false, rendering = false, hidePins = false;
  String? message;

  PlanAiStandardizer get standardizer =>
      widget.aiStandardizer ?? PlanAiStandardizer(client: widget.client);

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
    if (_undoStack.length > 30) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_snapshot());
    setState(() {
      elements = _undoStack.removeLast();
      selected = null;
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_snapshot());
    setState(() {
      elements = _redoStack.removeLast();
      selected = null;
    });
  }

  double _snapCoord(double value) =>
      snapGrid ? ((value * 40).round() / 40).clamp(0.02, 0.98) : value.clamp(0.01, 0.99);

  Future<({String label, String? roomKind})?> _labelDialog({
    required String kind,
    String initialLabel = '',
    String initialRoomKind = 'classroom',
  }) async {
    var text = initialLabel;
    var roomKind = initialRoomKind;
    return showDialog<({String label, String? roomKind})>(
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
                        ? 'Nama ruang (mis. Kelas 704, Lift Timur)'
                        : 'Isi teks label',
                  ),
                  onChanged: (v) => text = v,
                ),
                if (kind == 'pin') ...[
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
                  Navigator.pop(ctx, (
                    label: text.trim(),
                    roomKind: kind == 'pin' ? roomKind : null,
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
    if (kind == 'text' || kind == 'pin') {
      final result = await _labelDialog(kind: kind);
      if (!mounted || result == null) return;
      label = result.label;
      roomKind = result.roomKind;
    } else {
      label = planSymbolsById[kind]?.label ?? kind;
    }
    _recordUndo();
    setState(() {
      elements.add({
        'id': DateTime.now().microsecondsSinceEpoch.toString(),
        'tool': kind,
        'label': label,
        'x': _snapCoord(local.dx / size.width),
        'y': _snapCoord(local.dy / size.height),
        'scale': 1.0,
        'wScale': 1.0,
        'hScale': 1.0,
        'angle': 0.0,
        'roomKind': ?roomKind,
      });
      selected = elements.length - 1;
      message = null;
    });
  }

  Future<Uint8List?> _pickFloorImage() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 82,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    if (await file.length() > 1500000) {
      throw const FormatException('Pilih gambar di bawah 1,5 MB.');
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

  Future<void> uploadTraceOnly() async {
    final bytes = await _pickFloorImage();
    if (bytes == null || !mounted) return;
    setState(() {
      base = bytes;
      baseOpacity = 0.65;
      message = 'Gambar dipasang sebagai latar trace. Susun simbol di atasnya.';
    });
  }

  Future<void> uploadAndStandardizeAi() async {
    final bytes = await _pickFloorImage();
    if (bytes == null || !mounted) return;
    // Keep image as faint reference trace while AI converts it to standard vectors.
    setState(() {
      base = bytes;
      baseOpacity = 0.28;
      message = 'Gemini sedang merapikan struktur denah ke standar ARAHIN...';
    });
    try {
      final result = await standardizer.standardize(imageBytes: bytes);
      if (!mounted) return;
      _recordUndo();
      setState(() {
        elements = result.elements;
        selected = null;
        if (name.text.trim().isEmpty && result.suggestedFloorName != null) {
          name.text = result.suggestedFloorName!;
        }
        message =
            'AI selesai merapikan ${result.elements.length} elemen standar. Periksa lalu sesuaikan sebelum render.';
      });
    } on PlanAiException catch (e) {
      if (mounted) {
        setState(() {
          baseOpacity = 0.6;
          message = e.message;
        });
      }
    }
  }

  Future<Uint8List> render() async {
    final boundary =
        capture.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 960 / boundary.size.width);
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
      message = null;
    });
    try {
      await action();
    } on FormatException catch (e) {
      if (mounted) setState(() => message = e.message);
    } on PostgrestException catch (e) {
      if (mounted) {
        setState(
          () => message = e.code == '23505'
              ? 'Nomor lantai sudah dipakai. Buka lantai tersebut untuk mengedit.'
              : 'Denah belum terbit. Periksa migrasi dan persetujuan klaim gedung.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message =
              'Perubahan belum tersimpan. Periksa berkas atau koneksi lalu coba lagi.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          rendering = false;
          hidePins = false;
        });
      }
    }
  }

  Future<void> preview() async {
    final title = name.text.trim(), number = int.tryParse(floor.text.trim());
    if (title.isEmpty || number == null || number < -20 || number > 300) {
      throw const FormatException(
        'Isi nama denah dan nomor lantai antara -20 dan 300.',
      );
    }
    if (elements.isEmpty && base == null) {
      throw const FormatException(
        'Tambahkan elemen atau unggah gambar denah dahulu.',
      );
    }
    setState(() {
      selected = null;
      rendering = true;
    });
    await WidgetsBinding.instance.endOfFrame;
    final canvasContext = capture.currentContext;
    if (canvasContext != null && canvasContext.mounted) {
      await Scrollable.ensureVisible(canvasContext);
    }
    await WidgetsBinding.instance.endOfFrame;
    final png = await render();
    if (!mounted) return;
    final fileNameController = TextEditingController(text: title);
    final pins = elements.where((e) => e['tool'] == 'pin').toList();

    final publish = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (ctx) => Scaffold(
          appBar: AppBar(title: const Text('Pratinjau denah')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                Text(title, style: Theme.of(ctx).textTheme.headlineMedium),
                Text(
                  '${widget.pin.name} · Lantai $number',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: ArahinPalette.of(ctx).border),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: AspectRatio(
                      aspectRatio: 4 / 3,
                      child: Image.memory(png, fit: BoxFit.contain),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ArahinStatusPill(
                      label: '${elements.length} elemen',
                      background: ArahinPalette.of(ctx).forestSoft,
                      foreground: ArahinPalette.of(ctx).forest,
                      icon: Icons.layers_outlined,
                    ),
                    ArahinStatusPill(
                      label: '${pins.length} pin ruangan',
                      background: ArahinPalette.of(ctx).terracottaSoft,
                      foreground: ArahinPalette.of(ctx).terracotta,
                      icon: Icons.location_on_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: fileNameController,
                  decoration: const InputDecoration(
                    labelText: 'Nama berkas ekspor PNG',
                    suffixText: '.png',
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Simpan berkas PNG'),
                  onPressed: () async {
                    final exportName = fileNameController.text.trim().isEmpty
                        ? title
                        : fileNameController.text.trim();
                    try {
                      final ok =
                          await const MethodChannel('id.arahin.campus/export')
                              .invokeMethod<bool>('savePng', {
                                'name': exportName.endsWith('.png')
                                    ? exportName
                                    : '$exportName.png',
                                'bytes': png,
                              });
                      if (ctx.mounted && ok == true) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(content: Text('Berkas PNG tersimpan')),
                        );
                      }
                    } catch (_) {
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(content: Text('PNG gagal disimpan')),
                        );
                      }
                    }
                  },
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  icon: const Icon(Icons.layers_rounded),
                  label: Text(
                    widget.draftMode
                        ? 'Pasang ke peta dan lampirkan ke klaim'
                        : 'Pasang ke peta dan terbitkan',
                  ),
                  onPressed: () async {
                    final next = await Navigator.push<Json>(
                      ctx,
                      MaterialPageRoute(
                        builder: (_) => PlanAlignmentPage(
                          center: widget.pin.center,
                          preview: png,
                          initial: alignment,
                        ),
                      ),
                    );
                    if (next != null && ctx.mounted) {
                      alignment = next;
                      Navigator.pop(ctx, true);
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    fileNameController.dispose();
    if (!mounted || publish != true) return;
    setState(() => hidePins = true);
    await WidgetsBinding.instance.endOfFrame;
    final backgroundPng = await render();
    final document = {
      'elements': elements,
      'base': base == null ? null : base64Encode(base!),
      'preview': base64Encode(backgroundPng),
      'alignment': alignment,
    };
    if (utf8.encode(jsonEncode(document)).length > 5900000) {
      throw const FormatException(
        'Denah terlalu besar. Perkecil gambar latar dan ulangi.',
      );
    }
    if (widget.draftMode) {
      if (mounted) {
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

    final table = widget.client.from('indoor_plans');
    final data = {'name': title, 'document': document};
    if (widget.row == null) {
      await table.insert({
        ...data,
        'building_id': widget.pin.id,
        'floor_number': number,
      });
    } else {
      final updated = await table
          .update(data)
          .eq('building_id', widget.pin.id)
          .eq('floor_number', number)
          .eq('revision', widget.row!['revision'])
          .select('revision')
          .maybeSingle();
      if (updated == null) {
        throw const FormatException(
          'Versi lantai berubah. Buka kembali lantai sebelum mengedit.',
        );
      }
    }
    if (mounted) Navigator.pop(context, true);
  }

  Widget _buildElementWidget(Json e, double width) {
    final scale = (e['scale'] as num?)?.toDouble() ?? 1.0;
    final wScale = (e['wScale'] as num?)?.toDouble() ?? 1.0;
    final hScale = (e['hScale'] as num?)?.toDouble() ?? 1.0;
    final angle = (e['angle'] as num?)?.toDouble() ?? 0.0;
    final size = width * 0.068 * scale;
    return Transform.rotate(
      angle: angle * math.pi / 180,
      child: FloorSymbolWidget(
        tool: e['tool'] as String,
        baseSize: size,
        label: (e['label'] as String?) ?? '',
        roomKind: (e['roomKind'] as String?) ?? 'checkpoint',
        wScale: wScale,
        hScale: hScale,
      ),
    );
  }

  Widget _buildCanvas() {
    final p = ArahinPalette.of(context);
    return AspectRatio(
      aspectRatio: 4 / 3,
      child: LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest;
          return DragTarget<String>(
            onAcceptWithDetails: (d) {
              final rb =
                  surface.currentContext!.findRenderObject() as RenderBox;
              place(d.data, rb.globalToLocal(d.offset), size);
            },
            builder: (_, candidate, _) => GestureDetector(
              key: surface,
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => place(tool, d.localPosition, size),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: candidate.isNotEmpty ? p.terracotta : p.border,
                    width: candidate.isNotEmpty ? 2 : 1.4,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: RepaintBoundary(
                  key: capture,
                  child: ColoredBox(
                    color: Colors.white,
                    child: Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        if (showGrid && !rendering)
                          const Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(painter: _CanvasGridPainter()),
                            ),
                          ),
                        if (base != null)
                          Positioned.fill(
                            child: Opacity(
                              opacity: rendering ? 1.0 : baseOpacity,
                              child: Image.memory(base!, fit: BoxFit.contain),
                            ),
                          ),
                        for (final (i, e) in elements.indexed)
                          if (!hidePins || e['tool'] != 'pin')
                            Positioned(
                              left: size.width * (e['x'] as num).toDouble(),
                              top: size.height * (e['y'] as num).toDouble(),
                              child: FractionalTranslation(
                                translation: const Offset(-.5, -.5),
                                child: GestureDetector(
                                  onTap: () => setState(() => selected = i),
                                  onPanStart: (_) {
                                    _recordUndo();
                                    setState(() => selected = i);
                                  },
                                  onPanUpdate: (d) => setState(() {
                                    e['x'] = ((e['x'] as num).toDouble() +
                                            d.delta.dx / size.width)
                                        .clamp(.01, .99);
                                    e['y'] = ((e['y'] as num).toDouble() +
                                            d.delta.dy / size.height)
                                        .clamp(.01, .99);
                                  }),
                                  onPanEnd: (_) {
                                    if (!snapGrid) return;
                                    setState(() {
                                      e['x'] = _snapCoord(
                                        (e['x'] as num).toDouble(),
                                      );
                                      e['y'] = _snapCoord(
                                        (e['y'] as num).toDouble(),
                                      );
                                    });
                                  },
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        width: 1.8,
                                        color: selected == i && !rendering
                                            ? p.terracotta
                                            : Colors.transparent,
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(2),
                                      child: _buildElementWidget(e, size.width),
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
          );
        },
      ),
    );
  }

  Widget _buildInspector(Map<String, dynamic> e) {
    final p = ArahinPalette.of(context);
    final kind = e['tool'] as String;
    final canResizeAxes = planSymbolsById[kind]?.vector == true;
    final scale = (e['scale'] as num?)?.toDouble() ?? 1.0;
    final wScale = (e['wScale'] as num?)?.toDouble() ?? 1.0;
    final hScale = (e['hScale'] as num?)?.toDouble() ?? 1.0;

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.cardSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.terracotta.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  e['label'] as String,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (kind == 'pin' || kind == 'text')
                IconButton(
                  tooltip: 'Ubah label',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () async {
                    final next = await _labelDialog(
                      kind: kind,
                      initialLabel: e['label'] as String,
                      initialRoomKind:
                          (e['roomKind'] as String?) ?? 'classroom',
                    );
                    if (next != null && mounted) {
                      _recordUndo();
                      setState(() {
                        e['label'] = next.label;
                        if (next.roomKind != null) {
                          e['roomKind'] = next.roomKind;
                        }
                      });
                    }
                  },
                ),
              IconButton(
                tooltip: 'Duplikat elemen',
                icon: const Icon(Icons.copy_outlined),
                onPressed: elements.length >= 250
                    ? null
                    : () {
                        _recordUndo();
                        final copy = Map<String, dynamic>.from(e)
                          ..['id'] =
                              DateTime.now().microsecondsSinceEpoch.toString()
                          ..['x'] = ((e['x'] as num).toDouble() + 0.04).clamp(
                            0.02,
                            0.98,
                          )
                          ..['y'] = ((e['y'] as num).toDouble() + 0.04).clamp(
                            0.02,
                            0.98,
                          );
                        setState(() {
                          elements.add(copy);
                          selected = elements.length - 1;
                        });
                      },
              ),
              IconButton(
                tooltip: 'Putar 15°',
                icon: const Icon(Icons.rotate_right_rounded),
                onPressed: () {
                  _recordUndo();
                  setState(() {
                    e['angle'] = (((e['angle'] as num?)?.toDouble() ?? 0) + 15) %
                        360;
                  });
                },
              ),
              IconButton(
                tooltip: 'Hapus elemen',
                icon: Icon(Icons.delete_outline_rounded, color: p.terracotta),
                onPressed: () {
                  _recordUndo();
                  setState(() {
                    elements.removeAt(selected!);
                    selected = null;
                  });
                },
              ),
            ],
          ),
          Row(
            children: [
              const SizedBox(width: 56, child: Text('Ukuran')),
              Expanded(
                child: Slider(
                  min: 0.4,
                  max: 4.0,
                  value: scale.clamp(0.4, 4.0),
                  onChanged: (v) => setState(() => e['scale'] = v),
                ),
              ),
            ],
          ),
          if (canResizeAxes)
            Row(
              children: [
                const SizedBox(width: 56, child: Text('Panjang')),
                Expanded(
                  child: Slider(
                    min: 0.4,
                    max: 3.5,
                    value: wScale.clamp(0.4, 3.5),
                    onChanged: (v) => setState(() => e['wScale'] = v),
                  ),
                ),
                const SizedBox(width: 44, child: Text('Lebar')),
                Expanded(
                  child: Slider(
                    min: 0.4,
                    max: 3.5,
                    value: hScale.clamp(0.4, 3.5),
                    onChanged: (v) => setState(() => e['hScale'] = v),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildGraphicLibrary() {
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

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.cardSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Perpustakaan Grafik',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(
                'Tarik atau ketuk',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: symbolSearch,
            onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              hintText: 'Cari simbol (dinding, pintu, toilet, pin...)',
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        symbolSearch.clear();
                        setState(() => query = '');
                      },
                    ),
            ),
          ),
          if (query.isEmpty) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final cat in SymbolCategory.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        avatar: Icon(cat.icon, size: 16),
                        label: Text(cat.label),
                        selected: activeCategory == cat,
                        onSelected: (_) => setState(() => activeCategory = cat),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Simbol tidak ditemukan.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final sym in filtered)
                  LongPressDraggable<String>(
                    data: sym.id,
                    feedback: Material(
                      color: Colors.transparent,
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.terracotta, width: 1.6),
                        ),
                        child: FloorSymbolWidget(
                          tool: sym.id,
                          baseSize: 22,
                          label: sym.id == 'pin' ? 'Ruang' : sym.label,
                        ),
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => setState(() => tool = sym.id),
                      child: Container(
                        width: 96,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: tool == sym.id ? p.forestSoft : p.warmPaper,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: tool == sym.id ? p.forest : p.border,
                            width: tool == sym.id ? 1.6 : 1,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              height: 30,
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: FloorSymbolWidget(
                                    tool: sym.id,
                                    baseSize: 18,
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
                                fontSize: 11.5,
                                fontWeight: tool == sym.id
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: p.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildHeaderForm() {
    final p = ArahinPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.cardSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: name,
                  maxLength: 80,
                  decoration: const InputDecoration(
                    labelText: 'Nama berkas denah',
                    counterText: '',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: floor,
                  enabled: widget.row == null,
                  keyboardType: const TextInputType.numberWithOptions(
                    signed: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Nomor lantai'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  backgroundColor: p.terracottaSoft,
                  foregroundColor: p.terracotta,
                  minimumSize: const Size(48, 44),
                ),
                onPressed: () => run(uploadAndStandardizeAi),
                icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                label: const Text('Unggah & Rapikan AI'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 44),
                ),
                onPressed: () => run(uploadTraceOnly),
                icon: const Icon(Icons.image_outlined, size: 18),
                label: const Text('Latar trace'),
              ),
              if (base != null)
                TextButton.icon(
                  onPressed: () => setState(() => base = null),
                  icon: const Icon(Icons.layers_clear_outlined, size: 18),
                  label: const Text('Hapus latar'),
                ),
            ],
          ),
          if (base != null)
            Row(
              children: [
                Text(
                  'Transparansi latar',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Expanded(
                  child: Slider(
                    min: 0.1,
                    max: 1.0,
                    value: baseOpacity,
                    onChanged: (v) => setState(() => baseOpacity = v),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final e = selected == null || selected! >= elements.length
        ? null
        : elements[selected!];

    final canvasColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeaderForm(),
        const SizedBox(height: 10),
        Row(
          children: [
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
            FilterChip(
              label: const Text('Grid'),
              selected: showGrid,
              onSelected: (v) => setState(() => showGrid = v),
            ),
            const SizedBox(width: 6),
            FilterChip(
              label: const Text('Snap'),
              selected: snapGrid,
              onSelected: (v) => setState(() => snapGrid = v),
            ),
            const Spacer(),
            Text(
              '${elements.length}/250',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 6),
        _buildCanvas(),
        if (e != null) _buildInspector(e),
        if (busy) ...[
          const SizedBox(height: 10),
          const LinearProgressIndicator(),
        ],
        if (message != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.softSurface,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(message!, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () => run(preview),
          icon: const Icon(Icons.preview_rounded),
          label: const Text('Render dan pratinjau'),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(
        title: Text(
          widget.draftMode
              ? 'Denah awal klaim · ${widget.pin.name}'
              : 'Studio denah · ${widget.pin.name}',
        ),
      ),
      body: SafeArea(
        child: AbsorbPointer(
          absorbing: busy,
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth > 720) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 310,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(14),
                        child: _buildGraphicLibrary(),
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(0, 14, 14, 24),
                        child: canvasColumn,
                      ),
                    ),
                  ],
                );
              }
              return ListView(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
                children: [
                  canvasColumn,
                  const SizedBox(height: 14),
                  _buildGraphicLibrary(),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CanvasGridPainter extends CustomPainter {
  const _CanvasGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final minor = Paint()
      ..color = const Color(0xFFEBE6DC)
      ..strokeWidth = 0.8;
    final major = Paint()
      ..color = const Color(0xFFDAD3C6)
      ..strokeWidth = 1.1;
    const cols = 20;
    const rows = 15;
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
