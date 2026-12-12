import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Verification identity profile for building owners/managers.
/// Sensitive fields (KTP/address/phone) are protected by strict owner-only RLS
/// on `public.user_profiles` and masked on-screen by default.
class UserVerificationProfile {
  const UserVerificationProfile({
    this.fullName = '',
    this.homeAddress = '',
    this.phoneNumber = '',
    this.ktpNumber = '',
    this.socialMedia = '',
    this.birthPlace = '',
    this.birthDate,
  });

  factory UserVerificationProfile.fromJson(Map<String, dynamic> data) {
    DateTime? parsedDate;
    final rawDate = data['birth_date'] as String?;
    if (rawDate != null && rawDate.trim().isNotEmpty) {
      parsedDate = DateTime.tryParse(rawDate.trim());
    }
    return UserVerificationProfile(
      fullName: (data['full_name'] as String? ?? '').trim(),
      homeAddress: (data['home_address'] as String? ?? '').trim(),
      phoneNumber: (data['phone_number'] as String? ?? '').trim(),
      ktpNumber: (data['ktp_number'] as String? ?? '').trim(),
      socialMedia: (data['social_media'] as String? ?? '').trim(),
      birthPlace: (data['birth_place'] as String? ?? '').trim(),
      birthDate: parsedDate,
    );
  }

  final String fullName;
  final String homeAddress;
  final String phoneNumber;
  final String ktpNumber;
  final String socialMedia;
  final String birthPlace;
  final DateTime? birthDate;

  bool get hasValidKtp => RegExp(r'^[0-9]{16}$').hasMatch(ktpNumber.trim());

  bool get hasValidPhone =>
      RegExp(r'^[0-9+][0-9\s-]{8,18}$').hasMatch(phoneNumber.trim());

  /// Automatically calculates age in whole years from [birthDate].
  int? ageYears([DateTime? reference]) {
    final bd = birthDate;
    if (bd == null) return null;
    final now = reference ?? DateTime.now();
    var age = now.year - bd.year;
    if (now.month < bd.month ||
        (now.month == bd.month && now.day < bd.day)) {
      age--;
    }
    return age < 0 ? 0 : age;
  }

  /// Masks middle digits of a 16-digit NIK for safe screen display.
  String get maskedKtp {
    final clean = ktpNumber.trim();
    if (clean.isEmpty) return '-';
    if (clean.length <= 8) return '••••••••';
    return '${clean.substring(0, 4)}••••••••${clean.substring(clean.length - 4)}';
  }

  List<String> get missingFields => [
    if (fullName.trim().length < 2) 'Nama lengkap',
    if (homeAddress.trim().length < 5) 'Alamat rumah',
    if (!hasValidPhone) 'Nomor HP',
    if (!hasValidKtp) 'Nomor KTP (16 digit)',
    if (socialMedia.trim().length < 2) 'Media sosial',
    if (birthPlace.trim().length < 2) 'Tempat lahir',
    if (birthDate == null) 'Tanggal lahir',
  ];

  bool get isCompleteForClaim => missingFields.isEmpty;

  String? get formattedBirthDate {
    final d = birthDate;
    if (d == null) return null;
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  Map<String, dynamic> toJson({String? userId}) => {
    'user_id': ?userId,
    'full_name': fullName.trim(),
    'home_address': homeAddress.trim(),
    'phone_number': phoneNumber.trim(),
    'ktp_number': ktpNumber.trim(),
    'social_media': socialMedia.trim(),
    'birth_place': birthPlace.trim(),
    'birth_date': formattedBirthDate,
  };
}

class UserProfileRepository {
  const UserProfileRepository._();

  static String _localKey(String userId) => 'arahin.user_profile.v1.$userId';

  static Future<UserVerificationProfile> load(
    SupabaseClient? client,
    String userId,
  ) async {
    UserVerificationProfile? local;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_localKey(userId));
      if (raw != null) {
        local = UserVerificationProfile.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      }
    } catch (_) {}

    if (client != null) {
      try {
        final row = await client
            .from('user_profiles')
            .select()
            .eq('user_id', userId)
            .maybeSingle()
            .timeout(const Duration(seconds: 6));
        if (row != null) {
          final cloud = UserVerificationProfile.fromJson(row);
          await _saveLocal(userId, cloud);
          return cloud;
        }
      } catch (_) {
        // Table may not be migrated yet or device is offline; use local profile.
      }
    }
    return local ?? const UserVerificationProfile();
  }

  static Future<bool> save(
    SupabaseClient? client,
    String userId,
    UserVerificationProfile profile,
  ) async {
    await _saveLocal(userId, profile);
    if (client == null) return false;
    try {
      await client
          .from('user_profiles')
          .upsert(
            {
              ...profile.toJson(userId: userId),
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            },
            onConflict: 'user_id',
          )
          .timeout(const Duration(seconds: 8));
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> clear(SupabaseClient? client, String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_localKey(userId));
    } catch (_) {}
    if (client != null) {
      try {
        await client
            .from('user_profiles')
            .delete()
            .eq('user_id', userId)
            .timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
  }

  static Future<void> _saveLocal(
    String userId,
    UserVerificationProfile profile,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_localKey(userId), jsonEncode(profile.toJson()));
    } catch (_) {}
  }
}
