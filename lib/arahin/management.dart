import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'building_plans.dart';
import 'campus.dart';
import 'catalog.dart';
import 'plan_drafts.dart';
import 'plan_editor.dart';
import 'profile_photo.dart';
import 'superadmin_review.dart';
import 'user_profile.dart';

export 'superadmin_review.dart'
    show ClaimReviewPage, ClaimReviewDetailPage, buildingCategoryLabel;

const confirmationRedirect = 'id.arahin.campus://auth/confirm';

User? signedInUser(SupabaseClient? client) {
  final session = client?.auth.currentSession;
  if (session == null || session.isExpired || session.user.isAnonymous) {
    return null;
  }
  return session.user;
}

/// True when the user has a valid non-anonymous Supabase session OR a locally
/// persisted session with a refresh token that merely cannot renew yet because
/// the device is temporarily offline. Cloud writes still enforce strict
/// [signedInUser] (non-expired JWT); this helper prevents kicking an already
/// signed-in manager out of offline draft editing while Wi-Fi is off.
bool hasRecoverableSession(SupabaseClient? client) {
  final session = client?.auth.currentSession;
  if (session == null || session.user.isAnonymous) return false;
  if (!session.isExpired) return true;
  final rt = session.refreshToken;
  return rt != null && rt.isNotEmpty;
}

User? sessionUserOfflineTolerant(SupabaseClient? client) =>
    signedInUser(client) ??
    (hasRecoverableSession(client) ? client?.auth.currentSession?.user : null);

class ManagementPage extends StatefulWidget {
  const ManagementPage({
    super.key,
    required this.client,
    required this.buildingId,
    required this.building,
    this.loginOnly = false,
    this.profileOnly = false,
    this.pin,
    this.onOpenFloor,
    this.initialDraft,
  });

  final SupabaseClient client;
  final String buildingId;
  final CampusBuilding building;
  final bool loginOnly;

  /// When true (opened from Settings / Profile), displays pure Account &
  /// Identity Verification CRUD without the legacy coupled building claim card.
  final bool profileOnly;
  final BuildingPin? pin;
  final ValueChanged<OpenedFloor>? onOpenFloor;
  final PlanDraftBundle? initialDraft;

  @override
  State<ManagementPage> createState() => _ManagementPageState();
}

class _ManagementPageState extends State<ManagementPage> {
  final email = TextEditingController(),
      password = TextEditingController(),
      code = TextEditingController();

  // Extended verification profile controllers
  final fullName = TextEditingController();
  final homeAddress = TextEditingController();
  final phoneNumber = TextEditingController();
  final ktpNumber = TextEditingController();
  final socialMedia = TextEditingController();
  final birthPlace = TextEditingController();
  DateTime? birthDate;
  bool showKtpDigits = false;
  bool profileLoading = false;
  bool profileLoaded = false;

  /// Kept only in RAM during signup verification so "Saya sudah klik tautan"
  /// can sign in smoothly in one tap; cleared immediately on dispose/exit.
  String? _pendingVerifyPassword;

  late final StreamSubscription<AuthState> auth;
  SupabaseClient get client => widget.client;
  bool register = false, verify = false, busy = false;
  bool reveal = false;
  String? message;
  String? userId;
  late PlanDraftBundle? pendingDraft = widget.initialDraft;
  late Future<String?> claim;
  late Future<bool> admin;

  BuildingPin get activePin =>
      widget.pin ??
      BuildingPin.fromJson({
        'id': widget.buildingId,
        'name': widget.buildingId == towerId
            ? widget.building.name
            : widget.buildingId,
        'latitude': widget.building.center.latitude,
        'longitude': widget.building.center.longitude,
      });

  @override
  void initState() {
    super.initState();
    userId = signedInUser(client)?.id;
    refresh();
    if (!widget.profileOnly && pendingDraft == null) {
      unawaited(_restoreSavedLocalDraft());
    }
    auth = client.auth.onAuthStateChange.listen(
      (_) => syncSession(),
      onError: (Object _) {
        syncSession();
        if (mounted) {
          setState(
            () => message =
                'Sesi belum tersambung. Periksa koneksi lalu masuk kembali.',
          );
        }
      },
    );
  }

  void syncSession() {
    if (!mounted) return;
    final id = signedInUser(client)?.id;
    final route = ModalRoute.of(context);
    if (widget.loginOnly && id != null && route?.isCurrent == true) {
      _pendingVerifyPassword = null;
      Navigator.pop(context);
      return;
    }
    if (id == userId) return;
    if (userId != null && route?.isActive == true) {
      Navigator.of(context).popUntil((r) => r == route || r.isFirst);
    }
    setState(() {
      userId = id;
      message = null;
      reveal = verify = register = false;
      _pendingVerifyPassword = null;
      password.clear();
      code.clear();
      profileLoaded = false;
      refresh();
    });
  }

  void refresh() {
    final id = userId;
    if (id == null || widget.loginOnly) return;
    if (!widget.profileOnly) {
      claim = client
          .from('building_claims')
          .select('status')
          .eq('building_id', widget.buildingId)
          .eq('applicant_id', id)
          .maybeSingle()
          .timeout(const Duration(seconds: 4))
          .then((r) => r?['status'] as String?);
    }
    admin = client
        .rpc<bool>('arahin_is_superadmin')
        .timeout(const Duration(seconds: 4));
    unawaited(_loadVerificationProfile(id));
  }

  Future<void> _loadVerificationProfile(String id) async {
    if (profileLoading) return;
    setState(() => profileLoading = true);
    try {
      final prof = await UserProfileRepository.load(client, id);
      if (!mounted || userId != id) return;
      fullName.text = prof.fullName;
      homeAddress.text = prof.homeAddress;
      phoneNumber.text = prof.phoneNumber;
      ktpNumber.text = prof.ktpNumber;
      socialMedia.text = prof.socialMedia;
      birthPlace.text = prof.birthPlace;
      birthDate = prof.birthDate;
      profileLoaded = true;
    } finally {
      if (mounted) setState(() => profileLoading = false);
    }
  }

  UserVerificationProfile _buildProfileFromFields() => UserVerificationProfile(
    fullName: fullName.text.trim(),
    homeAddress: homeAddress.text.trim(),
    phoneNumber: phoneNumber.text.trim(),
    ktpNumber: ktpNumber.text.replaceAll(RegExp(r'\s+'), ''),
    socialMedia: socialMedia.text.trim(),
    birthPlace: birthPlace.text.trim(),
    birthDate: birthDate,
  );

  Future<void> _saveProfile() async {
    final id = userId;
    if (id == null) return;
    final prof = _buildProfileFromFields();
    if (prof.ktpNumber.isNotEmpty && !prof.hasValidKtp) {
      setState(() => message = 'Nomor KTP (NIK) harus terdiri dari 16 angka.');
      return;
    }
    if (prof.phoneNumber.isNotEmpty && !prof.hasValidPhone) {
      setState(() => message = 'Nomor HP belum valid (isi 9 sampai 18 angka).');
      return;
    }
    final synced = await UserProfileRepository.save(client, id, prof);
    if (mounted) {
      setState(() {
        message = synced
            ? 'Profil verifikasi berhasil disimpan.'
            : 'Profil verifikasi disimpan di perangkat (akan tersinkron saat server siap).';
      });
    }
  }

  Future<void> _clearProfileData() async {
    final id = userId;
    if (id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus data profil verifikasi?'),
        content: const Text(
          'Isian alamat rumah, nomor HP, KTP, media sosial, dan tanggal lahir akan dikosongkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus data'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await UserProfileRepository.clear(client, id);
    if (!mounted) return;
    setState(() {
      fullName.clear();
      homeAddress.clear();
      phoneNumber.clear();
      ktpNumber.clear();
      socialMedia.clear();
      birthPlace.clear();
      birthDate = null;
      message = 'Data profil verifikasi telah dihapus.';
    });
  }

  Future<void> _deleteAccount() async {
    final id = userId;
    if (id == null || signedInUser(client)?.id != id) return;
    var confirmation = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus akun permanen?'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Tindakan ini menghapus profil verifikasi, pengajuan klaim, dan akun Anda secara permanen. Ketik HAPUS untuk melanjutkan.',
            ),
            const SizedBox(height: 12),
            TextFormField(
              onChanged: (value) => confirmation = value,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(hintText: 'Ketik HAPUS'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              ctx,
              confirmation.trim().toUpperCase() == 'HAPUS',
            ),
            child: const Text('Hapus akun'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || signedInUser(client)?.id != id) return;
    await run(() async {
      await client.rpc<void>('arahin_delete_my_account');
      await UserProfileRepository.clear(null, id);
      ProfileAvatarCache.instance.clearUser(id);
      await client.auth.signOut(scope: SignOutScope.local);
      if (mounted) {
        setState(() => message = 'Akun Anda telah dihapus.');
      }
    });
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final initial = birthDate ?? DateTime(now.year - 22, 1, 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1925),
      lastDate: DateTime(now.year - 10, now.month, now.day),
      helpText: 'Pilih tanggal lahir',
    );
    if (picked != null && mounted) {
      setState(() => birthDate = picked);
    }
  }

  @override
  void dispose() {
    auth.cancel();
    _pendingVerifyPassword = null;
    email.dispose();
    password.dispose();
    code.dispose();
    fullName.dispose();
    homeAddress.dispose();
    phoneNumber.dispose();
    ktpNumber.dispose();
    socialMedia.dispose();
    birthPlace.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await action();
    } on AuthException catch (e) {
      if (mounted) {
        setState(() {
          if (e.code == 'email_not_confirmed') verify = true;
          message = e.code == 'email_not_confirmed'
              ? 'Email belum dikonfirmasi. Buka tautan konfirmasi di Gmail Anda lalu tekan tombol masuk kembali.'
              : e.code == 'invalid_credentials'
              ? 'Email atau kata sandi tidak cocok. Periksa isian atau gunakan tautan masuk.'
              : e.message;
        });
      }
    } on PostgrestException catch (e) {
      if (mounted) {
        setState(() {
          message = e.code == '23505'
              ? 'Pengajuan sudah tercatat.'
              : e.code == 'PGRST202'
              ? 'Layanan sedang dalam pembaruan server. Data Anda tetap aman di perangkat.'
              : 'Permintaan belum dapat diproses. Periksa koneksi dan coba lagi.';
          refresh();
        });
      }
    } catch (_) {
      if (mounted) setState(() => message = 'Gagal terhubung. Coba lagi.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _checkLinkConfirmed() async {
    final address = email.text.trim();
    final pwd = _pendingVerifyPassword;
    if (pwd != null && pwd.isNotEmpty) {
      await client.auth.signInWithPassword(email: address, password: pwd);
      return;
    }
    setState(() {
      verify = false;
      register = false;
      message = 'Masukkan kata sandi Anda untuk masuk setelah klik tautan.';
    });
  }

  Future<void> authenticate() async {
    final address = email.text.trim();
    if (verify) {
      await _checkLinkConfirmed();
    } else if (register) {
      final enteredPwd = password.text;
      final result = await client.auth.signUp(
        email: address,
        password: enteredPwd,
        emailRedirectTo: confirmationRedirect,
      );
      if (mounted && result.session == null) {
        setState(() {
          verify = true;
          _pendingVerifyPassword = enteredPwd;
          password.clear();
        });
      }
    } else {
      await client.auth.signInWithPassword(
        email: address,
        password: password.text,
      );
    }
  }

  Future<void> _restoreSavedLocalDraft() async {
    final drafts = await PlanLocalDraftStore.listDrafts(widget.buildingId);
    if (!mounted || pendingDraft != null || drafts.isEmpty) return;
    final latest = drafts.last;
    final doc = latest['document'];
    if (doc is Json && doc['preview'] is String) {
      setState(() {
        pendingDraft = PlanDraftBundle(
          floorNumber: latest['floor_number'] as int,
          name: (latest['name'] as String?) ?? 'Draf denah',
          document: doc,
        );
      });
    }
  }

  Future<void> prepareInitialFloor() async {
    final draft = await Navigator.push<PlanDraftBundle>(
      context,
      MaterialPageRoute(
        builder: (_) => PlanEditor(
          client: client,
          pin: activePin,
          draftMode: true,
          canPublish: false,
        ),
      ),
    );
    if (draft != null && mounted) {
      setState(() {
        pendingDraft = draft;
        message =
            'Denah awal Lantai ${draft.floorNumber} (${draft.name}) siap dilampirkan.';
      });
    }
  }

  Future<void> submitClaimWithPlan() async {
    final draft = pendingDraft;
    if (draft == null) {
      setState(
        () => message =
            'Lampirkan minimal satu lantai denah indoor sebelum mengajukan klaim gedung.',
      );
      return;
    }
    try {
      await client.rpc<void>(
        'arahin_register_building_for_claim',
        params: {
          'target_id': widget.buildingId,
          'target_name': activePin.name,
          'target_lat': activePin.center.latitude,
          'target_lon': activePin.center.longitude,
        },
      );
    } catch (_) {}
    await client.rpc<void>(
      'arahin_submit_claim_with_plan',
      params: {
        'target_building': widget.buildingId,
        'target_floor': draft.floorNumber,
        'plan_name': draft.name,
        'plan_document': draft.document,
      },
    );
    await PlanLocalDraftStore.deleteDraft(widget.buildingId, draft.floorNumber);
    if (mounted) {
      setState(() {
        pendingDraft = null;
        message =
            'Klaim gedung dan denah awal terkirim. Menunggu tinjauan admin.';
        refresh();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final previewProfile = _buildProfileFromFields();
    final age = previewProfile.ageYears();

    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(
        title: Text(
          widget.loginOnly
              ? 'Masuk sebagai pengelola'
              : widget.profileOnly
              ? 'Profil akun & verifikasi'
              : 'Profil akun & gedung',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (userId == null) ...[
            CampusBanner(
              scene: register ? CampusScene.register : CampusScene.login,
              height: verify ? 104 : 152,
            ),
            const SizedBox(height: 14),
            Text(
              verify
                  ? 'Konfirmasi lewat tautan email'
                  : register
                  ? 'Buat akun pengelola'
                  : 'Selamat datang kembali',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: email,
              enabled: !verify && !busy,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email pengelola'),
            ),
            const SizedBox(height: 12),
            if (verify) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        ArahinIconBadge(
                          icon: Icons.mark_email_read_outlined,
                          background: p.forestSoft,
                          foreground: p.forest,
                          size: 38,
                          iconSize: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Ikuti 3 langkah singkat',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      '1. Buka kotak masuk Gmail Anda (periksa juga folder Spam).\n'
                      '2. Ketuk tautan konfirmasi pada email dari ARAHIN.\n'
                      '3. Kembali ke aplikasi ini lalu ketuk tombol di bawah.',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: busy ? null : () => run(_checkLinkConfirmed),
                icon: const Icon(Icons.check_circle_outline_rounded),
                label: const Text('Saya sudah klik tautan · Masuk'),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                        await client.auth.resend(
                          type: OtpType.signup,
                          email: email.text.trim(),
                          emailRedirectTo: confirmationRedirect,
                        );
                        if (mounted) {
                          setState(
                            () => message =
                                'Email konfirmasi baru sudah dikirim. Cek kotak masuk Gmail Anda.',
                          );
                        }
                      }),
                child: const Text('Kirim ulang email konfirmasi'),
              ),
              const SizedBox(height: 4),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  'Email Anda berisi kode angka? Masukkan di sini',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: p.forest,
                  ),
                ),
                children: [
                  const SizedBox(height: 6),
                  TextField(
                    controller: code,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Kode verifikasi (opsional)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: busy
                        ? null
                        : () => run(() async {
                            await client.auth.verifyOTP(
                              email: email.text.trim(),
                              token: code.text.trim(),
                              type: OtpType.email,
                            );
                          }),
                    child: const Text('Verifikasi kode'),
                  ),
                ],
              ),
            ] else ...[
              TextField(
                controller: password,
                obscureText: !reveal,
                enableSuggestions: false,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: 'Kata sandi',
                  suffixIcon: IconButton(
                    tooltip: reveal
                        ? 'Sembunyikan kata sandi'
                        : 'Lihat kata sandi',
                    icon: Icon(
                      reveal
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                    onPressed: () => setState(() => reveal = !reveal),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: busy ? null : () => run(authenticate),
                child: Text(register ? 'Daftar' : 'Masuk'),
              ),
              if (!register)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          if (email.text.trim().isEmpty) {
                            setState(
                              () => message = 'Isi alamat email akun dahulu.',
                            );
                            return;
                          }
                          await client.auth.signInWithOtp(
                            email: email.text.trim(),
                            shouldCreateUser: false,
                            emailRedirectTo: confirmationRedirect,
                          );
                          if (mounted) {
                            setState(
                              () => message =
                                  'Periksa email untuk tautan masuk ke ARAHIN.',
                            );
                          }
                        }),
                  child: const Text('Kirim tautan masuk ke email'),
                ),
            ],
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() {
                      reveal = false;
                      register = verify ? false : !register;
                      verify = false;
                      _pendingVerifyPassword = null;
                      message = null;
                    }),
              child: Text(
                verify || register
                    ? 'Kembali ke masuk'
                    : 'Daftar akun pengelola',
              ),
            ),
          ] else if (!widget.loginOnly) ...[
            ArahinSectionCard(
              title: 'Profil akun',
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              children: [
                ProfilePhoto(
                  key: ValueKey(userId),
                  client: client,
                  userId: userId!,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          client.auth.currentUser?.email ?? '',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      ArahinStatusPill(
                        label: previewProfile.isCompleteForClaim
                            ? 'Siap klaim'
                            : 'Belum lengkap',
                        background: previewProfile.isCompleteForClaim
                            ? p.forestSoft
                            : p.terracottaSoft,
                        foreground: previewProfile.isCompleteForClaim
                            ? p.forest
                            : p.terracotta,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ArahinSectionCard(
              title: 'Data verifikasi pemilik bangunan',
              padding: const EdgeInsets.all(14),
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.warmPaper,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.border),
                  ),
                  child: Text(
                    'Data identitas ini bersifat privat dan hanya digunakan oleh admin ARAHIN saat memverifikasi pengajuan klaim bangunan Anda.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: 12),
                if (profileLoading) const LinearProgressIndicator(),
                TextField(
                  controller: fullName,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nama lengkap (sesuai KTP)',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: homeAddress,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Alamat rumah lengkap',
                    prefixIcon: Icon(Icons.home_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneNumber,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Nomor HP / WhatsApp',
                    hintText: '08xxxxxxxxxx',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ktpNumber,
                  keyboardType: TextInputType.number,
                  obscureText: !showKtpDigits,
                  maxLength: 16,
                  decoration: InputDecoration(
                    labelText: 'Nomor KTP (NIK 16 digit)',
                    helperText:
                        !showKtpDigits && ktpNumber.text.trim().length == 16
                        ? 'Tersimpan: ${previewProfile.maskedKtp}'
                        : 'Wajib 16 angka untuk verifikasi klaim bangunan',
                    prefixIcon: const Icon(Icons.badge_outlined),
                    suffixIcon: IconButton(
                      tooltip: showKtpDigits
                          ? 'Samarkan nomor KTP'
                          : 'Lihat nomor KTP',
                      icon: Icon(
                        showKtpDigits
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                      onPressed: () =>
                          setState(() => showKtpDigits = !showKtpDigits),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: socialMedia,
                  decoration: const InputDecoration(
                    labelText: 'Media sosial',
                    hintText: '@instagram atau tautan LinkedIn',
                    prefixIcon: Icon(Icons.alternate_email_rounded),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: birthPlace,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Tempat lahir',
                    prefixIcon: Icon(Icons.location_city_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: InkWell(
                        onTap: busy ? null : _pickBirthDate,
                        borderRadius: BorderRadius.circular(16),
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Tanggal lahir',
                            prefixIcon: Icon(Icons.cake_outlined),
                          ),
                          child: Text(
                            previewProfile.formattedBirthDate ?? 'Pilih tanggal',
                            style: TextStyle(
                              color: birthDate == null ? p.mutedInk : p.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Umur',
                        ),
                        child: Text(
                          age == null ? '-' : '$age tahun',
                          style: TextStyle(
                            color: p.forest,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: busy ? null : () => run(_saveProfile),
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('Simpan profil'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: 'Hapus data profil',
                      onPressed: busy ? null : _clearProfileData,
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            ArahinSectionCard(
              title: 'Keamanan akun',
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              children: [
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Ganti kata sandi'),
                  leading: const Icon(Icons.lock_outline),
                  children: [
                    TextField(
                      controller: password,
                      autocorrect: false,
                      enableSuggestions: false,
                      obscureText: !reveal,
                      decoration: InputDecoration(
                        labelText: 'Kata sandi baru',
                        suffixIcon: IconButton(
                          tooltip: reveal
                              ? 'Sembunyikan kata sandi'
                              : 'Lihat kata sandi',
                          icon: Icon(
                            reveal
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                          onPressed: () => setState(() => reveal = !reveal),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => run(() async {
                              if (password.text.isEmpty) {
                                setState(
                                  () => message = 'Isi kata sandi baru dahulu.',
                                );
                                return;
                              }
                              await client.auth.updateUser(
                                UserAttributes(password: password.text),
                              );
                              if (mounted) {
                                setState(() {
                                  password.clear();
                                  reveal = false;
                                  message = 'Kata sandi diperbarui.';
                                });
                              }
                            }),
                      child: const Text('Simpan kata sandi'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            FutureBuilder<bool>(
              future: admin,
              builder: (context, snapshot) {
                if (snapshot.data != true) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: ArahinSectionCard(
                    title: 'Superadmin',
                    children: [
                      ListTile(
                        leading: ArahinIconBadge(
                          icon: Icons.fact_check_outlined,
                          background: p.terracottaSoft,
                          foreground: p.terracotta,
                        ),
                        title: const Text('Tinjau klaim gedung'),
                        subtitle: const Text(
                          'Periksa profil pemohon, bukti kepemilikan, dan denah awal',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => ClaimReviewPage(client: client),
                            ),
                          );
                          if (mounted) setState(refresh);
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
            if (!widget.profileOnly)
              FutureBuilder<String?>(
                future: claim,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const LinearProgressIndicator();
                  }
                  if (snapshot.hasError) {
                    return TextButton(
                      onPressed: () => setState(refresh),
                      child: const Text(
                        'Status klaim gagal dimuat · coba lagi',
                      ),
                    );
                  }
                  final buildingName = activePin.name;
                  final status = snapshot.data;
                  return ArahinSectionCard(
                    title: 'Klaim gedung terpilih',
                    padding: const EdgeInsets.all(14),
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              ArahinIconBadge(
                                icon: Icons.apartment_rounded,
                                background: status == 'approved'
                                    ? p.forestSoft
                                    : p.terracottaSoft,
                                foreground: status == 'approved'
                                    ? p.forest
                                    : p.terracotta,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      buildingName,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleMedium,
                                    ),
                                    Text(
                                      switch (status) {
                                        'approved' => 'Klaim disetujui',
                                        'pending' =>
                                          'Menunggu verifikasi admin',
                                        'rejected' => 'Pengajuan ditolak',
                                        _ => 'Anda belum mengajukan klaim',
                                      },
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: busy
                                    ? null
                                    : () => setState(refresh),
                                tooltip: 'Perbarui status',
                                icon: const Icon(Icons.refresh_rounded),
                              ),
                            ],
                          ),
                          if (status == null) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: p.warmPaper,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: p.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Wajib minimal 1 lantai denah indoor saat mengajukan klaim gedung.',
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 10),
                                  if (pendingDraft != null) ...[
                                    Row(
                                      children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          child: Image.memory(
                                            base64Decode(
                                              pendingDraft!.document['preview']
                                                  as String,
                                            ),
                                            width: 72,
                                            height: 54,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, _, _) =>
                                                Container(
                                                  width: 72,
                                                  height: 54,
                                                  color: p.forestSoft,
                                                  alignment: Alignment.center,
                                                  child: Icon(
                                                    Icons.layers_outlined,
                                                    color: p.forest,
                                                  ),
                                                ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                pendingDraft!.name,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleSmall
                                                    ?.copyWith(
                                                      color: p.ink,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                              ),
                                              Text(
                                                'Lantai ${pendingDraft!.floorNumber} · Siap dilampirkan',
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.bodySmall,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                  ],
                                  OutlinedButton.icon(
                                    onPressed: busy
                                        ? null
                                        : prepareInitialFloor,
                                    icon: const Icon(
                                      Icons.architecture_rounded,
                                    ),
                                    label: Text(
                                      pendingDraft == null
                                          ? 'Buat atau unggah denah awal'
                                          : 'Ubah denah awal',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            FilledButton(
                              onPressed: busy || pendingDraft == null
                                  ? null
                                  : () => run(submitClaimWithPlan),
                              child: const Text('Ajukan klaim'),
                            ),
                          ],
                          if (status == 'approved') ...[
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              icon: const Icon(Icons.architecture_rounded),
                              label: const Text('Kelola denah dan lantai'),
                              onPressed: () async {
                                final chosen = await Navigator.push<OpenedFloor>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => BuildingPlans(
                                      client: client,
                                      pin: activePin,
                                      bundled: widget.buildingId == towerId
                                          ? widget.building
                                          : null,
                                      owner: true,
                                      canPublish: status == 'approved',
                                    ),
                                  ),
                                );
                                if (chosen != null && context.mounted) {
                                  widget.onOpenFloor?.call(chosen);
                                  Navigator.pop(context);
                                }
                              },
                            ),
                          ],
                        ],
                      ),
                    ],
                  );
                },
              ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton.icon(
                  onPressed: busy ? null : _deleteAccount,
                  icon: Icon(
                    Icons.person_remove_outlined,
                    color: p.terracotta,
                    size: 18,
                  ),
                  label: Text(
                    'Hapus akun',
                    style: TextStyle(color: p.terracotta),
                  ),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => run(
                          () => client.auth.signOut(scope: SignOutScope.local),
                        ),
                  child: const Text('Keluar'),
                ),
              ],
            ),
          ],
          if (busy) const LinearProgressIndicator(),
          if (message != null) ...[
            const SizedBox(height: 10),
            Text(message!, semanticsLabel: message),
          ],
        ],
      ),
    );
  }
}
