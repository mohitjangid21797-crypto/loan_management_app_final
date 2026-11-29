import 'dart:async';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:loan_management_app/core/theme/app_theme.dart';
import 'package:loan_management_app/core/utils/date_utils.dart';
import 'package:loan_management_app/data/backup/drive_backup_service.dart';
import 'package:loan_management_app/data/repositories/settings_repository.dart';
import 'package:loan_management_app/l10n/app_localizations.dart';
import 'package:loan_management_app/presentation/providers/app_providers.dart';
import 'package:loan_management_app/presentation/widgets/common/fintech_ui.dart';
import 'package:loan_management_app/state/app_state.dart';
import 'package:material_ui/material_ui.dart';

class BackupRestoreScreen extends ConsumerStatefulWidget {
  const BackupRestoreScreen({
    super.key,
    required this.appState,
    this.driveBackupServiceOverride,
    this.settingsRepositoryOverride,
  });

  final AppState appState;
  final DriveBackupService? driveBackupServiceOverride;
  final SettingsRepository? settingsRepositoryOverride;

  @override
  ConsumerState<BackupRestoreScreen> createState() =>
      _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends ConsumerState<BackupRestoreScreen> {
  DateTime? _lastBackupAt;
  List<drive.File> _backups = const [];
  bool _hasLoadedBackups = false;
  bool _isBusy = false;
  String? _busyMessage;
  String? _errorMessage;

  DriveBackupService get _backupService =>
      widget.driveBackupServiceOverride ?? ref.read(driveBackupServiceProvider);

  SettingsRepository get _settingsRepository =>
      widget.settingsRepositoryOverride ?? ref.read(settingsRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _lastBackupAt = _settingsRepository.loadLastBackupAt();
  }

  bool _isCancelledSignIn(Object error) {
    final root = error is BackupException ? error.cause : error;
    return root is GoogleSignInException &&
        root.code == GoogleSignInExceptionCode.canceled;
  }

  bool _isWrongPasswordError(Object cause) {
    return cause is SecretBoxAuthenticationError;
  }

  bool _isNetworkError(Object cause) {
    if (cause is SocketException ||
        cause is HttpException ||
        cause is HandshakeException ||
        cause is TimeoutException) {
      return true;
    }
    final text = cause.toString().toLowerCase();
    return text.contains('socketexception') ||
        text.contains('failed host lookup') ||
        text.contains('network is unreachable') ||
        text.contains('connection refused') ||
        text.contains('connection reset') ||
        text.contains('connection closed') ||
        text.contains('network_error') ||
        text.contains('no address associated with hostname') ||
        text.contains('clientexception');
  }

  String _formatErrorMessage(
    AppLocalizations l10n,
    Object error,
    String fallbackStep,
  ) {
    final step = error is BackupException ? error.step : fallbackStep;
    final cause = error is BackupException ? error.cause : error;
    if (_isWrongPasswordError(cause)) {
      return l10n.backupStepWrongPasswordError(step);
    }
    if (_isNetworkError(cause)) {
      return l10n.backupStepNoInternetError(step);
    }
    return l10n.backupStepFailedError(step);
  }

  String _formatTimestamp(DateTime dateTime, String languageCode) {
    return LoanDateUtils.formatFullMonthDateTime(
      dateTime.toLocal(),
      languageCode,
    );
  }

  String _formatFileSize(AppLocalizations l10n, String? rawSize) {
    final bytes = int.tryParse(rawSize ?? '');
    if (bytes == null || bytes < 0) {
      return l10n.backupSizeBytes(0);
    }
    if (bytes < 1024) {
      return l10n.backupSizeBytes(bytes);
    }
    if (bytes < 1024 * 1024) {
      return l10n.backupSizeKb((bytes / 1024).toStringAsFixed(1));
    }
    return l10n.backupSizeMb((bytes / (1024 * 1024)).toStringAsFixed(2));
  }

  List<drive.File> _sortNewestFirst(List<drive.File> files) {
    final sorted = List<drive.File>.from(files);
    sorted.sort((a, b) {
      final aTime =
          a.createdTime ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      final bTime =
          b.createdTime ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      return bTime.compareTo(aTime);
    });
    return sorted;
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(message),
        ),
      );
  }

  Future<void> _onBackupNowPressed() async {
    if (_isBusy) return;
    final l10n = AppLocalizations.of(context);
    final password = await showDialog<String>(
      context: context,
      builder: (_) => const _CreateBackupPasswordDialog(),
    );
    if (!mounted || password == null) return;

    setState(() {
      _isBusy = true;
      _busyMessage = l10n.backupBusyBackingUp;
      _errorMessage = null;
    });

    try {
      await _backupService.backup(password);
      final now = DateTime.now();
      await _settingsRepository.saveLastBackupAt(now);
      if (!mounted) return;
      setState(() {
        _lastBackupAt = now.toLocal();
      });
      if (_hasLoadedBackups) {
        try {
          final updated = await _backupService.listBackups();
          if (!mounted) return;
          setState(() {
            _backups = _sortNewestFirst(updated);
          });
        } catch (_) {
          // Keep existing list if optional post-backup refresh fails.
        }
      }
      if (!mounted) return;
      _showSnackBar(l10n.driveBackupSuccessMessage);
    } catch (e) {
      if (!mounted) return;
      if (!_isCancelledSignIn(e)) {
        setState(() {
          _errorMessage = _formatErrorMessage(l10n, e, l10n.backupNowButton);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _busyMessage = null;
        });
      }
    }
  }

  Future<void> _loadBackups() async {
    if (_isBusy) return;
    final l10n = AppLocalizations.of(context);

    setState(() {
      _isBusy = true;
      _busyMessage = l10n.backupBusyLoadingList;
      _errorMessage = null;
    });

    try {
      final files = await _backupService.listBackups();
      if (!mounted) return;
      setState(() {
        _backups = _sortNewestFirst(files);
        _hasLoadedBackups = true;
      });
    } catch (e) {
      if (!mounted) return;
      if (!_isCancelledSignIn(e)) {
        setState(() {
          _errorMessage = _formatErrorMessage(
            l10n,
            e,
            l10n.driveBackupsHeading,
          );
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _busyMessage = null;
        });
      }
    }
  }

  Future<void> _onBackupTapped(drive.File file) async {
    if (_isBusy) return;
    final fileId = file.id;
    if (fileId == null || fileId.isEmpty) return;

    final l10n = AppLocalizations.of(context);
    final colors = context.lwColors;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.restoreConfirmTitle),
        content: SingleChildScrollView(
          child: Text(l10n.restoreConfirmMessage),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancelAction),
          ),
          FilledButton(
            key: const ValueKey('confirm_restore_continue_button'),
            style: FilledButton.styleFrom(
              backgroundColor: colors.danger,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.continueAction),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    final password = await showDialog<String>(
      context: context,
      builder: (_) => const _RestorePasswordDialog(),
    );
    if (!mounted || password == null) return;

    setState(() {
      _isBusy = true;
      _busyMessage = l10n.backupBusyRestoring;
      _errorMessage = null;
    });

    try {
      await _backupService.restore(fileId, password);
      if (!mounted) return;
      _showSnackBar(l10n.driveRestoreSuccessMessage);
    } catch (e) {
      if (!mounted) return;
      if (!_isCancelledSignIn(e)) {
        setState(() {
          _errorMessage = _formatErrorMessage(l10n, e, l10n.restoreAction);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _busyMessage = null;
        });
      }
    }
  }

  Future<void> _onSignOutPressed() async {
    if (_isBusy) return;
    final l10n = AppLocalizations.of(context);

    setState(() {
      _isBusy = true;
      _busyMessage = l10n.backupBusySigningOut;
      _errorMessage = null;
    });

    try {
      await _backupService.signOut();
      if (!mounted) return;
      setState(() {
        _backups = const [];
        _hasLoadedBackups = false;
      });
      _showSnackBar(l10n.driveSignedOutMessage);
    } catch (e) {
      if (!mounted) return;
      if (!_isCancelledSignIn(e)) {
        setState(() {
          _errorMessage = _formatErrorMessage(
            l10n,
            e,
            l10n.driveSignOutButton,
          );
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _busyMessage = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lwColors;
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final languageCode = Localizations.localeOf(context).languageCode;
    final canPopRoute = Navigator.of(context).canPop();

    return PopScope(
      canPop: !_isBusy,
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          automaticallyImplyLeading: !_isBusy,
          leading: (_isBusy && canPopRoute)
              ? IconButton(
                  onPressed: null,
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  icon: const Icon(Icons.arrow_back_rounded),
                )
              : null,
          title: Text(l10n.backupTitle),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              FintechHeroBanner(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.shield_outlined,
                        color: Colors.white,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        l10n.driveBackupExplanation,
                        style: textTheme.bodyMedium?.copyWith(
                          color: Colors.white.withValues(alpha: 0.94),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_isBusy) ...[
                const SizedBox(height: 16),
                FintechSurfaceCard(
                  key: const ValueKey('backup_busy_indicator'),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const LinearProgressIndicator(),
                      if (_busyMessage != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          _busyMessage!,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (_errorMessage != null) ...[
                const SizedBox(height: 16),
                FintechErrorBanner(
                  key: const ValueKey('backup_error_banner'),
                  message: _errorMessage!,
                ),
              ],
              const SizedBox(height: 16),
              FintechSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FintechSectionHeader(
                      title: l10n.drawerBackupRestore,
                      icon: Icons.cloud_upload_outlined,
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: colors.fieldFill,
                        borderRadius: BorderRadius.circular(AppRadius.field),
                        border: Border.all(color: colors.fieldBorder),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.history_rounded,
                            size: 20,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.lastBackupLabel,
                                  style: textTheme.bodySmall,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _lastBackupAt != null
                                      ? _formatTimestamp(
                                          _lastBackupAt!,
                                          languageCode,
                                        )
                                      : l10n.lastBackupNever,
                                  key: const ValueKey('last_backup_value'),
                                  style: textTheme.titleSmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      key: const ValueKey('backup_now_button'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        backgroundColor: colors.primary,
                      ),
                      onPressed: _isBusy ? null : _onBackupNowPressed,
                      icon: const Icon(Icons.backup_rounded),
                      label: Text(l10n.backupNowButton),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      key: const ValueKey('drive_sign_out_button'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: _isBusy ? null : _onSignOutPressed,
                      icon: const Icon(Icons.logout_rounded),
                      label: Text(l10n.driveSignOutButton),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FintechSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FintechSectionHeader(
                      title: l10n.driveBackupsHeading,
                      icon: Icons.cloud_done_outlined,
                      trailing: _hasLoadedBackups
                          ? IconButton(
                              key: const ValueKey('refresh_backups_button'),
                              tooltip: l10n.refreshBackupsTooltip,
                              onPressed: _isBusy ? null : _loadBackups,
                              icon: Icon(
                                Icons.refresh_rounded,
                                color: colors.primary,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(height: 14),
                    if (!_hasLoadedBackups) ...[
                      Text(
                        l10n.tapShowBackupsPrompt,
                        style: textTheme.bodyMedium?.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        key: const ValueKey('show_backups_button'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                        ),
                        onPressed: _isBusy ? null : _loadBackups,
                        icon: const Icon(Icons.cloud_download_outlined),
                        label: Text(l10n.showBackupsButton),
                      ),
                    ] else if (_backups.isEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: colors.fieldFill,
                          borderRadius: BorderRadius.circular(AppRadius.field),
                          border: Border.all(color: colors.fieldBorder),
                        ),
                        child: Column(
                          children: [
                            Icon(
                              Icons.cloud_off_outlined,
                              size: 32,
                              color: colors.textMuted,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              l10n.noDriveBackupsFound,
                              textAlign: TextAlign.center,
                              style: textTheme.bodyMedium?.copyWith(
                                color: colors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      for (int i = 0; i < _backups.length; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        _BackupListItem(
                          key: ValueKey('backup_item_${_backups[i].id ?? i}'),
                          title: _backups[i].createdTime != null
                              ? _formatTimestamp(
                                  _backups[i].createdTime!,
                                  languageCode,
                                )
                              : (_backups[i].name ?? l10n.backupTitle),
                          sizeLabel: _formatFileSize(l10n, _backups[i].size),
                          enabled: !_isBusy,
                          onTap: () => _onBackupTapped(_backups[i]),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BackupListItem extends StatelessWidget {
  const _BackupListItem({
    super.key,
    required this.title,
    required this.sizeLabel,
    required this.enabled,
    required this.onTap,
  });

  final String title;
  final String sizeLabel;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.lwColors;
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: colors.fieldFill,
      borderRadius: BorderRadius.circular(AppRadius.tile),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.tile),
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.tile),
            border: Border.all(color: colors.fieldBorder),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.lock_outline_rounded,
                  size: 20,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sizeLabel,
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.restore_rounded,
                color: enabled ? colors.primary : colors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreateBackupPasswordDialog extends StatefulWidget {
  const _CreateBackupPasswordDialog();

  @override
  State<_CreateBackupPasswordDialog> createState() =>
      _CreateBackupPasswordDialogState();
}

class _CreateBackupPasswordDialogState
    extends State<_CreateBackupPasswordDialog> {
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  String? _errorText;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = AppLocalizations.of(context);
    final password = _passwordController.text;
    final confirm = _confirmController.text;

    if (password.length < 8) {
      setState(() => _errorText = l10n.passwordMinLengthError);
      return;
    }
    if (password != confirm) {
      setState(() => _errorText = l10n.passwordMismatchError);
      return;
    }
    Navigator.of(context).pop(password);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.lwColors;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      title: Text(l10n.backupPasswordDialogTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppRadius.field),
                border: Border.all(
                  color: colors.warning.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 20,
                    color: colors.warning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.backupPasswordWarning,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('backup_password_field'),
              controller: _passwordController,
              obscureText: _obscurePassword,
              enableSuggestions: false,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.passwordLabel,
                suffixIcon: IconButton(
                  key: const ValueKey('backup_password_toggle'),
                  tooltip: _obscurePassword
                      ? l10n.showPasswordTooltip
                      : l10n.hidePasswordTooltip,
                  onPressed: () {
                    setState(() => _obscurePassword = !_obscurePassword);
                  },
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('backup_confirm_password_field'),
              controller: _confirmController,
              obscureText: _obscureConfirm,
              enableSuggestions: false,
              autocorrect: false,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: l10n.confirmPasswordLabel,
                suffixIcon: IconButton(
                  key: const ValueKey('backup_confirm_password_toggle'),
                  tooltip: _obscureConfirm
                      ? l10n.showPasswordTooltip
                      : l10n.hidePasswordTooltip,
                  onPressed: () {
                    setState(() => _obscureConfirm = !_obscureConfirm);
                  },
                  icon: Icon(
                    _obscureConfirm
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 12),
              FintechErrorBanner(message: _errorText!),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancelAction),
        ),
        FilledButton(
          key: const ValueKey('submit_backup_password_button'),
          style: FilledButton.styleFrom(backgroundColor: colors.primary),
          onPressed: _submit,
          child: Text(l10n.startBackupAction),
        ),
      ],
    );
  }
}

class _RestorePasswordDialog extends StatefulWidget {
  const _RestorePasswordDialog();

  @override
  State<_RestorePasswordDialog> createState() => _RestorePasswordDialogState();
}

class _RestorePasswordDialogState extends State<_RestorePasswordDialog> {
  final TextEditingController _passwordController = TextEditingController();
  bool _obscurePassword = true;
  String? _errorText;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = AppLocalizations.of(context);
    final password = _passwordController.text;
    if (password.isEmpty) {
      setState(() => _errorText = l10n.passwordRequiredError);
      return;
    }
    Navigator.of(context).pop(password);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.lwColors;

    return AlertDialog(
      title: Text(l10n.restorePasswordDialogTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('restore_password_field'),
              controller: _passwordController,
              obscureText: _obscurePassword,
              enableSuggestions: false,
              autocorrect: false,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: l10n.passwordLabel,
                suffixIcon: IconButton(
                  key: const ValueKey('restore_password_toggle'),
                  tooltip: _obscurePassword
                      ? l10n.showPasswordTooltip
                      : l10n.hidePasswordTooltip,
                  onPressed: () {
                    setState(() => _obscurePassword = !_obscurePassword);
                  },
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 12),
              FintechErrorBanner(message: _errorText!),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancelAction),
        ),
        FilledButton(
          key: const ValueKey('submit_restore_password_button'),
          style: FilledButton.styleFrom(backgroundColor: colors.primary),
          onPressed: _submit,
          child: Text(l10n.restoreAction),
        ),
      ],
    );
  }
}
