// Supabase Edge Function: standardize-floorplan
// Supports two modes:
//   1. mode="standardize": converts an uploaded floor plan image into
//      standardized ARAHIN vector JSON with planCropBox & compass detection.
//   2. mode="recommend": generates a footprint-conforming floor plan tailored
//      to a campus building's real OSM polygon.
//
// Features:
//   - Multi-key pool rotation (RPM / TPM / RPD sliding-window tracker)
//   - Auto endpoint detection: `AQ.` -> Vertex AI Express Mode, others -> Gemini Developer API
//   - Reactive HTTP 429/503/401/403 failover + fallback model tier
//
// Deploy:
//   supabase secrets set GEMINI_API_KEYS="<KEY_UTAMA>,<KEY_CADANGAN>"
//   supabase functions deploy standardize-floorplan

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const ALLOWED_MIMES = new Set(['image/jpeg', 'image/png', 'image/webp']);
const MAX_BASE64_LENGTH = 2_600_000;
const MODELS = (Deno.env.get('GEMINI_FLOORPLAN_MODELS') ?? 'gemini-2.5-flash,gemini-2.5-flash-lite')
  .split(',')
  .map((m) => m.trim())
  .filter(Boolean);
const MAX_RPM_PER_KEY = Number(Deno.env.get('GEMINI_MAX_RPM_PER_KEY') ?? '10');
const MAX_TPM_PER_KEY = Number(Deno.env.get('GEMINI_MAX_TPM_PER_KEY') ?? '200000');
const MAX_RPD_PER_KEY = Number(Deno.env.get('GEMINI_MAX_RPD_PER_KEY') ?? '250');

interface KeyBudget {
  minuteReqs: number[];
  minuteTokens: { at: number; tokens: number }[];
  dayKey: string;
  rpdCount: number;
  cooldownUntil: number;
}

const budgets = new Map<number, KeyBudget>();
let rrCursor = 0;

function loadKeyPool(): string[] {
  const out: string[] = [];
  const rawSources = [
    Deno.env.get('GEMINI_API_KEYS') ?? '',
    Deno.env.get('GEMINI_API_KEY') ?? '',
    Deno.env.get('GEMINI_API_KEY_BACKUP') ?? '',
  ];
  for (const raw of rawSources) {
    for (const part of raw.split(/[,;\s]+/)) {
      const k = part.trim();
      if (k && !out.includes(k)) out.push(k);
    }
  }
  return out;
}

function getBudget(idx: number, now: number): KeyBudget {
  let b = budgets.get(idx);
  if (!b) {
    b = { minuteReqs: [], minuteTokens: [], dayKey: '', rpdCount: 0, cooldownUntil: 0 };
    budgets.set(idx, b);
  }
  const cutoff = now - 60_000;
  b.minuteReqs = b.minuteReqs.filter((t) => t >= cutoff);
  b.minuteTokens = b.minuteTokens.filter((e) => e.at >= cutoff);
  const today = new Date(now).toISOString().slice(0, 10);
  if (b.dayKey !== today) {
    b.dayKey = today;
    b.rpdCount = 0;
  }
  if (b.cooldownUntil > 0 && now >= b.cooldownUntil) {
    b.cooldownUntil = 0;
  }
  return b;
}

function endpointForKey(apiKey: string, model: string): string {
  if (apiKey.startsWith('AQ.')) {
    return `https://aiplatform.googleapis.com/v1/publishers/google/models/${model}:generateContent`;
  }
  return `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`;
}

function pickCandidateOrder(keys: string[], now: number, estTokens: number): number[] {
  const scored: { idx: number; load: number; step: number }[] = [];
  for (let step = 0; step < keys.length; step++) {
    const idx = (rrCursor + step) % keys.length;
    const b = getBudget(idx, now);
    const tpm = b.minuteTokens.reduce((s, e) => s + e.tokens, 0);
    if (b.cooldownUntil > now) continue;
    if (b.minuteReqs.length >= MAX_RPM_PER_KEY) continue;
    if (tpm + estTokens > MAX_TPM_PER_KEY) continue;
    if (b.rpdCount >= MAX_RPD_PER_KEY) continue;
    const load = Math.max(
      b.minuteReqs.length / Math.max(1, MAX_RPM_PER_KEY),
      (tpm + estTokens) / Math.max(1, MAX_TPM_PER_KEY),
      b.rpdCount / Math.max(1, MAX_RPD_PER_KEY),
    );
    scored.push({ idx, load, step });
  }
  scored.sort((a, b) => (a.load !== b.load ? a.load - b.load : a.step - b.step));
  return scored.map((s) => s.idx);
}

function buildStandardizePrompt(footprint?: Record<string, unknown>): string {
  const fpNote = footprint
    ? ` Bentuk target bangunan OSM: ${footprint.widthM ?? '?'}m x ${footprint.lengthM ?? '?'}m (azimuth atas kanvas: ${footprint.upBearingDeg ?? 0} derajat).`
    : '';
  return (
    'Kamu adalah mesin ekstraksi denah gedung 2D presisi untuk aplikasi ARAHIN.' +
    fpNote +
    ' Analisis gambar denah lantai ini, abaikan bingkai, judul, legenda, dan QR code. ' +
    'Kembalikan HANYA objek JSON valid: ' +
    '{"floorName": string?, "detectedFloorNumber": integer?, ' +
    '"planCropBox": {"xMin": number, "yMin": number, "xMax": number, "yMax": number}, ' +
    '"detectedNorthInImageDeg": number?, "planAspectRatioInCrop": number?, ' +
    '"corridors": [[[number, number], [number, number]]], ' +
    '"elements": [{"tool": string, "label": string, "x": number, "y": number, "scale": number, "wScale": number, "hScale": number, "angle": number, "roomKind": string?}]}. ' +
    'Gunakan tool hanya dari: wall, room_rect, room_l, room_t, wall_partition, pillar_square, pillar_round, ' +
    'stairs_straight, lift_box, door, door_double, door_sliding, window, window_wide, toilet, sink, kitchen, ' +
    'furniture, meeting_table, chair, sofa, cabinet, whiteboard, road, zebra_cross, traffic_arrow, medical, ' +
    'fire_ext, exit_sign, assembly_point, info_point, sign, text, pin. ' +
    'Tambahkan tool="pin" dengan roomKind (classroom, lab, lift, stairs, toilet, exit, office, canteen, prayer, medical, bedroom, living, kitchen, garage, balcony, checkpoint) untuk setiap ruangan penting. Maksimal 120 elemen.'
  );
}

function buildRecommendPrompt(payload: {
  buildingName?: string;
  floorNumber?: number;
  templateId?: string;
  footprint?: Record<string, unknown>;
}): string {
  const fp = payload.footprint ?? {};
  const tpl = payload.templateId ?? 'corridor_straight';
  const isResidential = tpl.startsWith('house') || tpl === 'boarding_house';
  const domainHint = isResidential
    ? 'Gunakan tata letak rumah tinggal atau hunian (Kamar Tidur, Ruang Tamu, Ruang Keluarga, Dapur, Kamar Mandi, Teras, Garasi, Tangga, Balkon) dengan roomKind: bedroom, living, kitchen, toilet, stairs, garage, balcony, exit.'
    : 'Gunakan tata letak gedung publik atau kampus (Kelas, Ruang Dosen, Lab, Koridor, Lift, Tangga, Toilet, Musala, Pantry) dengan roomKind: classroom, office, lab, lift, stairs, toilet, prayer, canteen, exit.';
  return (
    `Kamu adalah arsitek denah 2D ARAHIN. Buat denah Lantai ${payload.floorNumber ?? 1} untuk bangunan "${payload.buildingName ?? 'Bangunan'}" ` +
    `berukuran ${fp.widthM ?? 20}m x ${fp.lengthM ?? 16}m dengan batas poligon UV ${JSON.stringify(fp.uvPolygon ?? [])} ` +
    `dan gaya template "${tpl}". ${domainHint} ` +
    'Semua elemen dan pin WAJIB berada di dalam poligon UV (0.06..0.94) agar pas menimpa bangunan di peta. ' +
    'Kembalikan HANYA objek JSON valid: ' +
    '{"floorName": string, "corridors": [[[number, number], [number, number]]], ' +
    '"elements": [{"tool": string, "label": string, "x": number, "y": number, "scale": number, "wScale": number, "hScale": number, "angle": number, "roomKind": string?}]}. ' +
    'Maksimal 90 elemen rapi dan bersih.'
  );
}

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

async function callPool(requestBody: unknown, estTokens: number) {
  const keys = loadKeyPool();
  if (keys.length === 0) {
    return { ok: false as const, status: 503, error: 'GEMINI_API_KEYS secret belum dikonfigurasi' };
  }

  let lastStatus = 502;
  let lastError = 'Layanan AI gagal merespons';

  for (const model of MODELS) {
    const now = Date.now();
    const order = pickCandidateOrder(keys, now, estTokens);
    if (order.length === 0) {
      lastStatus = 429;
      lastError = 'Seluruh kuota RPM/TPM/RPD AI sedang penuh';
      continue;
    }

    for (const idx of order) {
      const key = keys[idx];
      const attemptNow = Date.now();
      const b = getBudget(idx, attemptNow);
      b.minuteReqs.push(attemptNow);
      b.minuteTokens.push({ at: attemptNow, tokens: estTokens });
      b.rpdCount += 1;
      rrCursor = (idx + 1) % keys.length;

      let res: Response;
      try {
        res = await fetch(endpointForKey(key, model), {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': key,
          },
          body: JSON.stringify(requestBody),
        });
      } catch {
        b.cooldownUntil = attemptNow + 15_000;
        lastStatus = 503;
        lastError = 'Koneksi ke endpoint Gemini gagal';
        continue;
      }

      if (res.ok) {
        const data = await res.json();
        const totalTokens = data?.usageMetadata?.totalTokenCount;
        if (typeof totalTokens === 'number' && totalTokens > 0 && b.minuteTokens.length > 0) {
          b.minuteTokens[b.minuteTokens.length - 1].tokens = totalTokens;
        }
        return { ok: true as const, data, model, keyIndex: idx };
      }

      lastStatus = res.status;
      if (res.status === 429 || res.status === 503) {
        const retryAfter = Number(res.headers.get('retry-after') ?? '60');
        b.cooldownUntil = attemptNow + Math.min(Math.max(retryAfter || 60, 15), 300) * 1000;
        lastError = `Kuota AI penuh (HTTP ${res.status})`;
        continue;
      }
      if (res.status === 401 || res.status === 403) {
        b.cooldownUntil = attemptNow + 15 * 60_000;
        lastError = `Kunci AI ditolak (HTTP ${res.status})`;
        continue;
      }
      lastError = `Endpoint AI mengembalikan HTTP ${res.status}`;
      break;
    }
  }

  return { ok: false as const, status: lastStatus === 429 ? 429 : 502, error: lastError };
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') {
    return jsonResponse({ error: 'Method not allowed' }, 405);
  }

  const authHeader = req.headers.get('Authorization');
  if (!authHeader) {
    return jsonResponse({ error: 'Unauthorized' }, 401);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const supabaseAnon = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
  const supabase = createClient(supabaseUrl, supabaseAnon, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: authErr } = await supabase.auth.getUser();
  if (authErr || !userData?.user || userData.user.is_anonymous) {
    return jsonResponse({ error: 'Autentikasi pengelola diperlukan' }, 401);
  }

  let payload: {
    mode?: string;
    imageBase64?: string;
    mimeType?: string;
    buildingName?: string;
    floorNumber?: number;
    templateId?: string;
    footprint?: Record<string, unknown>;
    query?: string;
    context?: Record<string, unknown>;
    catalog?: Array<Record<string, unknown>>;
  };
  try {
    payload = await req.json();
  } catch {
    return jsonResponse({ error: 'Body JSON tidak valid' }, 400);
  }

  const mode = (payload.mode ?? 'standardize').trim().toLowerCase();
  let geminiBody: Record<string, unknown>;
  let estTokens = 1600;

  if (mode === 'voice_search') {
    const q = (payload.query ?? '').trim();
    if (!q) {
      return jsonResponse({ error: 'Query pencarian kosong' }, 400);
    }
    const catalog = Array.isArray(payload.catalog) ? payload.catalog.slice(0, 160) : [];
    estTokens = 1200;
    const voicePrompt =
      'Kamu adalah asisten pencarian ruangan dalam gedung aplikasi ARAHIN. ' +
      'Cocokkan permintaan suara pengguna dengan data ruangan NYATA pada katalog JSON (perhatikan nama `n`, id `id`, kategori `k`, bangunan `bn`, dan deskripsi `d`). ' +
      'JANGAN mengarang ID ruang atau gedung di luar katalog. ' +
      `Konteks pengguna: ${JSON.stringify(payload.context ?? {})}. ` +
      `Permintaan pengguna: ${JSON.stringify(q)}. ` +
      `Katalog ruang nyata: ${JSON.stringify(catalog)}. ` +
      'Kembalikan HANYA JSON valid: {"matched": boolean, "destinationBuildingId": string?, "destinationFloorNumber": integer?, "destinationPlaceId": string?, "originBuildingId": string?, "originFloorNumber": integer?, "originPlaceId": string?, "answerText": string, "alternatives": [{"buildingId": string, "floorNumber": integer, "placeId": string}]}.';
    geminiBody = {
      contents: [{ role: 'user', parts: [{ text: voicePrompt }] }],
      generationConfig: { temperature: 0.1, responseMimeType: 'application/json' },
    };
  } else if (mode === 'recommend') {
    geminiBody = {
      contents: [{ role: 'user', parts: [{ text: buildRecommendPrompt(payload) }] }],
      generationConfig: { temperature: 0.2, responseMimeType: 'application/json' },
    };
  } else {
    const imageBase64 = (payload.imageBase64 ?? '').trim();
    const mimeType = (payload.mimeType ?? 'image/jpeg').trim().toLowerCase();
    if (!imageBase64 || imageBase64.length > MAX_BASE64_LENGTH) {
      return jsonResponse({ error: 'Ukuran gambar melebihi batas' }, 400);
    }
    if (!ALLOWED_MIMES.has(mimeType)) {
      return jsonResponse({ error: 'Format gambar harus JPEG, PNG, atau WebP' }, 400);
    }
    estTokens = 2400;
    geminiBody = {
      contents: [
        {
          role: 'user',
          parts: [
            { text: buildStandardizePrompt(payload.footprint) },
            { inlineData: { mimeType, data: imageBase64 } },
          ],
        },
      ],
      generationConfig: { temperature: 0.1, responseMimeType: 'application/json' },
    };
  }

  const result = await callPool(geminiBody, estTokens);
  if (!result.ok) {
    return jsonResponse({ error: result.error }, result.status);
  }

  const parts = result.data?.candidates?.[0]?.content?.parts ?? [];
  const rawText = parts
    .filter((p: { text?: unknown }) => typeof p?.text === 'string')
    .map((p: { text: string }) => p.text)
    .join('\n')
    .trim();
  if (!rawText) {
    return jsonResponse({ error: 'Respons AI kosong' }, 502);
  }

  const stripped = rawText
    .replace(/^```(?:json)?\s*/i, '')
    .replace(/\s*```$/, '')
    .trim();

  try {
    const parsed = JSON.parse(stripped);
    if (mode === 'voice_search') {
      return jsonResponse({
        matched: parsed.matched === true,
        destinationBuildingId:
          typeof parsed.destinationBuildingId === 'string' ? parsed.destinationBuildingId : null,
        destinationFloorNumber:
          typeof parsed.destinationFloorNumber === 'number' ? parsed.destinationFloorNumber : null,
        destinationPlaceId:
          typeof parsed.destinationPlaceId === 'string' ? parsed.destinationPlaceId : null,
        originBuildingId:
          typeof parsed.originBuildingId === 'string' ? parsed.originBuildingId : null,
        originFloorNumber:
          typeof parsed.originFloorNumber === 'number' ? parsed.originFloorNumber : null,
        originPlaceId:
          typeof parsed.originPlaceId === 'string' ? parsed.originPlaceId : null,
        answerText: typeof parsed.answerText === 'string' ? parsed.answerText : '',
        alternatives: Array.isArray(parsed.alternatives) ? parsed.alternatives : [],
      });
    }
    return jsonResponse({
      floorName: typeof parsed.floorName === 'string' ? parsed.floorName : null,
      detectedFloorNumber:
        typeof parsed.detectedFloorNumber === 'number' ? parsed.detectedFloorNumber : null,
      planCropBox: parsed.planCropBox ?? null,
      detectedNorthInImageDeg:
        typeof parsed.detectedNorthInImageDeg === 'number'
          ? parsed.detectedNorthInImageDeg
          : null,
      planAspectRatioInCrop:
        typeof parsed.planAspectRatioInCrop === 'number'
          ? parsed.planAspectRatioInCrop
          : null,
      corridors: Array.isArray(parsed.corridors) ? parsed.corridors : [],
      elements: Array.isArray(parsed.elements) ? parsed.elements : [],
    });
  } catch {
    return jsonResponse({ error: 'JSON hasil AI tidak valid' }, 502);
  }
});
