import 'package:flutter/foundation.dart';

@immutable
class EditorDocument {
  const EditorDocument({
    required this.id,
    required this.name,
    required this.content,
    this.uri,
    this.parentUri,
    this.encoding = 'utf8',
    this.lineEnding = 'lf',
    this.hasBom = false,
    this.selectionBaseOffset,
    this.selectionExtentOffset,
    this.isDirty = false,
  });

  final String id;
  final String name;
  final String content;
  final String? uri;
  final String? parentUri;
  final String encoding;
  final String lineEnding;
  final bool hasBom;
  final int? selectionBaseOffset;
  final int? selectionExtentOffset;
  final bool isDirty;

  EditorDocument copyWith({
    String? name,
    String? content,
    String? uri,
    String? parentUri,
    String? encoding,
    String? lineEnding,
    bool? hasBom,
    int? selectionBaseOffset,
    int? selectionExtentOffset,
    bool? isDirty,
    bool clearUri = false,
    bool clearParentUri = false,
  }) {
    return EditorDocument(
      id: id,
      name: name ?? this.name,
      content: content ?? this.content,
      uri: clearUri ? null : (uri ?? this.uri),
      parentUri: clearParentUri ? null : (parentUri ?? this.parentUri),
      encoding: encoding ?? this.encoding,
      lineEnding: lineEnding ?? this.lineEnding,
      hasBom: hasBom ?? this.hasBom,
      selectionBaseOffset: selectionBaseOffset ?? this.selectionBaseOffset,
      selectionExtentOffset: selectionExtentOffset ?? this.selectionExtentOffset,
      isDirty: isDirty ?? this.isDirty,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'content': content,
        'uri': uri,
        'parentUri': parentUri,
        'encoding': encoding,
        'lineEnding': lineEnding,
        'hasBom': hasBom,
        'selectionBaseOffset': selectionBaseOffset,
        'selectionExtentOffset': selectionExtentOffset,
        'isDirty': isDirty,
      };

  factory EditorDocument.fromJson(Map<String, Object?> json) => EditorDocument(
        id: json['id']! as String,
        name: json['name']! as String,
        content: json['content'] as String? ?? '',
        uri: json['uri'] as String?,
        parentUri: json['parentUri'] as String?,
        encoding: json['encoding'] as String? ?? 'utf8',
        lineEnding: json['lineEnding'] as String? ?? 'lf',
        hasBom: json['hasBom'] as bool? ?? false,
        selectionBaseOffset: json['selectionBaseOffset'] as int?,
        selectionExtentOffset: json['selectionExtentOffset'] as int?,
        isDirty: json['isDirty'] as bool? ?? false,
      );
}
