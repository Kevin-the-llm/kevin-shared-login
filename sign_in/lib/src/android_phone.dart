// What the package asks Android (KevinSignInPlugin.kt).
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'secret_store.dart';
import 'server_cas.dart';

const _channel = MethodChannel('io.github.kevin_the_llm/sign_in');

/// False on the web and in plain tests.
bool get onAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Secrets sealed with a key made in the Android Keystore (Vault.kt).
class VaultSecretStore implements SecretStore {
  const VaultSecretStore();

  @override
  Future<String?> read(String name) => _channel.invokeMethod<String>('readSecret', {'name': name});

  @override
  Future<void> write(String name, String? value) =>
      _channel.invokeMethod<void>('writeSecret', {'name': name, 'value': value});
}

/// The switch "Trust certificates installed on this phone" and, while it is on,
/// the phone's CAs (ServerCa.kt).
Future<ServerCas> readPhoneCas() async {
  final answer = await _channel.invokeMapMethod<String, Object?>('readPhoneCas');
  return ServerCas.fromAndroid(answer!);
}

/// Turns the switch on or off, and reads the result back.
Future<ServerCas> setPhoneCas(bool on) async {
  final answer = await _channel.invokeMapMethod<String, Object?>('usePhoneCas', {'on': on});
  return ServerCas.fromAndroid(answer!);
}
