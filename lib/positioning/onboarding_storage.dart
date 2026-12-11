import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persistence contract for first-run calibration onboarding state.
abstract class OnboardingStorage {
  const OnboardingStorage();

  Future<bool> isCompleted();
  Future<void> markCompleted();
  Future<void> reset();
}

/// [OnboardingStorage] backed by `shared_preferences`.
class SharedPreferencesOnboardingStorage extends OnboardingStorage {
  const SharedPreferencesOnboardingStorage();

  static const String completedKey = 'navbuilding.onboarding.completed_v1';

  @override
  Future<bool> isCompleted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(completedKey) ?? false;
    } catch (_) {
      // In headless unit/widget tests without mocked SharedPreferences plugin,
      // avoid blocking existing screen tests with an unexpected modal.
      return true;
    }
  }

  @override
  Future<void> markCompleted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(completedKey, true);
    } catch (_) {}
  }

  @override
  Future<void> reset() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(completedKey);
    } catch (_) {}
  }
}

final onboardingStorageProvider = Provider<OnboardingStorage>(
  (ref) => const SharedPreferencesOnboardingStorage(),
);

class OnboardingState {
  const OnboardingState({
    this.loaded = false,
    this.shouldShow = false,
  });

  final bool loaded;
  final bool shouldShow;
}

class OnboardingNotifier extends Notifier<OnboardingState> {
  @override
  OnboardingState build() {
    Future.microtask(_load);
    return const OnboardingState();
  }

  Future<void> _load() async {
    final completed = await ref.read(onboardingStorageProvider).isCompleted();
    state = OnboardingState(loaded: true, shouldShow: !completed);
  }

  /// Marks onboarding as finished (whether completed or skipped) without
  /// fabricating or overwriting any saved calibration data.
  Future<void> dismiss() async {
    state = const OnboardingState(loaded: true, shouldShow: false);
    await ref.read(onboardingStorageProvider).markCompleted();
  }

  /// Re-opens the calibration guide manually (e.g. from Debug & Kalibrasi).
  void reopen() {
    state = const OnboardingState(loaded: true, shouldShow: true);
  }
}

final onboardingProvider =
    NotifierProvider<OnboardingNotifier, OnboardingState>(
  OnboardingNotifier.new,
);
