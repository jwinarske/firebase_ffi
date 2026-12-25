// SPDX-FileCopyrightText: 2026 Joel Winarske
// SPDX-License-Identifier: Apache-2.0

import 'package:cloud_firestore_ffi/cloud_firestore_ffi.dart';
import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('registerWith installs this as the platform implementation', () {
    CloudFirestoreFfi.registerWith();
    expect(FirebaseFirestorePlatform.instance, isA<CloudFirestoreFfi>());
  });

  test('doc() builds a reference at the requested path', () {
    expect(CloudFirestoreFfi().doc('probe/one').path, 'probe/one');
  });

  test('collection() builds a query over that path', () {
    final coll = CloudFirestoreFfi().collection('probe');
    expect(coll.path, 'probe');
    expect(coll.id, 'probe');
    // A root collection has no parent document; a subcollection does.
    expect(coll.parent, isNull);
    expect(
      CloudFirestoreFfi().collection('probe/one/sub').parent?.path,
      'probe/one',
    );
  });

  test('query clauses accumulate without mutating the original', () {
    // Queries are immutable in the plugin, so a query held onto and reused
    // must not acquire filters added to one derived from it.
    final base = CloudFirestoreFfi().collection('probe');
    final filtered = base.where([
      ['n', '==', 1],
    ]);
    expect((filtered.parameters['where'] as List), hasLength(1));
    expect((base.parameters['where'] as List), isEmpty);
  });

  test('cursors accumulate as query parameters', () {
    final q = CloudFirestoreFfi()
        .collection('probe')
        .orderBy([
          ['n', false],
        ])
        .startAt([1])
        .endBefore([9]);
    expect(q.parameters['startAt'], [1]);
    expect(q.parameters['endBefore'], [9]);
  });

  // The honest boundary: what the C ABI does not bind still reports itself by
  // name rather than being absent. Aggregates are the clearest remaining case.
  test('count, sum and average all build an aggregate query', () {
    final coll = CloudFirestoreFfi().collection('probe');
    expect(coll.count(), isA<AggregateQueryPlatform>());
    expect(coll.aggregate(count()), isA<AggregateQueryPlatform>());
    expect(
      coll.aggregate(sum('n'), average('n')),
      isA<AggregateQueryPlatform>(),
    );
  });

  test('batch() returns a batch', () {
    expect(CloudFirestoreFfi().batch(), isA<WriteBatchPlatform>());
  });

  test('collectionGroup() builds a group query', () {
    final q = CloudFirestoreFfi().collectionGroup('probe');
    expect(q.isCollectionGroupQuery, isTrue);
    // A plain collection is not one, which is the distinction the SDK acts on.
    expect(
      CloudFirestoreFfi().collection('probe').isCollectionGroupQuery,
      isFalse,
    );
  });

  test('whereFilter() chains into one AND, in the binding\'s shape', () {
    final q = CloudFirestoreFfi()
        .collection('probe')
        .whereFilter(_Json({'fieldPath': 'tag', 'op': '==', 'value': 'high'}))
        .whereFilter(
          _Json({
            'op': 'OR',
            'queries': [
              {'fieldPath': 'n', 'op': '==', 'value': 0},
              {'fieldPath': FieldPathType.documentId, 'op': '==', 'value': 'x'},
            ],
          }),
        );
    expect((q as FfiQuery).filterSpec!.toSpec(), {
      'and': [
        ['tag', '==', 'high'],
        {
          'or': [
            ['n', '==', 0],
            ['__name__', '==', 'x'],
          ],
        },
      ],
    });
  });
}

class _Json extends FilterPlatformInterface {
  _Json(this.json);
  final Map<String, Object?> json;

  @override
  Map<String, Object?> toJson() => json;
}
