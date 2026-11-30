// Issue #28 — fallback LLM para substituição de exercícios (camada 2).
//
// Só é chamada quando a busca estruturada (RPC find_substitutes,
// migração 006) retorna 0 resultados. Rate limit COMPARTILHADO:
// ai_rate_limits com exercise_id = 'assistant' (1 fallback por
// usuário por semana, cláusula da issue #28).
import "@supabase/functions-js/edge-runtime.d.ts";
import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@^2";
import { withSupabase } from "@supabase/server";

const MODEL = "gemini-3.5-flash-lite";
const RATE_LIMIT_DAYS = 7;
const ASSISTANT_KEY = "assistant";

/**
 * Limite de candidatos enviados ao modelo Gemini (40).
 *
 * Justificativa:
 * 40 candidatos oferecem uma margem ampla para o modelo selecionar até 3 substitutos
 * pertinentes, permitindo variedade de equipamentos mesmo quando há grande volume
 * de exercícios catalogados para um mesmo grupamento muscular.
 */
export const MAX_CANDIDATES = 40;

export interface ExerciseRecord {
  id: string;
  external_id: string | null;
  name: string;
  equipment: string | null;
  primary_muscles: string[];
  mechanic: string | null;
  force: string | null;
  image_urls: string[] | null;
}

export interface Substitute {
  name: string;
  equipment: string | null;
  reason: string;
  matched_id: string | null;
  matched_external_id: string | null;
  matched_name: string | null;
  image_url: string | null;
}

/**
 * Avalia se o equipamento do candidato é distinto do exercício original,
 * respeitando a semântica SQL de `equipment IS DISTINCT FROM target_equipment`,
 * inclusive quando nulo ou string vazia.
 */
export function isDistinctFrom(
  equipmentA: string | null | undefined,
  equipmentB: string | null | undefined,
): boolean {
  const normA = equipmentA != null ? equipmentA.trim().toLowerCase() : null;
  const normB = equipmentB != null ? equipmentB.trim().toLowerCase() : null;
  const isNullA = normA == null || normA === "";
  const isNullB = normB == null || normB === "";

  if (isNullA && isNullB) return false;
  if (isNullA || isNullB) return true;
  return normA !== normB;
}

/**
 * Verifica se compartilha ao menos um músculo primário com o exercício alvo.
 */
export function sharesPrimaryMuscle(
  musclesA: string[] | null | undefined,
  musclesB: string[] | null | undefined,
): boolean {
  if (!musclesA || !musclesB || musclesA.length === 0 || musclesB.length === 0) {
    return false;
  }
  const setB = new Set(musclesB.map((m) => m.trim().toLowerCase()));
  return musclesA.some((m) => setB.has(m.trim().toLowerCase()));
}

/**
 * Conta a quantidade de músculos primários em comum.
 */
export function countSharedMuscles(
  musclesA: string[] | null | undefined,
  musclesB: string[] | null | undefined,
): number {
  if (!musclesA || !musclesB || musclesA.length === 0 || musclesB.length === 0) {
    return 0;
  }
  const setB = new Set(musclesB.map((m) => m.trim().toLowerCase()));
  return musclesA.filter((m) => setB.has(m.trim().toLowerCase())).length;
}

/**
 * Filtra e ordena deterministicamente os candidatos por relevância:
 * 1. Prioridade estrita entre níveis de relevância:
 *    - Mais músculos primários em comum (desc)
 *    - Mesma mechanic (desc)
 *    - Mesma force (desc)
 * 2. Dentro de cada nível de relevância:
 *    - Intercalação determinística (rodízio) entre equipamentos para garantir diversidade
 *    - Desempate determinístico por nome alfabético (pt-BR) e ID
 */
export function rankCandidates(
  target: ExerciseRecord,
  pool: ExerciseRecord[],
  limit = MAX_CANDIDATES,
): ExerciseRecord[] {
  const filtered = pool.filter((c) => {
    if (c.id === target.id) return false;
    if (!isDistinctFrom(c.equipment, target.equipment)) return false;
    if (!sharesPrimaryMuscle(c.primary_muscles, target.primary_muscles)) return false;
    return true;
  });

  const normTargetMechanic = target.mechanic?.trim().toLowerCase() ?? null;
  const normTargetForce = target.force?.trim().toLowerCase() ?? null;

  // Mapeia cada candidato com sua pontuação de relevância
  const scored = filtered.map((c) => {
    const sharedMuscles = countSharedMuscles(c.primary_muscles, target.primary_muscles);
    const normCMechanic = c.mechanic?.trim().toLowerCase() ?? null;
    const normCForce = c.force?.trim().toLowerCase() ?? null;
    const sameMechanic = normTargetMechanic && normCMechanic === normTargetMechanic ? 1 : 0;
    const sameForce = normTargetForce && normCForce === normTargetForce ? 1 : 0;

    return {
      candidate: c,
      sharedMuscles,
      sameMechanic,
      sameForce,
    };
  });

  // Ordena os itens por nível de relevância decrescente
  scored.sort((a, b) => {
    if (b.sharedMuscles !== a.sharedMuscles) {
      return b.sharedMuscles - a.sharedMuscles;
    }
    if (b.sameMechanic !== a.sameMechanic) {
      return b.sameMechanic - a.sameMechanic;
    }
    return b.sameForce - a.sameForce;
  });

  // Agrupa em blocos contíguos de mesmo nível de relevância
  const blocks: (typeof scored)[] = [];
  let currentBlock: typeof scored = [];

  for (const item of scored) {
    if (currentBlock.length === 0) {
      currentBlock.push(item);
    } else {
      const prev = currentBlock[0];
      const sameLevel =
        item.sharedMuscles === prev.sharedMuscles &&
        item.sameMechanic === prev.sameMechanic &&
        item.sameForce === prev.sameForce;

      if (sameLevel) {
        currentBlock.push(item);
      } else {
        blocks.push(currentBlock);
        currentBlock = [item];
      }
    }
  }
  if (currentBlock.length > 0) {
    blocks.push(currentBlock);
  }

  // Dentro de cada bloco, intercala os equipamentos por rodízio determinístico
  const result: ExerciseRecord[] = [];

  for (const block of blocks) {
    const byEquipment = new Map<string, ExerciseRecord[]>();
    for (const item of block) {
      const eqKey = item.candidate.equipment ? item.candidate.equipment.trim().toLowerCase() : "";
      const list = byEquipment.get(eqKey) ?? [];
      list.push(item.candidate);
      byEquipment.set(eqKey, list);
    }

    // Ordena deterministicamente os candidatos dentro de cada equipamento por nome e id
    for (const list of byEquipment.values()) {
      list.sort((a, b) => {
        const nameCmp = a.name.localeCompare(b.name, "pt-BR");
        if (nameCmp !== 0) return nameCmp;
        return a.id.localeCompare(b.id);
      });
    }

    // Ordena as chaves de equipamento deterministicamente
    const equipmentKeys = Array.from(byEquipment.keys()).sort((a, b) => {
      return a.localeCompare(b, "pt-BR");
    });

    // Rodízio (round-robin) entre equipamentos
    let hasRemaining = true;
    while (hasRemaining) {
      hasRemaining = false;
      for (const eq of equipmentKeys) {
        const list = byEquipment.get(eq);
        if (list && list.length > 0) {
          result.push(list.shift()!);
          if (list.length > 0) {
            hasRemaining = true;
          }
        }
      }
    }
  }

  return result.slice(0, limit);
}

export function buildPrompt(
  exerciseName: string,
  equipment: string | null,
  candidates: { index: number; name: string; equipment: string | null }[],
): string {
  const candidatesList = candidates
    .map((c) => `${c.index}. ${c.name} (equipamento: ${c.equipment ?? "livre"})`)
    .join("\n");

  return [
    `Você é um treinador de musculação. O exercício "${exerciseName}" (equipamento: ${equipment ?? "livre"}) não pôde ser realizado.`,
    "",
    "Abaixo está a lista numerada de exercícios candidatos disponíveis no nosso catálogo oficial:",
    candidatesList,
    "",
    "Escolha até 3 melhores opções de substituição dentre os candidatos listados acima.",
    "Para cada exercício escolhido, indique o número (índice) correspondente na lista e um motivo curto e convincente em pt-BR.",
    "",
    "Responda EXCLUSIVAMENTE com JSON no seguinte formato:",
    '{"substitutes":[{"index":1,"reason":"Trabalha os mesmos músculos com foco em estabilização usando halteres."}]}',
  ].join("\n");
}

export function formatImageUrl(
  image: string | null | undefined,
  supabaseUrl: string,
): string | null {
  if (!image || typeof image !== "string") return null;
  const trimmed = image.trim();
  if (trimmed === "") return null;
  if (/^https?:\/\//.test(trimmed)) return trimmed;
  return `${supabaseUrl}/storage/v1/object/public/exercise-media/v1/${trimmed}`;
}

export function parseAndValidateLlmResponse(
  rawText: string,
  candidates: ExerciseRecord[],
  supabaseUrl: string,
): Substitute[] {
  let parsed: unknown;
  try {
    const cleaned = rawText
      .replace(/^```json\s*/i, "")
      .replace(/^```\s*/, "")
      .replace(/\s*```$/, "")
      .trim();
    parsed = JSON.parse(cleaned);
  } catch (e) {
    console.error("Falha ao parsear JSON do Gemini:", e);
    return [];
  }

  if (typeof parsed !== "object" || parsed === null) return [];
  const rawSubstitutes = (parsed as { substitutes?: unknown }).substitutes;
  if (!Array.isArray(rawSubstitutes)) return [];

  const validSubstitutes: Substitute[] = [];
  const seenIndices = new Set<number>();

  for (const item of rawSubstitutes) {
    if (validSubstitutes.length >= 3) break;
    if (typeof item !== "object" || item === null) continue;

    const rawIndex = (item as { index?: unknown; id?: unknown }).index ??
      (item as { index?: unknown; id?: unknown }).id;
    const index = typeof rawIndex === "number"
      ? rawIndex
      : parseInt(String(rawIndex ?? ""), 10);

    if (isNaN(index) || index < 1 || index > candidates.length) {
      // Ignora identificador inexistente
      continue;
    }

    if (seenIndices.has(index)) {
      // Ignora identificador repetido
      continue;
    }
    seenIndices.add(index);

    const candidate = candidates[index - 1];
    const rawReason = String((item as { reason?: unknown }).reason ?? "").trim();
    const reason = rawReason !== ""
      ? rawReason
      : "Exercício com foco muscular correspondente e variação de equipamento.";

    const firstImage = Array.isArray(candidate.image_urls) && candidate.image_urls.length > 0
      ? candidate.image_urls[0]
      : null;

    validSubstitutes.push({
      name: candidate.name,
      equipment: candidate.equipment,
      reason,
      matched_id: candidate.id,
      matched_external_id: candidate.external_id,
      matched_name: candidate.name,
      image_url: formatImageUrl(firstImage, supabaseUrl),
    });
  }

  return validSubstitutes;
}

export async function callLLM(apiKey: string, prompt: string): Promise<string> {
  const res = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${MODEL}:generateContent?key=${apiKey}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        contents: [{ parts: [{ text: prompt }] }],
        generationConfig: {
          responseMimeType: "application/json",
          temperature: 0.2,
        },
      }),
    },
  );
  if (!res.ok) {
    const body = await res.text();
    throw new Error(`Gemini HTTP ${res.status}: ${body.slice(0, 300)}`);
  }
  const data = await res.json();
  const text: string | undefined = data?.candidates?.[0]?.content?.parts?.[0]?.text;
  if (!text) throw new Error("Gemini sem texto na resposta");
  return text;
}

export default {
  fetch: withSupabase({ auth: ["user"] }, async (req, ctx) => {
    let exerciseId: unknown;
    try {
      ({ exercise_id: exerciseId } = await req.json());
    } catch (_) {
      return Response.json({ error: "body inválido" }, { status: 400 });
    }
    if (typeof exerciseId !== "string" || exerciseId === "") {
      return Response.json({ error: "exercise_id obrigatório" }, { status: 400 });
    }
    const userId = ctx.userClaims!.id;
    const apiKey = Deno.env.get("GEMINI_API_KEY");
    if (!apiKey) {
      return Response.json({ error: "IA não configurada" }, { status: 503 });
    }

    try {
      return await handle(userId, exerciseId, apiKey, ctx.supabase);
    } catch (e) {
      const message = e instanceof Error ? e.message : String(e);
      console.error("suggest-substitute falhou:", message);
      return Response.json({ error: message }, { status: 500 });
    }
  }),
};

async function handle(
  userId: string,
  exerciseId: string,
  apiKey: string,
  rlsClient: SupabaseClient,
): Promise<Response> {
  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const admin = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );

  // 1. Busca exercício original no catálogo
  const { data: exercise, error } = await rlsClient
    .from("exercise_library")
    .select("id, external_id, name, equipment, primary_muscles, mechanic, force, image_urls")
    .eq("id", exerciseId)
    .maybeSingle();

  if (error) return Response.json({ error: error.message }, { status: 500 });
  if (!exercise) {
    return Response.json({ error: "exercício não encontrado" }, { status: 404 });
  }

  const primaryMuscles: string[] = (exercise.primary_muscles as string[] | null) ?? [];
  if (primaryMuscles.length === 0) {
    return Response.json({ substitutes: [] });
  }

  // 2. Monta pool de candidatos a partir de exercise_library.
  // ATENÇÃO: O corte não pode acontecer antes da ordenação!
  // Buscamos todos os exercícios que compartilham ao menos um músculo primário
  // e excluem o próprio exercício. Usamos .range(0, 9999) para evitar corte por
  // limite padrão do PostgREST.
  const { data: rawCandidates, error: candidatesError } = await rlsClient
    .from("exercise_library")
    .select("id, external_id, name, equipment, primary_muscles, mechanic, force, image_urls")
    .neq("id", exercise.id)
    .overlaps("primary_muscles", primaryMuscles)
    .range(0, 9999);

  if (candidatesError) {
    return Response.json({ error: candidatesError.message }, { status: 500 });
  }

  // 3. Filtra deterministicamente e ordena por relevância (músculos em comum, mechanic, force),
  // limitando aos MAX_CANDIDATES mais relevantes.
  const rankedCandidates = rankCandidates(
    exercise as ExerciseRecord,
    (rawCandidates ?? []) as ExerciseRecord[],
    MAX_CANDIDATES,
  );

  // Sem candidatos: responder {"substitutes":[]} sem chamar o Gemini e sem consumir cota
  if (rankedCandidates.length === 0) {
    return Response.json({ substitutes: [] });
  }

  // 4. Rate limit check: 1 chamada a cada 7 dias para o assistente
  const { data: limit } = await admin
    .from("ai_rate_limits")
    .select("last_called_at")
    .eq("user_id", userId)
    .eq("exercise_id", ASSISTANT_KEY)
    .maybeSingle();
  if (limit) {
    const last = new Date(limit.last_called_at);
    const days = (Date.now() - last.getTime()) / 86_400_000;
    if (days < RATE_LIMIT_DAYS) {
      return Response.json(
        {
          error: "rate_limited",
          next_available_at: new Date(
            last.getTime() + RATE_LIMIT_DAYS * 86_400_000,
          ).toISOString(),
        },
        { status: 429 },
      );
    }
  }

  // 5. Prepara prompt apenas com índice curto, nome em pt-BR e equipamento
  const candidatesForPrompt = rankedCandidates.map((c, i) => ({
    index: i + 1,
    name: c.name,
    equipment: c.equipment,
  }));

  const prompt = buildPrompt(
    exercise.name as string,
    exercise.equipment as string | null,
    candidatesForPrompt,
  );

  const rawLlmResponse = await callLLM(apiKey, prompt);

  // 6. Validação: ignora identificador inexistente ou repetido.
  // Nome, equipamento, ids e imagem vêm SEMPRE do catálogo oficial.
  const substitutes = parseAndValidateLlmResponse(
    rawLlmResponse,
    rankedCandidates,
    supabaseUrl,
  );

  // Não consumir a cota (ai_rate_limits) quando nenhuma sugestão válida for devolvida
  if (substitutes.length === 0) {
    return Response.json({ substitutes: [] });
  }

  // 7. Consome a cota do rate limit apenas quando sugestões válidas são devolvidas
  await admin.from("ai_rate_limits").upsert({
    user_id: userId,
    exercise_id: ASSISTANT_KEY,
    last_called_at: new Date().toISOString(),
  });

  return Response.json({ substitutes });
}
