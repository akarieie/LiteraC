import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

class SavedWork {
  const SavedWork(this.id, this.value, this.updatedAt);
  final String id;
  final Map<String, dynamic> value;
  final DateTime updatedAt;
}

abstract class WorkStore {
  WorkSession forAccount(String scope) => WorkSession(this, scope);
  Future<Map<String, dynamic>?> read(String scope, String kind, String id);
  Future<void> write(
    String scope,
    String kind,
    String id,
    Map<String, dynamic> value,
  );
  Future<void> remove(String scope, String kind, String id);
  Future<List<SavedWork>> list(String scope, String kind);
}

class WorkSession {
  const WorkSession(this.store, this.scope);
  final WorkStore store;
  final String scope;
  Future<Map<String, dynamic>?> read(String kind, String id) =>
      store.read(scope, kind, id);
  Future<void> write(String kind, String id, Map<String, dynamic> value) =>
      store.write(scope, kind, id, value);
  Future<void> remove(String kind, String id) => store.remove(scope, kind, id);
  Future<List<SavedWork>> list(String kind) => store.list(scope, kind);
}

class MemoryWorkStore extends WorkStore {
  final _data = <String, SavedWork>{};
  String _key(String scope, String kind, String id) =>
      jsonEncode([scope, kind, id]);
  @override
  Future<Map<String, dynamic>?> read(
    String scope,
    String kind,
    String id,
  ) async {
    final value = _data[_key(scope, kind, id)]?.value;
    return value == null
        ? null
        : Map<String, dynamic>.from(jsonDecode(jsonEncode(value)) as Map);
  }

  @override
  Future<void> write(
    String scope,
    String kind,
    String id,
    Map<String, dynamic> value,
  ) async {
    _data[_key(scope, kind, id)] = SavedWork(
      id,
      Map<String, dynamic>.from(jsonDecode(jsonEncode(value)) as Map),
      DateTime.now(),
    );
  }

  @override
  Future<void> remove(String scope, String kind, String id) async {
    _data.remove(_key(scope, kind, id));
  }

  @override
  Future<List<SavedWork>> list(String scope, String kind) async => _data.entries
      .where((e) {
        final key = jsonDecode(e.key) as List;
        return key[0] == scope && key[1] == kind;
      })
      .map(
        (e) => SavedWork(
          e.value.id,
          Map<String, dynamic>.from(
            jsonDecode(jsonEncode(e.value.value)) as Map,
          ),
          e.value.updatedAt,
        ),
      )
      .toList();
}

/// App-private local files. Hashed paths are namespacing, not encryption.
/// Writes are serialized, flushed, and renamed so an interrupted replacement
/// cannot expose a partially written JSON document as a saved draft.
class FileWorkStore extends WorkStore {
  FileWorkStore({Future<Directory> Function()? directory})
    : _directory =
          directory ??
          (() async {
            final support = await getApplicationSupportDirectory();
            return Directory('${support.path}/reading_work_v1');
          });
  final Future<Directory> Function() _directory;
  Future<void> _tail = Future<void>.value();
  String _hash(String s) => sha256.convert(utf8.encode(s)).toString();
  Future<T> _ordered<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object e, StackTrace stack) {});
    return result;
  }

  Future<Directory> _folder(String scope, String kind) async {
    if (!RegExp(r'^[a-z_]+$').hasMatch(kind)) {
      throw ArgumentError('Invalid work kind');
    }
    return Directory('${(await _directory()).path}/${_hash(scope)}/$kind');
  }

  SavedWork _decode(String text) {
    final map = Map<String, dynamic>.from(jsonDecode(text) as Map);
    if (map['schema'] != 1 ||
        map['id'] is! String ||
        map['value'] is! Map ||
        map['updatedAtMs'] is! int) {
      throw const FormatException('Saved work is not readable.');
    }
    return SavedWork(
      map['id'] as String,
      Map<String, dynamic>.from(map['value'] as Map),
      DateTime.fromMillisecondsSinceEpoch(map['updatedAtMs'] as int),
    );
  }

  @override
  Future<Map<String, dynamic>?> read(String scope, String kind, String id) =>
      _ordered(() async {
        final file = File(
          '${(await _folder(scope, kind)).path}/${_hash(id)}.json',
        );
        if (!await file.exists()) {
          return null;
        }
        if (await file.length() > 2097152) {
          throw const FormatException('Saved work is too large.');
        }
        final work = _decode(await file.readAsString());
        if (work.id != id) {
          throw const FormatException('Saved work does not match.');
        }
        return work.value;
      });
  @override
  Future<void> write(
    String scope,
    String kind,
    String id,
    Map<String, dynamic> value,
  ) {
    // Snapshot before entering the async queue, so later edits cannot change it.
    final text = jsonEncode({
      'schema': 1,
      'id': id,
      'value': value,
      'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
    });
    if (utf8.encode(text).length > 2097152) {
      return Future<void>.error(StateError('Draft is too large.'));
    }
    return _ordered(() async {
      final folder = await _folder(scope, kind);
      await folder.create(recursive: true);
      final file = File('${folder.path}/${_hash(id)}.json');
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(text, flush: true);
      await temp.rename(file.path);
    });
  }

  @override
  Future<void> remove(String scope, String kind, String id) =>
      _ordered(() async {
        final file = File(
          '${(await _folder(scope, kind)).path}/${_hash(id)}.json',
        );
        if (await file.exists()) {
          await file.delete();
        }
      });
  @override
  Future<List<SavedWork>> list(String scope, String kind) => _ordered(() async {
    final folder = await _folder(scope, kind);
    if (!await folder.exists()) {
      return <SavedWork>[];
    }
    final results = <SavedWork>[];
    await for (final file in folder.list()) {
      if (file is File && file.path.endsWith('.json')) {
        try {
          if (await file.length() > 2097152) throw const FormatException();
          results.add(_decode(await file.readAsString()));
        } catch (_) {
          if (kind != 'audio') {
            rethrow;
          }
          // Audio restore consumes report keys without treating them as IDs.
          // Other kinds retain their existing read-error behavior.
          // Keep damaged bytes untouched while healthy audio restores.
          results.add(
            SavedWork(file.uri.pathSegments.last, {
              'unreadable': true,
            }, DateTime.fromMillisecondsSinceEpoch(0)),
          );
        }
      }
    }
    results.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return results;
  });
}
