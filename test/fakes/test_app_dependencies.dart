import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/services/desktop_drop_service.dart';
import 'package:tamalock/domain/repositories/vault_repository.dart';
import 'package:tamalock/ui/core/app_dependencies.dart';

import 'in_memory_preferences_service.dart';
import 'mock_vault_repository.dart';

/// Builds an in-memory [AppDependencies] graph for widget tests and headless
/// previews with zero filesystem or native channel dependencies.
AppDependencies createMockAppDependencies({
  bool seeded = true,
  VaultRepository? vaultRepository,
  PreferencesRepository? preferencesRepository,
  DesktopDropService? desktopDropService,
}) {
  return AppDependencies(
    vaultRepository: vaultRepository ?? MockVaultRepository(seeded: seeded),
    preferencesRepository:
        preferencesRepository ??
        PreferencesRepository(service: InMemoryPreferencesService()),
    desktopDropService: desktopDropService,
  );
}
