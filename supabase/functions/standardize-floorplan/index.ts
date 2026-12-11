// Supabase Edge Function: standardize-floorplan
// Converts an uploaded floor plan image into standardized ARAHIN vector JSON
// using Gemini Vision while keeping GEMINI_API_KEY strictly server-side.
//
// Deploy:
//   supabase secrets set GEMINI_API_KEY=<YOUR_NEW_ROTATED_GEMINI_KEY>
//   supabase functions deploy standardize-floorplan

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const ALLOWED_MIMES = new Set(['image/jpeg', 'image/png', 'image/webp']);
const MAX_BASE64_LENGTH = 2_600_000;
const GEMINI_MODEL = Deno.env.get('GEMINI_FLOORPLAN_MODEL') ?? 'gemini-2.5-flash';

const SYSTEM_PROMPT =
  'Kamu adalah mesin ekstraksi denah gedung 2D untuk aplikasi ARAHIN. ' +
  'Analisis gambar denah lantai ini dan ubah menjadi daftar elemen vektor standar ' +
  'dengan koordinat ternormalisasi x dan y antara 0.04 dan 0.96 (asal 0,0 di kiri atas). ' +
  'Kembalikan HANYA objek JSON valid dengan skema: ' +
  '{"floorName": string?, "elements": [{"tool": string, "label": string, "x": number, "y": number, "scale": number, "wScale": number, "hScale": number, "angle": number, "roomKind": string?}]}. ' +
  'Gunakan tool hanya dari: wall, room_rect, room_l, room_t, wall_partition, pillar_square, pillar_round, ' +
  'stairs_straight, lift_box, door, door_double, door_sliding, window, window_wide, toilet, sink, kitchen, ' +
  'furniture, meeting_table, chair, sofa, cabinet, whiteboard, road, zebra_cross, traffic_arrow, medical, ' +
  'fire_ext, exit_sign, assembly_point, info_point, sign, text, pin. ' +
  'Untuk setiap ruangan, kelas, lab, lift, tangga, toilet, atau pintu utama yang terlihat, tambahkan tool="pin" ' +
  'dengan roomKind dari: classroom, lab, lift, stairs, toilet, exit, office, canteen, prayer, medical, checkpoint. ' +
  'Maksimal 120 elemen paling penting agar denah bersih dan mudah diedit.';

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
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
  const geminiKey = Deno.env.get('GEMINI_API_KEY') ?? '';

  if (!geminiKey) {
    return jsonResponse({ error: 'GEMINI_API_KEY secret is not configured' }, 503);
  }

  // Verify the caller holds a valid signed-in Supabase user session.
  const supabase = createClient(supabaseUrl, supabaseAnon, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: authErr } = await supabase.auth.getUser();
  if (authErr || !userData?.user || userData.user.is_anonymous) {
    return jsonResponse({ error: 'Autentikasi pengelola diperlukan' }, 401);
  }

  let payload: { imageBase64?: string; mimeType?: string };
  try {
    payload = await req.json();
  } catch {
    return jsonResponse({ error: 'Body JSON tidak valid' }, 400);
  }

  const imageBase64 = (payload.imageBase64 ?? '').trim();
  const mimeType = (payload.mimeType ?? 'image/jpeg').trim().toLowerCase();
  if (!imageBase64 || imageBase64.length > MAX_BASE64_LENGTH) {
    return jsonResponse({ error: 'Ukuran gambar melebihi batas' }, 400);
  }
  if (!ALLOWED_MIMES.has(mimeType)) {
    return jsonResponse({ error: 'Format gambar harus JPEG, PNG, atau WebP' }, 400);
  }

  const endpoint =
    `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL}:generateContent`;

  const geminiRes = await fetch(endpoint, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'x-goog-api-key': geminiKey,
    },
    body: JSON.stringify({
      contents: [
        {
          role: 'user',
          parts: [
            { text: SYSTEM_PROMPT },
            { inlineData: { mimeType, data: imageBase64 } },
          ],
        },
      ],
      generationConfig: {
        temperature: 0.1,
        responseMimeType: 'application/json',
      },
    }),
  });

  if (!geminiRes.ok) {
    return jsonResponse(
      { error: `Gemini mengembalikan HTTP ${geminiRes.status}` },
      geminiRes.status === 429 ? 429 : 502,
    );
  }

  const geminiJson = await geminiRes.json();
  const parts = geminiJson?.candidates?.[0]?.content?.parts ?? [];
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
    return jsonResponse({
      floorName: typeof parsed.floorName === 'string' ? parsed.floorName : null,
      elements: Array.isArray(parsed.elements) ? parsed.elements : [],
    });
  } catch {
    return jsonResponse({ error: 'JSON hasil AI tidak valid' }, 502);
  }
});
