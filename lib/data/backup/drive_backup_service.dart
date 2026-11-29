import 'dart:io';
import 'dart:typed_data';
import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:loan_management_app/data/backup/backup_crypto.dart';
import 'package:loan_management_app/data/db/app_database.dart';
import 'package:sqflite/sqflite.dart';

const _webClientId =
    '781715972528-25h3rdgnv86n8bg8f4p9t1scne72scjg.apps.googleusercontent.com';
const _requiredTables = [
  'users',
  'customers',
  'loans',
  'emis',
  'ledger',
  'documents',
];
const _scopes = [drive.DriveApi.driveAppdataScope];

class BackupException implements Exception {
  BackupException(this.step, this.cause);
  final String step;
  final Object cause;
  @override
  String toString() => '$step failed: $cause';
}

Future<T> _step<T>(String name, Future<T> Function() action) async {
  try {
    return await action();
  } catch (e) {
    throw BackupException(name, e);
  }
}

class DriveBackupService {
  DriveBackupService({required this.closeDb, required this.reopenDb});

  final Future<void> Function() closeDb;
  final Future<void> Function() reopenDb;
  static Future<void>? _init;

  Future<void> _ensureInitialized() async {
    final future = _init ??= GoogleSignIn.instance.initialize(
      serverClientId: _webClientId,
    );
    try {
      await future;
    } catch (_) {
      if (identical(_init, future)) {
        _init = null;
      }
      rethrow;
    }
  }

  Future<drive.DriveApi> _api() => _step('Sign-in', () async {
        final google = GoogleSignIn.instance;
        await _ensureInitialized();
        final user = await google.attemptLightweightAuthentication() ??
            await google.authenticate();
        final auth =
            await user.authorizationClient.authorizationForScopes(_scopes) ??
                await user.authorizationClient.authorizeScopes(_scopes);
        return drive.DriveApi(auth.authClient(scopes: _scopes));
      });

  Future<String> _dbPath() => AppDatabase.defaultDatabasePath();

  Future<List<drive.File>> _list(drive.DriveApi api) async {
    final result = await api.files.list(
      spaces: 'appDataFolder',
      orderBy: 'createdTime desc',
      $fields: 'files(id,name,createdTime,size)',
    );
    return result.files ?? [];
  }

  Future<List<drive.File>> listBackups() async {
    final api = await _api();
    return _step('Listing backups', () => _list(api));
  }

  Future<void> backup(String password) async {
    final api = await _api();
    final bytes = await _step('Reading database', () async {
      final file = File(await _dbPath());
      await closeDb();
      try {
        return await file.readAsBytes();
      } finally {
        await reopenDb();
      }
    });
    final encrypted =
        await _step('Encryption', () => encryptBackup(bytes, password));
    await _step('Upload', () async {
      await api.files.create(
        drive.File(
          name: 'loanwise_${DateTime.now().millisecondsSinceEpoch}.lmbk',
          parents: ['appDataFolder'],
        ),
        uploadMedia:
            drive.Media(Stream.value(encrypted), encrypted.length),
      );
    });
    await _step('Removing old backups', () async {
      for (final old in (await _list(api)).skip(5)) {
        await api.files.delete(old.id!);
      }
    });
  }

  Future<void> restore(String fileId, String password) async {
    final api = await _api();
    final encrypted = await _step('Download', () async {
      final media = await api.files.get(
        fileId,
        downloadOptions: drive.DownloadOptions.fullMedia,
      ) as drive.Media;
      final bytes = BytesBuilder();
      await media.stream.forEach(bytes.add);
      return bytes.takeBytes();
    });
    final data = await _step(
      'Decryption (check your password)',
      () => decryptBackup(encrypted, password),
    );

    final path = await _dbPath();
    final temp = File('$path.restore');
    final old = File('$path.bak');
    try {
      await _step('Checking backup', () async {
        await temp.writeAsBytes(data, flush: true);
        await _validate(temp.path);
      });
      await _step('Replacing database', () async {
        await closeDb();
        final current = File(path);
        var moved = false;
        try {
          if (await current.exists()) {
            await current.rename(old.path);
            moved = true;
          }
          for (final suffix in ['-wal', '-shm', '-journal']) {
            final side = File('$path$suffix');
            if (await side.exists()) await side.delete();
          }
          await temp.rename(path);
          await reopenDb();
        } catch (_) {
          if (moved) {
            await closeDb();
            if (await old.exists()) {
              await old.rename(path);
            }
          }
          await reopenDb();
          rethrow;
        }
        if (await old.exists()) await old.delete();
      });
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<void> _validate(String path) async {
    final db = await openReadOnlyDatabase(path, singleInstance: false);
    try {
      final check = await db.rawQuery('PRAGMA integrity_check');
      if (check.first.values.first != 'ok') {
        throw const FormatException('Database is damaged');
      }
      final rows = await db.query('sqlite_master', columns: ['name']);
      final names = rows.map((r) => r['name']).toSet();
      if (!_requiredTables.every(names.contains)) {
        throw const FormatException('Not a LoanWise database');
      }
    } finally {
      await db.close();
    }
  }

  Future<void> signOut() async {
    await _step('Sign-out', () async {
      await _ensureInitialized();
      await GoogleSignIn.instance.signOut();
    });
  }
}