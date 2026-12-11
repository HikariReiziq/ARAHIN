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

const confirmationRedirect = 'id.arahin.campus://auth/confirm';

User? signedInUser(SupabaseClient? client) {
  final session = client?.auth.currentSession;
  if (session == null || session.isExpired || session.user.isAnonymous) {
    return null;
  }
  return session.user;
}

class ManagementPage extends StatefulWidget {
  const ManagementPage({
    super.key,
    required this.client,
    required this.buildingId,
    required this.building,
    this.loginOnly = false,
    this.pin,
    this.onOpenFloor,
    this.initialDraft,
  });

  final SupabaseClient client;
  final String buildingId;
  final CampusBuilding building;
  final bool loginOnly;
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
    if (pendingDraft == null) {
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
      password.clear();
      code.clear();
      refresh();
    });
  }

  void refresh() {
    final id = userId;
    if (id == null || widget.loginOnly) return;
    claim = client
        .from('building_claims')
        .select('status')
        .eq('building_id', widget.buildingId)
        .eq('applicant_id', id)
        .maybeSingle()
        .then((r) => r?['status'] as String?);
    admin = client.rpc<bool>('arahin_is_superadmin');
  }

  @override
  void dispose() {
    auth.cancel();
    email.dispose();
    password.dispose();
    code.dispose();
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
              ? 'Email belum dikonfirmasi. Buka email terbaru atau kirim ulang tautannya.'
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
              ? 'Fungsi klaim dengan denah awal belum terpasang di Supabase. Jalankan migrasi 0004 dahulu.'
              : 'Pengajuan gagal. Periksa koneksi dan hak akses.';
          refresh();
        });
      }
    } catch (_) {
      if (mounted) setState(() => message = 'Gagal terhubung. Coba lagi.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> authenticate() async {
    final address = email.text.trim();
    if (verify) {
      await client.auth.verifyOTP(
        email: address,
        token: code.text.trim(),
        type: OtpType.email,
      );
    } else if (register) {
      final result = await client.auth.signUp(
        email: address,
        password: password.text,
        emailRedirectTo: confirmationRedirect,
      );
      if (mounted && result.session == null) {
        setState(() {
          verify = true;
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
    // Ensure building exists in public.buildings when claiming newly discovered/preset buildings.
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
    } catch (_) {
      // Safe fallback when building already exists or migration 0005 is not yet applied.
    }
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
            'Klaim gedung dan denah awal terkirim. Menunggu tinjauan superadmin.';
        refresh();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(
        title: Text(
          widget.loginOnly ? 'Masuk sebagai pengelola' : 'Akun dan klaim gedung',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (userId == null) ...[
            CampusBanner(
              scene: register ? CampusScene.register : CampusScene.login,
              height: 152,
            ),
            const SizedBox(height: 18),
            Text(
              verify
                  ? 'Periksa kotak masuk'
                  : register
                  ? 'Buat akun pengelola'
                  : 'Selamat datang kembali',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: email,
              enabled: !verify && !busy,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email pengelola'),
            ),
            const SizedBox(height: 12),
            if (verify) ...[
              const Text(
                'Buka tautan konfirmasi dari email terbaru di HP ini untuk kembali ke ARAHIN. Jika email berisi kode, masukkan di bawah.',
              ),
              const SizedBox(height: 10),
              TextField(
                controller: code,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Kode verifikasi'),
              ),
            ] else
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
              child: Text(
                verify
                    ? 'Verifikasi kode'
                    : register
                    ? 'Daftar'
                    : 'Masuk',
              ),
            ),
            if (!verify && !register)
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
            if (verify)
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
                                'Email konfirmasi baru sudah dikirim.',
                          );
                        }
                      }),
                child: const Text('Kirim ulang email konfirmasi'),
              ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() {
                      reveal = false;
                      register = verify ? false : !register;
                      verify = false;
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
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    client.auth.currentUser?.email ?? '',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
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
                if (snapshot.hasError) {
                  return ArahinSectionCard(
                    children: [
                      ListTile(
                        title: const Text('Status peran belum tersedia'),
                        trailing: IconButton(
                          icon: const Icon(Icons.refresh),
                          tooltip: 'Periksa peran kembali',
                          onPressed: () => setState(refresh),
                        ),
                      ),
                    ],
                  );
                }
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
                          'Periksa pengajuan klaim dan pratinjau denah awal',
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
            FutureBuilder<String?>(
              future: claim,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError) {
                  return TextButton(
                    onPressed: () => setState(refresh),
                    child: const Text('Status klaim gagal dimuat · coba lagi'),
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
                                        'Menunggu verifikasi pengurus',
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
                                        borderRadius: BorderRadius.circular(10),
                                        child: Image.memory(
                                          base64Decode(
                                            pendingDraft!.document['preview']
                                                as String,
                                          ),
                                          width: 72,
                                          height: 54,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Container(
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
                                              style: Theme.of(
                                                context,
                                              ).textTheme.titleSmall?.copyWith(
                                                color: p.ink,
                                                fontWeight: FontWeight.w700,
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
                                  onPressed: busy ? null : prepareInitialFloor,
                                  icon: const Icon(Icons.architecture_rounded),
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
            const SizedBox(height: 12),
            TextButton(
              onPressed: busy
                  ? null
                  : () => run(
                      () => client.auth.signOut(scope: SignOutScope.local),
                    ),
              child: const Text('Keluar'),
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

class ClaimReviewPage extends StatefulWidget {
  const ClaimReviewPage({super.key, required this.client});
  final SupabaseClient client;
  @override
  State<ClaimReviewPage> createState() => _ClaimReviewPageState();
}

class _ClaimReviewPageState extends State<ClaimReviewPage> {
  late Future<List<dynamic>> list = load();
  bool busy = false;

  Future<List<dynamic>> load() =>
      widget.client.rpc<List<dynamic>>('arahin_pending_claims');

  Future<void> previewDraft(Map claim) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final rows = await widget.client.rpc<List<dynamic>>(
        'arahin_claim_draft',
        params: {
          'target_building': claim['building_id'],
          'applicant': claim['applicant_id'],
        },
      );
      if (!mounted) return;
      if (rows.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pengajuan ini tidak melampirkan draf denah awal.'),
          ),
        );
        return;
      }
      final draft = rows.first as Map;
      final doc = draft['document'] as Map?;
      final previewB64 = doc?['preview'] as String?;
      final align = doc?['alignment'] as Map?;
      final radius = (align?['radiusM'] as num?)?.round();
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            '${draft['name'] ?? 'Denah awal'} · Lantai ${draft['floor_number']}',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (previewB64 != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(base64Decode(previewB64)),
                  ),
                const SizedBox(height: 10),
                Text(
                  'Radius peta indoor: ${radius ?? 25} m · ${(doc?['elements'] as List?)?.length ?? 0} elemen',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Tutup'),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pratinjau denah awal gagal dimuat.')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> decide(Map claim, bool approve) async {
    if (busy) return;
    final verb = approve ? 'Setujui' : 'Tolak';
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$verb klaim ${claim['building_name']}?'),
        content: Text('${claim['applicant_email']}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Kembali'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(verb),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    setState(() => busy = true);
    try {
      await widget.client.rpc(
        'arahin_review_claim',
        params: {
          'target_building': claim['building_id'],
          'applicant': claim['applicant_id'],
          'decision': approve ? 'approved' : 'rejected',
        },
      );
    } on PostgrestException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.code == '23505'
                  ? 'Gedung ini sudah memiliki pengelola disetujui.'
                  : 'Keputusan gagal disimpan. Periksa status terbaru.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Keputusan gagal disimpan. Periksa status terbaru.'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          list = load();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(
        title: const Text('Tinjau klaim gedung'),
        actions: [
          IconButton(
            onPressed: busy ? null : () => setState(() => list = load()),
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Perbarui',
          ),
        ],
      ),
      body: FutureBuilder<List<dynamic>>(
        future: list,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const Center(
              child: Text(
                'Daftar klaim gagal dimuat. Periksa akses dan koneksi.',
              ),
            );
          }
          final rows = snapshot.data ?? [];
          if (rows.isEmpty) {
            return const Center(
              child: Text('Belum ada klaim untuk ditinjau.'),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, i) {
              final row = rows[i] as Map;
              final time = DateTime.parse(row['created_at'] as String).toLocal();
              final hasDraft = row['has_draft'] == true;
              final draftFloor = row['draft_floor_number'];
              final draftName = row['draft_plan_name'] as String?;
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row['building_name'] as String,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(row['applicant_email'] as String),
                      Text(
                        '${MaterialLocalizations.of(context).formatMediumDate(time)} · ${TimeOfDay.fromDateTime(time).format(context)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (hasDraft) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: busy ? null : () => previewDraft(row),
                          icon: const Icon(Icons.layers_outlined, size: 18),
                          label: Text(
                            'Pratinjau denah awal · L$draftFloor${draftName == null ? '' : ' ($draftName)'}',
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton(
                            onPressed: busy ? null : () => decide(row, false),
                            child: const Text('Tolak'),
                          ),
                          FilledButton(
                            onPressed: busy ? null : () => decide(row, true),
                            child: const Text('Setujui'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
