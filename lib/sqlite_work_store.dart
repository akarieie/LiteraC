import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'local_work.dart';
import 'offline_models.dart';
import 'submission_outbox.dart';

/// Used only for complete offline downloads and verified profile snapshots.
/// Reading and quiz drafts continue to use their existing WorkStore.
class SqliteWorkStore extends WorkStore {
  SqliteWorkStore({DatabaseFactory? factory, String? path})
    : _factory = factory ?? databaseFactory,
      _path = path;
  final DatabaseFactory _factory;
  final String? _path;
  Future<Database>? _pending;

  Future<Database> _database() async {
    try {
      return await (_pending ??= _open());
    } catch (_) {
      _pending = null;
      rethrow;
    }
  }

  Future<Database> _open() async => _factory.openDatabase(
    _path ?? p.join(await _factory.getDatabasesPath(), 'literac_offline_v1.db'),
    options: OpenDatabaseOptions(
      version: 1,
      onCreate: (db, version) => db.execute(
        'CREATE TABLE offline_records (scope TEXT NOT NULL, kind TEXT NOT NULL, id TEXT NOT NULL, payload TEXT NOT NULL, checksum TEXT NOT NULL, updatedAtMs INTEGER NOT NULL, PRIMARY KEY (scope, kind, id))',
      ),
    ),
  );

  String _checksum(String text) => sha256.convert(utf8.encode(text)).toString();

  void _validate(
    String scope,
    String kind,
    String id,
    Map<String, dynamic> data,
  ) {
    final account = jsonDecode(scope) as List;
    if (account.length != 2 || account.any((v) => v is! String || v.isEmpty)) {
      throw const FormatException('Invalid offline account.');
    }
    final uid = account[1] as String;
    if (kind == 'downloads') {
      final d = decodeDownload(data);
      if (d.task.studentId != uid || d.task.id != id) {
        throw const FormatException('Download account does not match.');
      }
    } else if (kind == 'outbox') {
      final item = OutboxEntry.fromMap(data);
      if (item.id != id || item.bundle.task.studentId != uid) {
        throw const FormatException('Queue account does not match.');
      }
    } else if (kind == 'profiles' && id == uid) {
      decodeOfflineProfile(data, uid);
    } else {
      throw const FormatException('Invalid offline record kind.');
    }
  }

  Map<String, dynamic> _decode(
    String scope,
    String kind,
    Map<String, Object?> row,
  ) {
    final text = row['payload'] as String;
    if (utf8.encode(text).length > 2097152 ||
        _checksum(text) != row['checksum']) {
      throw const FormatException('Offline record failed its integrity check.');
    }
    final data = Map<String, dynamic>.from(jsonDecode(text) as Map);
    _validate(scope, kind, row['id'] as String, data);
    return data;
  }

  @override
  Future<Map<String, dynamic>?> read(
    String scope,
    String kind,
    String id,
  ) async {
    final rows = await (await _database()).query(
      'offline_records',
      where: 'scope = ? AND kind = ? AND id = ?',
      whereArgs: [scope, kind, id],
    );
    return rows.isEmpty ? null : _decode(scope, kind, rows.single);
  }

  @override
  Future<void> write(
    String scope,
    String kind,
    String id,
    Map<String, dynamic> value,
  ) async {
    final text = jsonEncode(value);
    if (utf8.encode(text).length > 2097152) {
      throw StateError('Offline activity is too large.');
    }
    final snapshot = Map<String, dynamic>.from(jsonDecode(text) as Map);
    _validate(scope, kind, id, snapshot);
    final db = await _database();
    await db.transaction((tx) async {
      if (kind == 'outbox') {
        final previous = await tx.query(
          'offline_records',
          where: 'scope = ? AND kind = ? AND id = ?',
          whereArgs: [scope, kind, id],
        );
        if (previous.isNotEmpty) {
          final old = OutboxEntry.fromMap(
            _decode(scope, kind, previous.single),
          );
          final next = OutboxEntry.fromMap(snapshot);
          if (old.localId != next.localId ||
              old.completedAt != next.completedAt ||
              jsonEncode(old.answers) != jsonEncode(next.answers) ||
              downloadSignature(old.bundle) != downloadSignature(next.bundle) ||
              (old.received && !next.received)) {
            throw StateError('Queued answers cannot be replaced.');
          }
        }
      }
      await tx.insert('offline_records', {
        'scope': scope,
        'kind': kind,
        'id': id,
        'payload': text,
        'checksum': _checksum(text),
        'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      final rows = await tx.query(
        'offline_records',
        where: 'scope = ? AND kind = ? AND id = ?',
        whereArgs: [scope, kind, id],
      );
      if (rows.length != 1 || rows.single['payload'] != text) {
        throw const FormatException('Download could not be verified.');
      }
      _decode(scope, kind, rows.single);
    });
  }

  @override
  Future<void> remove(String scope, String kind, String id) async {
    await (await _database()).delete(
      'offline_records',
      where: 'scope = ? AND kind = ? AND id = ?',
      whereArgs: [scope, kind, id],
    );
  }

  @override
  Future<List<SavedWork>> list(String scope, String kind) async {
    final rows = await (await _database()).query(
      'offline_records',
      where: 'scope = ? AND kind = ?',
      whereArgs: [scope, kind],
      orderBy: 'updatedAtMs DESC',
    );
    return rows.map((row) {
      Map<String, dynamic> value;
      try {
        value = _decode(scope, kind, row);
      } catch (_) {
        value = {'unreadable': true};
      }
      return SavedWork(
        row['id'] as String,
        value,
        DateTime.fromMillisecondsSinceEpoch(row['updatedAtMs'] as int),
      );
    }).toList();
  }

  Future<void> close() async {
    final pending = _pending;
    _pending = null;
    if (pending != null) await (await pending).close();
  }
}
