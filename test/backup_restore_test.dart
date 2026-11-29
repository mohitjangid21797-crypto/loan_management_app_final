import 'dart:async';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:loan_management_app/core/theme/app_theme.dart';
import 'package:loan_management_app/data/backup/drive_backup_service.dart';
import 'package:loan_management_app/data/dao/loanwise_dao.dart';
import 'package:loan_management_app/data/dao/user_dao.dart';
import 'package:loan_management_app/data/db/app_database.dart';
import 'package:loan_management_app/data/models/user_db_model.dart';
import 'package:loan_management_app/data/repositories/settings_repository.dart';
import 'package:loan_management_app/domain/models/loan_models.dart';
import 'package:loan_management_app/l10n/app_localizations.dart';
import 'package:loan_management_app/l10n/l10n_delegates.dart';
import 'package:loan_management_app/presentation/providers/app_providers.dart';
import 'package:loan_management_app/presentation/screens/backup/backup_restore_screen.dart';
import 'package:loan_management_app/state/app_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _FakeDriveBackupService extends DriveBackupService {
  _FakeDriveBackupService()
      : super(
          closeDb: () async {},
          reopenDb: () async {},
        );

  int listCalls = 0;
  int backupCalls = 0;
  int restoreCalls = 0;
  int signOutCalls = 0;
  String? lastRestoredFileId;
  List<drive.File> backupsToReturn = [];
  Object? errorToThrow;
  Completer<void>? pendingOperation;

  @override
  Future<List<drive.File>> listBackups() async {
    listCalls++;
    if (pendingOperation != null) {
      await pendingOperation!.future;
    }
    if (errorToThrow != null) throw errorToThrow!;
    return backupsToReturn;
  }

  @override
  Future<void> backup(String password) async {
    backupCalls++;
    if (pendingOperation != null) {
      await pendingOperation!.future;
    }
    if (errorToThrow != null) throw errorToThrow!;
  }

  @override
  Future<void> restore(String fileId, String password) async {
    restoreCalls++;
    lastRestoredFileId = fileId;
    if (pendingOperation != null) {
      await pendingOperation!.future;
    }
    if (errorToThrow != null) throw errorToThrow!;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    if (pendingOperation != null) {
      await pendingOperation!.future;
    }
    if (errorToThrow != null) throw errorToThrow!;
  }
}

void main() {
  group('DriveBackupService Riverpod closeDb & reopenDb', () {
    test('closes database, replaces db file, reopens and refreshes AppState',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('loanwise_db_test');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final livePath = p.join(tempDir.path, 'live.db');
      final backupPath = p.join(tempDir.path, 'restored_source.db');

      final backupDb = await AppDatabase.openAtPath(backupPath, noIsolate: true);
      final now = DateTime.utc(2026, 5, 1);
      await UserDao(backupDb).upsertUser(
        UserDbModel(
          name: 'Restored Lender',
          mobile: '9876543210',
          email: 'restored@example.com',
          createdAt: now.toIso8601String(),
          updatedAt: now.toIso8601String(),
        ),
      );
      await LoanWiseDao(backupDb).upsertCustomer(
        Customer(
          id: 'CUS-1001',
          name: 'Restored Borrower',
          email: '',
          mobile: '9123456789',
          location: 'Pune',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await backupDb.close();

      final liveDb = await AppDatabase.openAtPath(livePath, noIsolate: true);
      await UserDao(liveDb).upsertUser(
        UserDbModel(
          name: 'Original Lender',
          mobile: '9999999999',
          email: 'orig@example.com',
          createdAt: now.toIso8601String(),
          updatedAt: now.toIso8601String(),
        ),
      );

      final appState = AppState(initialSignedIn: true);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(liveDb),
          optionalAppDatabaseProvider.overrideWithValue(liveDb),
          appStateProvider.overrideWith((_) => appState),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(driveBackupServiceProvider);
      await service.closeDb();
      expect(liveDb.isOpen, isFalse);

      await File(backupPath).copy(livePath);

      await service.reopenDb();
      expect(liveDb.isOpen, isTrue);
      expect(appState.profile.name, 'Restored Lender');
      expect(appState.customers.length, 1);
      expect(appState.customers.first.name, 'Restored Borrower');

      await liveDb.close();
    });
  });

  group('BackupRestoreScreen', () {
    testWidgets(
      'does not trigger sign-in on open, validates password, saves last backup, and lists newest first',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final settingsRepo = SharedPreferencesSettingsRepository(prefs);
        final service = _FakeDriveBackupService()
          ..backupsToReturn = [
            drive.File(
              id: 'older',
              name: 'loanwise_1.lmbk',
              createdTime: DateTime.utc(2026, 4, 10, 9, 0),
              size: '2048',
            ),
            drive.File(
              id: 'newer',
              name: 'loanwise_2.lmbk',
              createdTime: DateTime.utc(2026, 5, 10, 14, 30),
              size: '4096',
            ),
          ];
        final appState = AppState(initialSignedIn: true);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appStateProvider.overrideWith((_) => appState),
              driveBackupServiceProvider.overrideWithValue(service),
              settingsRepositoryProvider.overrideWithValue(settingsRepo),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              localizationsDelegates: loanWiseLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: BackupRestoreScreen(appState: appState),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(service.listCalls, 0);
        expect(find.text('Never'), findsOneWidget);

        // Open password dialog and check validation
        await tester.tap(find.byKey(const ValueKey('backup_now_button')));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'If you forget this password, your backup cannot be recovered.',
          ),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const ValueKey('backup_password_field')),
          'short',
        );
        await tester.tap(
          find.byKey(const ValueKey('submit_backup_password_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Password must be at least 8 characters.'),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const ValueKey('backup_password_field')),
          'secret123',
        );
        await tester.enterText(
          find.byKey(const ValueKey('backup_confirm_password_field')),
          'different123',
        );
        await tester.tap(
          find.byKey(const ValueKey('submit_backup_password_button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Passwords do not match.'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('backup_confirm_password_field')),
          'secret123',
        );
        await tester.tap(
          find.byKey(const ValueKey('submit_backup_password_button')),
        );
        await tester.pumpAndSettle();

        expect(service.backupCalls, 1);
        expect(settingsRepo.loadLastBackupAt(), isNotNull);
        expect(find.text('Never'), findsNothing);

        // Show backups
        await tester.ensureVisible(
          find.byKey(const ValueKey('show_backups_button')),
        );
        await tester.tap(find.byKey(const ValueKey('show_backups_button')));
        await tester.pumpAndSettle();

        expect(service.listCalls, 1);
        final newerTop = tester
            .getTopLeft(find.byKey(const ValueKey('backup_item_newer')))
            .dy;
        final olderTop = tester
            .getTopLeft(find.byKey(const ValueKey('backup_item_older')))
            .dy;
        expect(newerTop, lessThan(olderTop));

        // Tap newer backup -> confirm -> enter password -> restore
        await tester.tap(find.byKey(const ValueKey('backup_item_newer')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('confirm_restore_continue_button')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('restore_password_field')),
          'secret123',
        );
        await tester.tap(
          find.byKey(const ValueKey('submit_restore_password_button')),
        );
        await tester.pumpAndSettle();

        expect(service.restoreCalls, 1);
        expect(service.lastRestoredFileId, 'newer');
      },
    );

    testWidgets(
      'handles cancelled sign-in quietly, wrong password & offline errors clearly, and blocks back during busy',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final errors = <FlutterErrorDetails>[];
        final prevOnError = FlutterError.onError;
        FlutterError.onError = (details) {
          errors.add(details);
          prevOnError?.call(details);
        };
        addTearDown(() => FlutterError.onError = prevOnError);

        final service = _FakeDriveBackupService();
        final settingsRepo = InMemorySettingsRepository();
        final appState = AppState(initialSignedIn: true);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appStateProvider.overrideWith((_) => appState),
              driveBackupServiceProvider.overrideWithValue(service),
              settingsRepositoryProvider.overrideWithValue(settingsRepo),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              localizationsDelegates: loanWiseLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.5),
                ),
                child: child!,
              ),
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: FilledButton(
                      key: const ValueKey('open_backup_screen'),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                BackupRestoreScreen(appState: appState),
                          ),
                        );
                      },
                      child: const Text('Open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('open_backup_screen')));
        await tester.pumpAndSettle();

        // 1) Cancelled sign-in handled quietly
        service.errorToThrow = BackupException(
          'Sign-in',
          const GoogleSignInException(
            code: GoogleSignInExceptionCode.canceled,
          ),
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('show_backups_button')),
        );
        await tester.tap(find.byKey(const ValueKey('show_backups_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('backup_error_banner')),
          findsNothing,
        );

        // 2) No internet shows clear message with step
        service.errorToThrow = BackupException(
          'Listing backups',
          const SocketException('Failed host lookup'),
        );
        await tester.tap(find.byKey(const ValueKey('show_backups_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('backup_error_banner')),
          findsOneWidget,
        );
        expect(
          find.textContaining('Listing backups failed: No internet connection'),
          findsOneWidget,
        );

        // 3) Busy state shows progress indicator and blocks PopScope
        service.errorToThrow = null;
        final completer = Completer<void>();
        service.pendingOperation = completer;

        await tester.ensureVisible(
          find.byKey(const ValueKey('show_backups_button')),
        );
        await tester.tap(find.byKey(const ValueKey('show_backups_button')));
        await tester.pump();

        expect(
          find.byKey(const ValueKey('backup_busy_indicator')),
          findsOneWidget,
        );

        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(find.byType(BackupRestoreScreen), findsOneWidget);

        completer.complete();
        service.pendingOperation = null;
        await tester.pumpAndSettle();

        // 4) Wrong password error on restore
        service.backupsToReturn = [
          drive.File(
            id: 'b1',
            name: 'loanwise_1.lmbk',
            createdTime: DateTime.utc(2026, 5, 1),
            size: '1024',
          ),
        ];
        await tester.tap(find.byKey(const ValueKey('refresh_backups_button')));
        await tester.pumpAndSettle();

        service.errorToThrow = BackupException(
          'Decryption (check your password)',
          SecretBoxAuthenticationError(),
        );
        await tester.tap(find.byKey(const ValueKey('backup_item_b1')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('confirm_restore_continue_button')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('restore_password_field')),
          'wrongpass',
        );
        await tester.tap(
          find.byKey(const ValueKey('submit_restore_password_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Wrong password or damaged backup file'),
          findsOneWidget,
        );
        expect(errors, isEmpty);
      },
    );
  });
}
