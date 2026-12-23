import 'package:cloud_firestore/cloud_firestore.dart';

/// Reads complete batches from the server. An interrupted lookup must not
/// make the cart treat a product as deleted or a stale price as confirmed.
Future<List<Map<String, dynamic>>> readLiveCatalog(Iterable<String> ids) async {
  final unique = ids.toSet().toList();
  if (unique.any((id) => id.trim().isEmpty || id.contains('/'))) {
    throw const FormatException('Invalid product reference');
  }
  final rows = <Map<String, dynamic>>[];
  final catalog = FirebaseFirestore.instance
      .collection('products')
      .where('public_catalog_ready', isEqualTo: true);
  const batchSize = 20;
  for (var i = 0; i < unique.length; i += batchSize) {
    final batch = unique.skip(i).take(batchSize).toList();
    final snapshot = await catalog
        .where(FieldPath.documentId, whereIn: batch)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 15));
    rows.addAll(snapshot.docs.map((doc) => {...doc.data(), 'id': doc.id}));
  }
  return rows;
}
