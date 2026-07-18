import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:health/health.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/models.dart';

class PinService {
  PinService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();
  static const _key = 'waymark.pin.verifier.v1';
  final FlutterSecureStorage _storage;

  Future<bool> get enabled async => await _storage.read(key: _key) != null;
  Future<void> set(String pin) async {
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      throw ArgumentError('PIN must be 4–6 digits.');
    }
    final salt = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    await _storage.write(
      key: _key,
      value: jsonEncode({
        'version': 1,
        'salt': base64Encode(salt),
        'hash': _hash(pin, salt),
      }),
    );
  }

  Future<bool> verify(String pin) async {
    final raw = await _storage.read(key: _key);
    if (raw == null || !RegExp(r'^\d{4,6}$').hasMatch(pin)) return false;
    final value = jsonDecode(raw) as Map<String, Object?>;
    final expected = value['hash']! as String;
    final actual = _hash(pin, base64Decode(value['salt']! as String));
    var difference = expected.length ^ actual.length;
    for (var i = 0; i < min(expected.length, actual.length); i++) {
      difference |= expected.codeUnitAt(i) ^ actual.codeUnitAt(i);
    }
    return difference == 0;
  }

  Future<void> clear() => _storage.delete(key: _key);
  String _hash(String pin, List<int> salt) =>
      sha256.convert([...salt, ...utf8.encode(pin)]).toString();
}

class PinRetryGuard {
  int failures = 0;
  DateTime? lockedUntil;
  bool get locked => lockedUntil?.isAfter(DateTime.now()) ?? false;
  void record(bool success) {
    if (success) {
      failures = 0;
      lockedUntil = null;
      return;
    }
    failures++;
    if (failures >= 5) {
      lockedUntil = DateTime.now().add(
        Duration(seconds: min(300, 30 * (failures - 4))),
      );
    }
  }
}

class WeatherSnapshot {
  const WeatherSnapshot(this.temperatureC, this.code, this.condition);
  final double temperatureC;
  final int code;
  final String condition;
}

class WeatherService {
  WeatherService({
    http.Client? client,
    Future<({double latitude, double longitude})?> Function()? locate,
    this.requestTimeout = const Duration(seconds: 5),
  }) : _client = client ?? http.Client(),
       _locate = locate ?? _currentLocation;
  final http.Client _client;
  final Future<({double latitude, double longitude})?> Function() _locate;
  final Duration requestTimeout;

  static Future<({double latitude, double longitude})?>
  _currentLocation() async {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.low),
    );
    return (latitude: position.latitude, longitude: position.longitude);
  }

  Future<WeatherSnapshot?> current() async {
    final location = await _locate();
    if (location == null) return null;
    final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': location.latitude.toStringAsFixed(2),
      'longitude': location.longitude.toStringAsFixed(2),
      'current': 'temperature_2m,weather_code',
    });
    final response = await _client.get(uri).timeout(requestTimeout);
    if (response.statusCode != 200) {
      throw HttpException('Weather request failed (${response.statusCode}).');
    }
    final current =
        (jsonDecode(response.body) as Map<String, Object?>)['current']
            as Map<String, Object?>;
    final code = (current['weather_code']! as num).toInt();
    return WeatherSnapshot(
      (current['temperature_2m']! as num).toDouble(),
      code,
      _condition(code),
    );
  }

  String _condition(int code) => switch (code) {
    0 => 'Clear',
    1 || 2 => 'Mainly clear',
    3 => 'Overcast',
    45 || 48 => 'Fog',
    >= 51 && <= 67 => 'Rain',
    >= 71 && <= 77 => 'Snow',
    >= 80 && <= 82 => 'Showers',
    >= 95 => 'Thunderstorm',
    _ => 'Mixed weather',
  };
}

class PhotoService {
  PhotoService({
    ImagePicker? picker,
    Future<Directory> Function()? documentsDirectory,
  }) : _picker = picker ?? ImagePicker(),
       _documentsDirectory =
           documentsDirectory ?? getApplicationDocumentsDirectory;
  final ImagePicker _picker;
  final Future<Directory> Function() _documentsDirectory;
  Future<Directory>? _rootDirectory;
  final _resolvedPaths = <String, Future<String>>{};

  Future<Directory> _root() {
    final cached = _rootDirectory;
    if (cached != null) return cached;
    late final Future<Directory> pending;
    pending = () async {
      try {
        final directory = await _documentsDirectory();
        return Directory(path.join(directory.path, 'photos'));
      } on Object {
        if (identical(_rootDirectory, pending)) _rootDirectory = null;
        rethrow;
      }
    }();
    return _rootDirectory = pending;
  }

  Future<List<String>> pick({bool camera = false}) async {
    final files = camera
        ? [?await _picker.pickImage(source: ImageSource.camera)]
        : await _picker.pickMultiImage();
    final root = await _root();
    await root.create(recursive: true);
    final saved = <String>[];
    for (final file in files) {
      final name =
          '${const Uuid().v4()}${path.extension(file.path).toLowerCase()}';
      await File(file.path).copy(path.join(root.path, name));
      saved.add(name);
    }
    return saved;
  }

  Future<String> filePath(String relativePath) {
    if (relativePath.contains('..') || path.isAbsolute(relativePath)) {
      return Future.error(const FormatException('Unsafe photo path.'));
    }
    final cached = _resolvedPaths[relativePath];
    if (cached != null) return cached;
    late final Future<String> pending;
    pending = () async {
      try {
        return path.join((await _root()).path, relativePath);
      } on Object {
        if (identical(_resolvedPaths[relativePath], pending)) {
          _resolvedPaths.remove(relativePath);
        }
        rethrow;
      }
    }();
    return _resolvedPaths[relativePath] = pending;
  }

  Future<void> delete(String relativePath) async {
    final file = File(await filePath(relativePath));
    if (await file.exists()) await file.delete();
  }

  Future<void> clear() async {
    final root = await _root();
    if (await root.exists()) await root.delete(recursive: true);
  }
}

class HealthService {
  HealthService({Health? health}) : _health = health ?? Health();
  final Health _health;
  bool _configured = false;
  List<HealthDataType> get types => [
    HealthDataType.STEPS,
    HealthDataType.ACTIVE_ENERGY_BURNED,
    _health.isDataTypeAvailable(HealthDataType.DISTANCE_DELTA)
        ? HealthDataType.DISTANCE_DELTA
        : HealthDataType.DISTANCE_WALKING_RUNNING,
    HealthDataType.WORKOUT,
  ];
  Future<void> _configure() async {
    if (_configured) return;
    await _health.configure();
    _configured = true;
  }

  Future<bool> authorize() async {
    try {
      await _configure();
      final requestedTypes = types;
      if (await _health.hasPermissions(requestedTypes) == true) return true;
      return await _health.requestAuthorization(requestedTypes);
    } on Object catch (error) {
      debugPrint('Health authorization failed: $error');
      return false;
    }
  }

  Future<HealthSummary?> day(DateTime day) async {
    final start = DateTime(day.year, day.month, day.day);
    try {
      await _configure();
      final points = await _health.getHealthDataFromTypes(
        types: types,
        startTime: start,
        endTime: DateTime(start.year, start.month, start.day + 1),
      );
      return points.isEmpty ? null : _summary(points);
    } on Object catch (error) {
      debugPrint('Health data read failed: $error');
      return null;
    }
  }

  HealthSummary _summary(List<HealthDataPoint> points) {
    num? sum(HealthDataType type) {
      final values = points
          .where((point) => point.type == type)
          .map((point) => point.value)
          .whereType<NumericHealthValue>()
          .map((value) => value.numericValue);
      return values.isEmpty ? null : values.reduce((a, b) => a + b);
    }

    return HealthSummary(
      steps: sum(HealthDataType.STEPS)?.round(),
      activeCalories: sum(HealthDataType.ACTIVE_ENERGY_BURNED)?.toDouble(),
      distanceMeters:
          (sum(HealthDataType.DISTANCE_DELTA) ??
                  sum(HealthDataType.DISTANCE_WALKING_RUNNING))
              ?.toDouble(),
      workouts: points
          .where((point) => point.type == HealthDataType.WORKOUT)
          .length,
    );
  }
}

void hapticSelection() => HapticFeedback.selectionClick();
