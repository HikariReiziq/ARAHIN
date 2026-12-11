import '../data/models/building_data.dart';

/// Result of parsing raw OCR text against real nodes in `assets/building.json`.
class OcrParseResult {
  OcrParseResult({
    required this.rawText,
    required this.frozenFloor,
    required List<BuildingNode> candidates,
  }) : candidates = List.unmodifiable(candidates);

  final String rawText;
  final int frozenFloor;
  final List<BuildingNode> candidates;

  bool get isEmpty => candidates.isEmpty;
  bool get isSingleMatch => candidates.length == 1;
  bool get isAmbiguous => candidates.length > 1;
}

/// Pure parser matching on-device OCR text to real [BuildingNode] entries
/// from `building.json`.
///
/// Rules (PRD Section 6 & Prompt 5):
/// - Matches room numbers `701`–`705`, `902`, `904` with strict digit boundaries
///   (so `1701` or `7010` are never matched as `701`).
/// - Matches `TOILET` case-insensitively with word boundaries, mapping it to
///   the toilet node on [activeFloor] frozen at capture time.
/// - Deduplicates candidates by node ID and preserves ambiguity when multiple
///   distinct places are detected.
abstract final class RoomSignParser {
  static final RegExp _roomNumberRegex = RegExp(r'(?<!\d)(70[1-5]|90[24])(?!\d)');
  static final RegExp _toiletRegex = RegExp(r'\bTOILET\b', caseSensitive: false);

  static OcrParseResult parse({
    required String rawText,
    required BuildingData building,
    required int activeFloor,
  }) {
    final seenIds = <String>{};
    final matches = <({int start, BuildingNode node})>[];

    for (final match in _roomNumberRegex.allMatches(rawText)) {
      final code = match.group(1);
      if (code == null) continue;
      final node = _findNodeByOcrCode(building, code);
      if (node != null && seenIds.add(node.id)) {
        matches.add((start: match.start, node: node));
      }
    }

    for (final match in _toiletRegex.allMatches(rawText)) {
      final toiletNode = _findToiletOnFloor(building, activeFloor);
      if (toiletNode != null && seenIds.add(toiletNode.id)) {
        matches.add((start: match.start, node: toiletNode));
      }
    }

    matches.sort((a, b) => a.start.compareTo(b.start));

    return OcrParseResult(
      rawText: rawText,
      frozenFloor: activeFloor,
      candidates: matches.map((m) => m.node).toList(growable: false),
    );
  }

  static BuildingNode? _findNodeByOcrCode(BuildingData building, String code) {
    final normalized = code.toUpperCase();
    for (final node in building.nodes) {
      if (node.ocr?.toUpperCase() == normalized &&
          node.type != NodeType.toilet) {
        return node;
      }
    }
    return null;
  }

  static BuildingNode? _findToiletOnFloor(BuildingData building, int floor) {
    for (final node in building.nodes) {
      if (node.type == NodeType.toilet && node.floor == floor) {
        return node;
      }
    }
    return null;
  }
}
