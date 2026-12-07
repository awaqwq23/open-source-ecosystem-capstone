class AiToolSchemaException implements Exception {
  const AiToolSchemaException(this.message);

  final String message;

  @override
  String toString() => message;
}

void validateAiToolArguments(
  Map<String, dynamic> schema,
  Map<String, dynamic> arguments,
) {
  _validate(schema, arguments, r'$', 0);
}

void _validate(Object? schemaValue, Object? value, String path, int depth) {
  if (depth > 8) {
    throw const AiToolSchemaException('参数 schema 嵌套过深。');
  }
  if (schemaValue == null) {
    return;
  }
  if (schemaValue is! Map) {
    throw const AiToolSchemaException('参数 schema 必须是对象。');
  }
  final schema = Map<String, dynamic>.from(schemaValue);
  final type = schema['type'];
  if (type is List) {
    for (final candidate in type) {
      try {
        _validateType(candidate, schema, value, path, depth);
        return;
      } on AiToolSchemaException {
        continue;
      }
    }
    throw AiToolSchemaException('$path 类型不正确。');
  }
  _validateType(type, schema, value, path, depth);
}

void _validateType(
  Object? type,
  Map<String, dynamic> schema,
  Object? value,
  String path,
  int depth,
) {
  if (type != null) {
    final matches = switch (type) {
      'object' => value is Map,
      'array' => value is List,
      'string' => value is String,
      'boolean' => value is bool,
      'integer' => value is int,
      'number' => value is num,
      'null' => value == null,
      _ => throw AiToolSchemaException('不支持的参数类型：$type。'),
    };
    if (!matches) {
      throw AiToolSchemaException('$path 类型不正确。');
    }
  }

  final enumValues = schema['enum'];
  if (enumValues is List && !enumValues.any((item) => item == value)) {
    throw AiToolSchemaException('$path 不在允许的取值内。');
  }

  switch (type) {
    case 'object':
      _validateObject(schema, value as Map, path, depth);
    case 'array':
      _validateArray(schema, value as List, path, depth);
    case 'string':
      final text = value as String;
      final minLength = schema['minLength'];
      final maxLength = schema['maxLength'];
      if (minLength is int && text.runes.length < minLength) {
        throw AiToolSchemaException('$path 长度过短。');
      }
      if (maxLength is int && text.runes.length > maxLength) {
        throw AiToolSchemaException('$path 长度超出限制。');
      }
    case 'number':
    case 'integer':
      final number = value as num;
      final minimum = schema['minimum'];
      final maximum = schema['maximum'];
      if (minimum is num && number < minimum) {
        throw AiToolSchemaException('$path 小于允许的最小值。');
      }
      if (maximum is num && number > maximum) {
        throw AiToolSchemaException('$path 大于允许的最大值。');
      }
  }
}

void _validateObject(
  Map<String, dynamic> schema,
  Map<Object?, Object?> value,
  String path,
  int depth,
) {
  final properties = schema['properties'];
  final propertiesMap = properties == null
      ? const <String, dynamic>{}
      : properties is Map
      ? Map<String, dynamic>.from(properties)
      : throw const AiToolSchemaException('参数 schema 的 properties 必须是对象。');
  if (propertiesMap.length > 64) {
    throw const AiToolSchemaException('参数 schema 属性过多。');
  }
  final required = schema['required'];
  if (required is List) {
    if (required.length > 64) {
      throw const AiToolSchemaException('参数 schema 必填项过多。');
    }
    for (final key in required) {
      if (key is! String || !value.containsKey(key)) {
        throw AiToolSchemaException('$path 缺少必填参数：$key。');
      }
    }
  }
  final additional = schema['additionalProperties'];
  if (additional == false) {
    for (final key in value.keys) {
      if (key is! String || !propertiesMap.containsKey(key)) {
        throw AiToolSchemaException('$path 包含未声明的参数：$key。');
      }
    }
  }
  for (final entry in propertiesMap.entries) {
    if (value.containsKey(entry.key)) {
      _validate(entry.value, value[entry.key], '$path.${entry.key}', depth + 1);
    }
  }
}

void _validateArray(
  Map<String, dynamic> schema,
  List<Object?> value,
  String path,
  int depth,
) {
  final minItems = schema['minItems'];
  final maxItems = schema['maxItems'];
  if (minItems is int && value.length < minItems) {
    throw AiToolSchemaException('$path 至少需要 $minItems 项。');
  }
  if (maxItems is int && value.length > maxItems) {
    throw AiToolSchemaException('$path 最多允许 $maxItems 项。');
  }
  if (value.length > 200) {
    throw AiToolSchemaException('$path 项数过多。');
  }
  final items = schema['items'];
  if (items != null) {
    for (var index = 0; index < value.length; index++) {
      _validate(items, value[index], '$path[$index]', depth + 1);
    }
  }
}
