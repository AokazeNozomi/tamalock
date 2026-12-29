import 'package:dart_mappable/dart_mappable.dart';

part 'box_labels.mapper.dart';

/// Typed persistent cache of unlocked box display names keyed by lowercase
/// `boxId`, serialized via `dart_mappable` for `flutter_secure_storage`.
@MappableClass()
class BoxLabels with BoxLabelsMappable {
  const BoxLabels({this.labels = const {}});

  final Map<String, String> labels;

  String? labelFor(String boxId) => labels[boxId.toLowerCase()];

  BoxLabels withLabel(String boxId, String name) =>
      BoxLabels(labels: {...labels, boxId.toLowerCase(): name});

  BoxLabels withoutLabel(String boxId) {
    final key = boxId.toLowerCase();
    if (!labels.containsKey(key)) return this;
    final next = Map<String, String>.from(labels)..remove(key);
    return BoxLabels(labels: next);
  }
}
