import 'dart:convert';
import 'package:wissal/core/services/local_storage.dart';

String get _favoriteKey => 'wissal_favorites_${AppStorage.userId}';
Set<String> favoriteIds() {
  try {
    return (jsonDecode(AppStorage.getString(_favoriteKey) ?? '[]') as List)
        .cast<String>()
        .toSet();
  } catch (_) {
    return <String>{};
  }
}

Future<void> toggleFavorite(String id) async {
  final ids = favoriteIds();
  if (!ids.remove(id)) ids.add(id);
  await AppStorage.setString(_favoriteKey, jsonEncode(ids.toList()));
}
