// Testes da lógica pura de suggest-substitute (Deno compatible)
//
// Executável com: deno test index_test.ts
import {
  isDistinctFrom,
  sharesPrimaryMuscle,
  countSharedMuscles,
  rankCandidates,
  parseAndValidateLlmResponse,
  buildPrompt,
  MAX_CANDIDATES,
  type ExerciseRecord,
} from "./index.ts";

declare const Deno: {
  test: (name: string, fn: () => void | Promise<void>) => void;
};

function assert(condition: boolean, msg = "Assertion failed") {
  if (!condition) throw new Error(msg);
}

function assertEquals<T>(actual: T, expected: T, msg = "") {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(
      `${msg} - Expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`,
    );
  }
}

// 1. Testes de isDistinctFrom
export function testIsDistinctFrom() {
  assert(!isDistinctFrom(null, null), "ambos nulos não são distintos");
  assert(!isDistinctFrom("", null), "vazio e nulo não são distintos");
  assert(!isDistinctFrom("barbell", "barbell"), "mesmo equipamento");
  assert(!isDistinctFrom("Barbell ", "barbell"), "mesmo equipamento com case/trim");
  assert(isDistinctFrom("barbell", "dumbbell"), "equipamentos diferentes");
  assert(isDistinctFrom(null, "dumbbell"), "nulo e dumbbell são distintos");
  assert(isDistinctFrom("barbell", null), "barbell e nulo são distintos");
}

// 2. Testes de músculos primários
export function testPrimaryMuscles() {
  const targetMuscles = ["chest", "triceps"];

  assert(sharesPrimaryMuscle(["chest"], targetMuscles), "compartilha chest");
  assert(sharesPrimaryMuscle(["Triceps", "shoulders"], targetMuscles), "compartilha triceps case-insensitive");
  assert(!sharesPrimaryMuscle(["biceps", "lats"], targetMuscles), "não compartilha nenhum");
  assert(!sharesPrimaryMuscle([], targetMuscles), "lista vazia");

  assertEquals(countSharedMuscles(["chest"], targetMuscles), 1);
  assertEquals(countSharedMuscles(["chest", "triceps"], targetMuscles), 2);
  assertEquals(countSharedMuscles(["legs"], targetMuscles), 0);
}

// 3. Testes de ordenação determinística e filtro de candidatos (rankCandidates)
export function testRankCandidates() {
  const target: ExerciseRecord = {
    id: "target-1",
    external_id: "bench_press",
    name: "Supino Reto com Barra",
    equipment: "barbell",
    primary_muscles: ["chest", "triceps"],
    mechanic: "compound",
    force: "push",
    image_urls: null,
  };

  const pool: ExerciseRecord[] = [
    {
      id: "target-1", // Próprio exercício -> deve ser excluído
      external_id: "bench_press",
      name: "Supino Reto com Barra",
      equipment: "barbell",
      primary_muscles: ["chest", "triceps"],
      mechanic: "compound",
      force: "push",
      image_urls: null,
    },
    {
      id: "cand-same-eq", // Mesmo equipamento -> deve ser excluído
      external_id: "incline_barbell",
      name: "Supino Inclinado com Barra",
      equipment: "barbell",
      primary_muscles: ["chest"],
      mechanic: "compound",
      force: "push",
      image_urls: null,
    },
    {
      id: "cand-no-muscle", // Sem músculo primário em comum -> excluído
      external_id: "squat",
      name: "Agachamento Livre",
      equipment: "dumbbell",
      primary_muscles: ["quadriceps"],
      mechanic: "compound",
      force: "push",
      image_urls: null,
    },
    {
      id: "cand-1-muscle-isolation", // 1 músculo em comum, mechanic diferente
      external_id: "cable_crossover",
      name: "Crucifixo no Cabo",
      equipment: "cable",
      primary_muscles: ["chest"],
      mechanic: "isolation",
      force: "push",
      image_urls: null,
    },
    {
      id: "cand-2-muscles-compound", // 2 músculos em comum, mesma mechanic e mesma force -> TOP 1
      external_id: "dumbbell_bench",
      name: "Supino com Halteres",
      equipment: "dumbbell",
      primary_muscles: ["chest", "triceps"],
      mechanic: "compound",
      force: "push",
      image_urls: ["https://media/db_bench.jpg"],
    },
    {
      id: "cand-1-muscle-compound-push", // 1 músculo em comum, compound, push -> TOP 2
      external_id: "machine_press",
      name: "Supino na Máquina",
      equipment: "machine",
      primary_muscles: ["chest"],
      mechanic: "compound",
      force: "push",
      image_urls: null,
    },
  ];

  const ranked = rankCandidates(target, pool, 10);

  // Deve conter 3 candidatos válidos mantendo a prioridade entre níveis
  assertEquals(ranked.length, 3);
  assertEquals(ranked[0].id, "cand-2-muscles-compound");
  assertEquals(ranked[1].id, "cand-1-muscle-compound-push");
  assertEquals(ranked[2].id, "cand-1-muscle-isolation");
}

// 4. Teste de rodízio de equipamentos com candidatos concentrados no início do alfabeto e excedendo o limite
export function testRankCandidatesEquipmentInterleaving() {
  const target: ExerciseRecord = {
    id: "target-bench",
    external_id: "bench_press",
    name: "Supino Reto com Barra",
    equipment: "barbell",
    primary_muscles: ["chest"],
    mechanic: "compound",
    force: "push",
    image_urls: null,
  };

  // Cria 46 halteres com nomes no início do alfabeto ("Aparelho Halter 01" .. "Aparelho Halter 46")
  const pool: ExerciseRecord[] = [];
  for (let i = 1; i <= 46; i++) {
    const num = i.toString().padLeft ? i.toString().padStart(2, "0") : (i < 10 ? `0${i}` : `${i}`);
    pool.push({
      id: `db-${num}`,
      external_id: `db_${num}`,
      name: `Aparelho Halter ${num}`,
      equipment: "dumbbell",
      primary_muscles: ["chest"],
      mechanic: "compound",
      force: "push",
      image_urls: null,
    });
  }

  // Adiciona 2 cabos e 2 máquinas com nomes no fim do alfabeto ("Z_...")
  pool.push(
    {
      id: "z-cable-1",
      external_id: "cable_1",
      name: "Z_Crucifixo no Cabo 1",
      equipment: "cable",
      primary_muscles: ["chest"],
      mechanic: "compound",
      force: "push",
      image_urls: null,
    },
    {
      id: "z-cable-2",
      external_id: "cable_2",
      name: "Z_Crucifixo no Cabo 2",
      equipment: "cable",
      primary_muscles: ["chest"],
      mechanic: "compound",
      force: "push",
      image_urls: null,
    },
    {
      id: "z-machine-1",
      external_id: "machine_1",
      name: "Z_Supino na Máquina 1",
      equipment: "machine",
      primary_muscles: ["chest"],
      mechanic: "compound",
      force: "push",
      image_urls: null,
    },
    {
      id: "z-machine-2",
      external_id: "machine_2",
      name: "Z_Supino na Máquina 2",
      equipment: "machine",
      primary_muscles: ["chest"],
      mechanic: "compound",
      force: "push",
      image_urls: null,
    },
  );

  // Total de 50 candidatos, todos no mesmo nível de relevância biomecânica
  assertEquals(pool.length, 50);

  const ranked = rankCandidates(target, pool, MAX_CANDIDATES);

  // O limite MAX_CANDIDATES (40) é respeitado
  assertEquals(ranked.length, 40);

  // Sem rodízio, os 46 halteres 'A...' ocupariam todas as 40 vagas.
  // Com rodízio entre equipamentos, os exercícios de cabo e máquina com nome 'Z...'
  // são intercalados e obrigatoriamente incluídos na lista final.
  assert(ranked.some((c) => c.id === "z-cable-1"), "deve incluir z-cable-1");
  assert(ranked.some((c) => c.id === "z-cable-2"), "deve incluir z-cable-2");
  assert(ranked.some((c) => c.id === "z-machine-1"), "deve incluir z-machine-1");
  assert(ranked.some((c) => c.id === "z-machine-2"), "deve incluir z-machine-2");

  // Primeira rodada de rodízio: "cable", "dumbbell", "machine" (ordem alfabética das chaves de equipamento)
  assertEquals(ranked[0].equipment, "cable");
  assertEquals(ranked[0].id, "z-cable-1");
  assertEquals(ranked[1].equipment, "dumbbell");
  assertEquals(ranked[1].id, "db-01");
  assertEquals(ranked[2].equipment, "machine");
  assertEquals(ranked[2].id, "z-machine-1");
}

// 5. Testes de validação da resposta do Gemini (parseAndValidateLlmResponse)
export function testParseAndValidateLlmResponse() {
  const candidates: ExerciseRecord[] = [
    {
      id: "db-1",
      external_id: "dumbbell_press",
      name: "Supino com Halteres",
      equipment: "dumbbell",
      primary_muscles: ["chest"],
      mechanic: "compound",
      force: "push",
      image_urls: ["db_press.jpg"],
    },
    {
      id: "cable-1",
      external_id: "cable_fly",
      name: "Crucifixo no Cabo",
      equipment: "cable",
      primary_muscles: ["chest"],
      mechanic: "isolation",
      force: "push",
      image_urls: ["https://cdn.example.com/cable.jpg"],
    },
  ];

  const supabaseUrl = "https://mock.supabase.co";

  const jsonWithFence = `\`\`\`json
  {
    "substitutes": [
      { "index": 1, "reason": "Ótima ativação peitoral com estabilização." },
      { "index": 2, "reason": "Tensão contínua no peitoral." },
      { "index": 99, "reason": "Índice inexistente deve ser ignorado." },
      { "index": 1, "reason": "Índice repetido deve ser ignorado." }
    ]
  }
  \`\`\``;

  const result = parseAndValidateLlmResponse(jsonWithFence, candidates, supabaseUrl);

  assertEquals(result.length, 2);
  assertEquals(result[0].matched_id, "db-1");
  assertEquals(result[0].matched_name, "Supino com Halteres");
  assertEquals(result[0].name, "Supino com Halteres");
  assertEquals(result[0].equipment, "dumbbell");
  assertEquals(result[0].reason, "Ótima ativação peitoral com estabilização.");
  assertEquals(
    result[0].image_url,
    "https://mock.supabase.co/storage/v1/object/public/exercise-media/v1/db_press.jpg",
  );

  assertEquals(result[1].matched_id, "cable-1");
  assertEquals(result[1].matched_name, "Crucifixo no Cabo");
  assertEquals(result[1].image_url, "https://cdn.example.com/cable.jpg");

  const brokenResult = parseAndValidateLlmResponse("{ broken json", candidates, supabaseUrl);
  assertEquals(brokenResult, []);
}

// 6. Teste de buildPrompt
export function testBuildPrompt() {
  const prompt = buildPrompt("Supino Reto", "barbell", [
    { index: 1, name: "Supino com Halteres", equipment: "dumbbell" },
  ]);
  assert(prompt.includes("Supino Reto"), "inclui nome do exercício original");
  assert(prompt.includes("1. Supino com Halteres (equipamento: dumbbell)"), "inclui candidato formatado");
  assert(prompt.includes("pt-BR"), "pede motivo em pt-BR");
}

// Registro formal no executor do Deno
Deno.test("isDistinctFrom respeita semântica SQL de IS DISTINCT FROM", testIsDistinctFrom);
Deno.test("primaryMuscles detecta overlap e contagem", testPrimaryMuscles);
Deno.test("rankCandidates prioriza níveis de relevância", testRankCandidates);
Deno.test(
  "rankCandidates intercala equipamentos em rodízio quando concentrados no início do alfabeto",
  testRankCandidatesEquipmentInterleaving,
);
Deno.test("parseAndValidateLlmResponse valida índices e dados do catálogo", testParseAndValidateLlmResponse);
Deno.test("buildPrompt inclui candidatos formatados e orientações pt-BR", testBuildPrompt);
