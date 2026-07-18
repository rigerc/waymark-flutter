import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../repositories/backup_repository.dart';

class ArchiveService {
  ArchiveService(
    this.backups, {
    Future<Directory> Function()? documentsDirectory,
    Future<Directory> Function()? temporaryDirectory,
  }) : _documentsDirectory =
           documentsDirectory ?? getApplicationDocumentsDirectory,
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory;

  static const _maxFiles = 5000;
  static const _maxManifestBytes = 16 * 1024 * 1024;
  static const _maxExportBytes = 64 * 1024 * 1024;
  static const _maxCompressedBytes = 256 * 1024 * 1024;
  static const _maxExpandedBytes = 1024 * 1024 * 1024;

  final BackupRepository backups;
  final Future<Directory> Function() _documentsDirectory;
  final Future<Directory> Function() _temporaryDirectory;

  Future<File> create() async {
    final data = await backups.export();
    final photoMetadata = <String, Object?>{};
    final photoSources = <String, File>{};
    final documents = await _documentsDirectory();
    final photoRoot = Directory(path.join(documents.path, 'photos'));
    var expandedBytes = 0;
    for (final entryValue in data['entries']! as List<Object?>) {
      final entry = entryValue! as Map<String, Object?>;
      final includedPhotos = <Object?>[];
      for (final photoValue in entry['photos']! as List<Object?>) {
        final photo = photoValue! as Map<String, Object?>;
        final relative = photo['relative_path']! as String;
        if (!isSafeArchivePath(relative)) {
          throw const FormatException('Backup contains an unsafe photo path.');
        }
        final file = File(path.join(photoRoot.path, relative));
        if (!await file.exists()) continue;
        if (photoSources.containsKey(relative)) {
          throw const FormatException('Backup contains duplicate photo paths.');
        }
        final size = await file.length();
        expandedBytes += size;
        if (photoSources.length + 2 > _maxFiles ||
            expandedBytes > _maxExpandedBytes) {
          throw const FormatException('Backup is too large to export safely.');
        }
        includedPhotos.add(photo);
        photoSources[relative] = file;
        photoMetadata[relative] = {
          'size': size,
          'sha256': (await sha256.bind(file.openRead()).first).toString(),
        };
      }
      entry['photos'] = includedPhotos;
    }
    final manifestBytes = utf8.encode(
      jsonEncode({
        'format': 'waymark-photo-archive',
        'version': 2,
        'exportedAt': data['exportedAt'],
        'files': photoMetadata,
        'data': data,
      }),
    );
    if (manifestBytes.length > _maxManifestBytes ||
        expandedBytes + manifestBytes.length > _maxExpandedBytes) {
      throw const FormatException('Backup is too large to export safely.');
    }

    final output = File(
      path.join(
        (await _temporaryDirectory()).path,
        'waymark-backup-${DateTime.now().toIso8601String().substring(0, 10)}.zip',
      ),
    );
    await output.parent.create(recursive: true);
    final encoder = ZipFileEncoder();
    var opened = false;
    try {
      encoder.create(output.path);
      opened = true;
      for (final source in photoSources.entries) {
        await encoder.addFile(source.value, source.key);
      }
      encoder.addArchiveFile(ArchiveFile.bytes('manifest.json', manifestBytes));
      await encoder.close();
      opened = false;
      if (await output.length() > _maxExportBytes) {
        throw const FormatException('Backup is too large to export safely.');
      }
      return output;
    } on Object {
      if (opened) {
        try {
          await encoder.close();
        } on Object {
          // Preserve the original export failure.
        }
      }
      if (await output.exists()) await output.delete();
      rethrow;
    }
  }

  Future<BackupImportSummary> import(File file) async {
    final compressedBytes = await file.length();
    if (compressedBytes > _maxCompressedBytes) {
      throw const FormatException('Archive is too large.');
    }
    await _preflightZip(file, compressedBytes);
    final input = InputFileStream(file.path);
    try {
      final decoder = ZipDecoder();
      final archive = decoder.decodeStream(input);
      final headers = decoder.directory.fileHeaders;
      final names = <String>{};
      if (headers.length > _maxFiles ||
          headers.any((header) => !names.add(header.filename)) ||
          headers.fold<int>(
                0,
                (total, header) => total + header.uncompressedSize,
              ) >
              _maxExpandedBytes) {
        throw const FormatException('Archive is too large or has duplicates.');
      }
      final files = archive.where((item) => item.isFile).toList();
      final manifestFile = archive.findFile('manifest.json');
      if (manifestFile == null ||
          !manifestFile.isFile ||
          manifestFile.size > _maxManifestBytes) {
        throw const FormatException('Archive is missing a valid manifest.');
      }
      final manifestBytes = _readBounded(manifestFile, _maxManifestBytes);
      final manifestValue = jsonDecode(utf8.decode(manifestBytes));
      if (manifestValue is! Map) {
        throw const FormatException('Archive manifest is invalid.');
      }
      final manifest = Map<String, Object?>.from(manifestValue);
      if (manifest['format'] != 'waymark-photo-archive' ||
          manifest['version'] != 2 ||
          manifest['data'] is! Map) {
        throw const FormatException('Unsupported Waymark photo archive.');
      }
      final data = Map<String, Object?>.from(manifest['data']! as Map);
      final expectedPaths = _photoPaths(data);
      final archiveFiles = <String, ArchiveFile>{};
      for (final item in files) {
        if (item.name == 'manifest.json') continue;
        if (!isSafeArchivePath(item.name)) {
          throw const FormatException('Archive contains an unsafe path.');
        }
        archiveFiles[item.name] = item;
      }
      if (archiveFiles.keys.any((name) => !expectedPaths.contains(name)) ||
          expectedPaths.any((name) => !archiveFiles.containsKey(name))) {
        throw const FormatException(
          'Archive photo files do not match manifest.',
        );
      }
      final metadata = _fileMetadata(manifest['files'], archiveFiles);
      final installPaths = await backups.photoPathsForArchiveImport(data);

      final temporary = await _temporaryDirectory();
      final staged = Directory(
        path.join(
          temporary.path,
          'waymark-import-${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      final rollback = Directory('${staged.path}-rollback');
      final documents = await _documentsDirectory();
      final photoRoot = Directory(path.join(documents.path, 'photos'));
      await staged.create(recursive: true);
      await rollback.create(recursive: true);
      final newlyCreated = <String>{};
      try {
        var expandedBytes = manifestBytes.length;
        for (final relative in installPaths) {
          final target = File(path.join(staged.path, relative));
          await target.parent.create(recursive: true);
          final extracted = await _extractBounded(
            archiveFiles[relative]!,
            target,
            _maxExpandedBytes - expandedBytes,
          );
          expandedBytes += extracted.size;
          final expected = metadata?[relative];
          if (expected != null &&
              (expected.size != extracted.size ||
                  expected.hash != extracted.hash)) {
            throw const FormatException(
              'Archive contains a corrupt photo file.',
            );
          }
          final live = File(path.join(photoRoot.path, relative));
          if (await live.exists() &&
              (await sha256.bind(live.openRead()).first).toString() !=
                  extracted.hash) {
            throw const FormatException(
              'Backup photo conflicts with an existing local file.',
            );
          }
        }
        await photoRoot.create(recursive: true);
        for (final relative in installPaths) {
          final target = File(path.join(photoRoot.path, relative));
          final original = File(path.join(rollback.path, relative));
          if (await target.exists()) {
            await original.parent.create(recursive: true);
            await target.copy(original.path);
          } else {
            newlyCreated.add(relative);
          }
          await target.parent.create(recursive: true);
          await File(path.join(staged.path, relative)).copy(target.path);
        }
        return await backups.import(data);
      } on Object {
        for (final relative in installPaths) {
          final target = File(path.join(photoRoot.path, relative));
          final original = File(path.join(rollback.path, relative));
          if (await original.exists()) {
            await original.copy(target.path);
          } else if (newlyCreated.contains(relative) && await target.exists()) {
            await target.delete();
          }
        }
        rethrow;
      } finally {
        if (await staged.exists()) await staged.delete(recursive: true);
        if (await rollback.exists()) await rollback.delete(recursive: true);
      }
    } finally {
      await input.close();
    }
  }
}

Future<void> _preflightZip(File file, int fileLength) async {
  const endRecordSize = 22;
  const maxEndSearch = endRecordSize + 0xffff;
  if (fileLength < endRecordSize) {
    throw const FormatException('Archive is invalid.');
  }
  final handle = await file.open();
  try {
    final tailLength = fileLength < maxEndSearch ? fileLength : maxEndSearch;
    await handle.setPosition(fileLength - tailLength);
    final tail = await handle.read(tailLength);
    var endOffset = -1;
    for (var offset = tail.length - endRecordSize; offset >= 0; offset--) {
      if (_uint32(tail, offset) == 0x06054b50 &&
          offset + endRecordSize + _uint16(tail, offset + 20) == tail.length) {
        endOffset = offset;
        break;
      }
    }
    if (endOffset < 0 ||
        _uint16(tail, endOffset + 4) != 0 ||
        _uint16(tail, endOffset + 6) != 0) {
      throw const FormatException('Archive is invalid.');
    }
    final entriesOnDisk = _uint16(tail, endOffset + 8);
    final entryCount = _uint16(tail, endOffset + 10);
    final directorySize = _uint32(tail, endOffset + 12);
    final directoryOffset = _uint32(tail, endOffset + 16);
    final endRecordPosition = fileLength - tailLength + endOffset;
    if (entryCount == 0xffff ||
        directorySize == 0xffffffff ||
        directoryOffset == 0xffffffff ||
        entriesOnDisk != entryCount ||
        entryCount > ArchiveService._maxFiles ||
        directoryOffset + directorySize > endRecordPosition) {
      throw const FormatException('Archive is too large or unsupported.');
    }

    await handle.setPosition(directoryOffset);
    final names = <String>{};
    var expandedBytes = 0;
    for (var index = 0; index < entryCount; index++) {
      final header = await handle.read(46);
      if (header.length != 46 || _uint32(header, 0) != 0x02014b50) {
        throw const FormatException('Archive directory is invalid.');
      }
      final nameLength = _uint16(header, 28);
      final extraLength = _uint16(header, 30);
      final commentLength = _uint16(header, 32);
      final localHeaderOffset = _uint32(header, 42);
      final nameBytes = await handle.read(nameLength);
      if (nameBytes.length != nameLength ||
          localHeaderOffset >= directoryOffset) {
        throw const FormatException('Archive directory is invalid.');
      }
      final name = utf8.decode(nameBytes);
      if (name.isEmpty || !names.add(name)) {
        throw const FormatException('Archive contains duplicate paths.');
      }
      final versionMadeBy = _uint16(header, 4);
      final mode = _uint32(header, 38) >> 16;
      if (versionMadeBy >> 8 == 3 && mode & 0xf000 == 0xa000) {
        throw const FormatException('Archive symbolic links are not allowed.');
      }
      expandedBytes += _uint32(header, 24);
      if (expandedBytes > ArchiveService._maxExpandedBytes) {
        throw const FormatException('Archive is too large.');
      }
      final next = await handle.position() + extraLength + commentLength;
      if (next > directoryOffset + directorySize) {
        throw const FormatException('Archive directory is invalid.');
      }
      await handle.setPosition(next);
    }
    if (await handle.position() != directoryOffset + directorySize) {
      throw const FormatException('Archive directory is invalid.');
    }
  } finally {
    await handle.close();
  }
}

int _uint16(Uint8List bytes, int offset) =>
    bytes[offset] | bytes[offset + 1] << 8;

int _uint32(Uint8List bytes, int offset) =>
    _uint16(bytes, offset) | _uint16(bytes, offset + 2) << 16;

Set<String> _photoPaths(Map<String, Object?> data) {
  final entries = data['entries'];
  if (entries is! List) {
    throw const FormatException('Archive entries are invalid.');
  }
  final paths = <String>{};
  for (final entryValue in entries) {
    if (entryValue is! Map) {
      throw const FormatException('Archive entry is invalid.');
    }
    final photos = entryValue['photos'];
    if (photos == null) continue;
    if (photos is! List) {
      throw const FormatException('Archive photos are invalid.');
    }
    for (final photoValue in photos) {
      if (photoValue is! Map || photoValue['relative_path'] is! String) {
        throw const FormatException('Archive photo is invalid.');
      }
      final relative = photoValue['relative_path']! as String;
      if (!isSafeArchivePath(relative) || !paths.add(relative)) {
        throw const FormatException('Archive contains an unsafe photo path.');
      }
    }
  }
  return paths;
}

Map<String, ({int size, String hash})>? _fileMetadata(
  Object? value,
  Map<String, ArchiveFile> archiveFiles,
) {
  if (value == null) return null; // Legacy v2 archives did not include hashes.
  if (value is! Map || value.length != archiveFiles.length) {
    throw const FormatException('Archive file metadata is invalid.');
  }
  final result = <String, ({int size, String hash})>{};
  for (final entry in value.entries) {
    if (entry.key is! String || entry.value is! Map) {
      throw const FormatException('Archive file metadata is invalid.');
    }
    final metadata = entry.value! as Map;
    final size = metadata['size'];
    final hash = metadata['sha256'];
    if (!archiveFiles.containsKey(entry.key) ||
        size is! int ||
        size < 0 ||
        hash is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
      throw const FormatException('Archive file metadata is invalid.');
    }
    result[entry.key! as String] = (size: size, hash: hash);
  }
  return result;
}

Uint8List _readBounded(ArchiveFile file, int maxBytes) {
  final memory = OutputMemoryStream();
  final output = _BoundedOutputStream(memory, maxBytes);
  file.writeContent(output);
  return output.getBytes();
}

Future<({int size, String hash})> _extractBounded(
  ArchiveFile archiveFile,
  File target,
  int maxBytes,
) async {
  final fileOutput = OutputFileStream(target.path);
  final output = _BoundedOutputStream(fileOutput, maxBytes);
  try {
    archiveFile.writeContent(output);
  } finally {
    output.closeSync();
  }
  return (
    size: output.length,
    hash: (await sha256.bind(target.openRead()).first).toString(),
  );
}

class _BoundedOutputStream extends OutputStream {
  _BoundedOutputStream(this._delegate, this.maxBytes)
    : super(byteOrder: _delegate.byteOrder);

  final OutputStream _delegate;
  final int maxBytes;

  @override
  int get length => _delegate.length;

  void _ensure(int count) {
    if (count < 0 || length + count > maxBytes) {
      throw const FormatException('Archive is too large.');
    }
  }

  @override
  void writeByte(int value) {
    _ensure(1);
    _delegate.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final count = length ?? bytes.length;
    _ensure(count);
    _delegate.writeBytes(bytes, length: count);
  }

  @override
  void writeStream(InputStream stream) {
    const chunkSize = 1024 * 1024;
    while (!stream.isEOS) {
      final count = stream.length < chunkSize ? stream.length : chunkSize;
      writeBytes(stream.readBytes(count).toUint8List());
    }
  }

  @override
  void clear() => _delegate.clear();

  @override
  void flush() => _delegate.flush();

  @override
  Future<void> close() => _delegate.close();

  @override
  void closeSync() => _delegate.closeSync();

  @override
  Uint8List subset(int start, [int? end]) => _delegate.subset(start, end);
}

bool isSafeArchivePath(String value) =>
    value.isNotEmpty &&
    !path.isAbsolute(value) &&
    !value.split(RegExp(r'[/\\]')).contains('..');
