import 'package:flutter_test/flutter_test.dart';
import 'package:terminalvibe_mobile/reach.dart';

void main() {
  test('all workspaces, however they are kept', () {
    Json space(String id) => {'id': id};
    final tree = <String, Object?>{
      'pinned': [
        {'workspace': space('a')},
        {
          'folder': {'id': 'f'},
          'workspaces': [space('b')],
        },
      ],
      'list': [
        {
          'folder': {'id': 'g'},
          'workspaces': [space('c'), space('d')],
        },
        {'workspace': space('e')},
      ],
    };
    expect(spacesOf(tree).map((w) => w['id']), ['a', 'b', 'c', 'd', 'e']);
    expect(spacesOf(const {}), isEmpty);
  });
}
