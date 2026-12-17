import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AppUiPreferences {
  final ThemeMode themeMode;
  final String profileName;
  final String profileEmail;
  final bool notificationsEnabled;
  final bool soundEffectsEnabled;
  final DateTime? lastManifestSyncAt;

  const AppUiPreferences({
    this.themeMode = ThemeMode.system,
    this.profileName = 'Kavin',
    this.profileEmail = 'kavin@study-mastery.local',
    this.notificationsEnabled = true,
    this.soundEffectsEnabled = true,
    this.lastManifestSyncAt,
  });

  String get initials {
    final trimmed = profileName.trim();
    if (trimmed.isEmpty) return 'S';
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  AppUiPreferences copyWith({
    ThemeMode? themeMode,
    String? profileName,
    String? profileEmail,
    bool? notificationsEnabled,
    bool? soundEffectsEnabled,
    DateTime? lastManifestSyncAt,
  }) {
    return AppUiPreferences(
      themeMode: themeMode ?? this.themeMode,
      profileName: profileName ?? this.profileName,
      profileEmail: profileEmail ?? this.profileEmail,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      soundEffectsEnabled: soundEffectsEnabled ?? this.soundEffectsEnabled,
      lastManifestSyncAt: lastManifestSyncAt ?? this.lastManifestSyncAt,
    );
  }
}

class AppPreferencesNotifier extends StateNotifier<AppUiPreferences> {
  AppPreferencesNotifier() : super(const AppUiPreferences());

  void setThemeMode(ThemeMode mode) => state = state.copyWith(themeMode: mode);

  void updateProfile({required String name, required String email}) {
    state = state.copyWith(
      profileName: name.trim().isEmpty ? state.profileName : name.trim(),
      profileEmail: email.trim().isEmpty ? state.profileEmail : email.trim(),
    );
  }

  void setNotifications(bool enabled) =>
      state = state.copyWith(notificationsEnabled: enabled);

  void setSoundEffects(bool enabled) =>
      state = state.copyWith(soundEffectsEnabled: enabled);

  void markManifestSynced() =>
      state = state.copyWith(lastManifestSyncAt: DateTime.now());
}

final appPreferencesProvider =
    StateNotifierProvider<AppPreferencesNotifier, AppUiPreferences>(
  (ref) => AppPreferencesNotifier(),
);
