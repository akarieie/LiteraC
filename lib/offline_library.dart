import 'domain.dart';
import 'local_work.dart';
import 'offline_models.dart';

class DownloadEntry {
  const DownloadEntry(this.id, this.download);
  final String id;
  final OfflineDownload? download;
}

class DownloadLibrary {
  const DownloadLibrary({
    required this.session,
    required this.studentId,
    required this.isActive,
  });
  final WorkSession session;
  final String studentId;
  final bool Function() isActive;

  void _check() {
    if (!isActive()) throw StateError('This account session has ended.');
  }

  OfflineDownload _decode(Map<String, dynamic> data, String id) {
    final d = decodeDownload(data);
    if (d.task.id != id || d.task.studentId != studentId) {
      throw const FormatException('Download does not belong to this account.');
    }
    return d;
  }

  Future<List<DownloadEntry>> list() async {
    _check();
    final records = await session.list('downloads');
    _check();
    return records.map((r) {
      try {
        return DownloadEntry(r.id, _decode(r.value, r.id));
      } catch (_) {
        return DownloadEntry(r.id, null);
      }
    }).toList();
  }

  Future<OfflineDownload> open(String id) async {
    _check();
    final data = await session.read('downloads', id);
    _check();
    if (data == null) throw const FormatException('Download no longer exists.');
    return _decode(data, id);
  }

  Future<void> save(
    OfflineDownload download, {
    bool replaceContent = false,
  }) async {
    _check();
    final data = encodeDownload(download);
    _decode(data, download.task.id);
    final old = await session.read('downloads', download.task.id);
    _check();
    if (old != null &&
        !replaceContent &&
        downloadSignature(_decode(old, download.task.id)) !=
            downloadSignature(download)) {
      throw const FormatException(
        'Content changed. Remove the old download and download again.',
      );
    }
    await session.write('downloads', download.task.id, data);
    _check();
  }

  Future<void> remove(String id) async {
    _check();
    await session.remove('downloads', id);
    _check();
  }

  Future<void> recordReceipt(String id, ReadingResult? result) async {
    final old = await open(id);
    final t = old.task;
    await save(
      OfflineDownload(
        task: ReadingTask(
          t.id,
          t.material,
          t.studentId,
          classId: t.classId,
          dueAt: t.dueAt,
          readAloudMode: t.readAloudMode,
          submitted: true,
        ),
        result: result ?? old.result,
        savedAt: DateTime.now(),
      ),
    );
  }
}
