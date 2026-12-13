import 'package:flutter/foundation.dart';

@immutable
class EditorDocument {
  const EditorDocument({
    required this.id,
    required this.name,
    required this.content,
    this.uri,
    this.isDirty = false,
  });

  final String id;
  final String name;
  final String content;
  final String? uri;
  final bool isDirty;

  EditorDocument copyWith({
    String? name,
    String? content,
    String? uri,
    bool? isDirty,
    bool clearUri = false,
  }) {
    return EditorDocument(
      id: id,
      name: name ?? this.name,
      content: content ?? this.content,
      uri: clearUri ? null : (uri ?? this.uri),
      isDirty: isDirty ?? this.isDirty,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'content': content,
        'uri': uri,
        'isDirty': isDirty,
      };

  factory EditorDocument.fromJson(Map<String, Object?> json) => EditorDocument(
        id: json['id']! as String,
        name: json['name']! as String,
        content: json['content'] as String? ?? '',
        uri: json['uri'] as String?,
        isDirty: json['isDirty'] as bool? ?? false,
      );
}
