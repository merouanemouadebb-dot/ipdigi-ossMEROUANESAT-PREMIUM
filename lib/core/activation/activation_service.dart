import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'activation_config.dart';

class ActivationService {
  final _storage = const FlutterSecureStorage();

  final _dio = Dio(BaseOptions(
    baseUrl: '$activationBaseUrl/functions/v1',
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 20),
    headers: {
      'apikey': activationAnonKey,
      'Authorization': 'Bearer $activationAnonKey',
      'Content-Type': 'application/json',
    },
  ));

  String _hex(int length) {
    final random = Random.secure();
    return List.generate(
      length,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Future<String> deviceId() async {
    var id = await _storage.read(key: 'activation_device_id');
    if (id == null) {
      id = 'MR-${_hex(12).toUpperCase()}';
      await _storage.write(key: 'activation_device_id', value: id);
    }
    return id;
  }

  Future<String> _secret() async {
    var secret = await _storage.read(key: 'activation_device_secret');
    if (secret == null) {
      secret = _hex(32);
      await _storage.write(
        key: 'activation_device_secret',
        value: secret,
      );
    }
    return secret;
  }

  Future<void> register({required bool isTv}) async {
    await _dio.post('/register-device', data: {
      'device_id': await deviceId(),
      'device_secret': await _secret(),
      'device_name': isTv ? 'MEROUANESAT TV' : 'MEROUANESAT MOBILE',
      'device_type': isTv ? 'tv' : 'mobile',
    });
  }

  Future<Map<String, dynamic>> status() async {
    final response = await _dio.post('/device-status', data: {
      'device_id': await deviceId(),
      'device_secret': await _secret(),
    });
    return Map<String, dynamic>.from(response.data as Map);
  }
}
