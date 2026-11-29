import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

const _magic = 'LMBK';
const _version = 1;

Future<SecretKey> _key(String password, List<int> salt) => Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 200000,
      bits: 256,
    ).deriveKeyFromPassword(password: password, nonce: salt);

Future<Uint8List> encryptBackup(Uint8List data, String password) =>
    Isolate.run(() async {
      final random = Random.secure();
      final salt = List<int>.generate(16, (_) => random.nextInt(256));
      final box = await AesGcm.with256bits()
          .encrypt(data, secretKey: await _key(password, salt));
      return Uint8List.fromList([
        ...ascii.encode(_magic),
        _version,
        ...salt,
        ...box.concatenation(),
      ]);
    });

Future<Uint8List> decryptBackup(Uint8List file, String password) =>
    Isolate.run(() async {
      if (file.length < 49 ||
          String.fromCharCodes(file.sublist(0, 4)) != _magic ||
          file[4] != _version) {
        throw const FormatException('Not a supported backup file');
      }
      final box = SecretBox.fromConcatenation(
        file.sublist(21),
        nonceLength: 12,
        macLength: 16,
      );
      final clear = await AesGcm.with256bits().decrypt(
        box,
        secretKey: await _key(password, file.sublist(5, 21)),
      );
      return Uint8List.fromList(clear);
    });