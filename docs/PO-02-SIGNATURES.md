# PO-02 — сигнатури та передумови операцій

Таблиця описує поточний валідатор. `d` — сира глибина, `c` — `has_collapse`; індекси `a`, `p` — агент і пацієнт.

## Алгебраїчні сигнатури

| Операція | Тип | Додаткова передумова | `d` результату | `c` результату | `last_pol` |
|---|---|---|---|---|---|
| `COPY_GEN` | `S × S ⇀ K` | — | `max(da, dp)` | `ca ∨ cp` | `S->K` |
| `COLLAPSE_K` | `K → O` | без пацієнта | `da + 1` | `true` | `KAPPA` |
| `LIFT_KAPPA_S` | `S ⇀ O` | без пацієнта; `has_sk_copy` або `lift_explicit` | `da + 1` | `true` | `LIFT_KAPPA_S` |
| `SUBJECTIVIZE` | `S × O → S` | — | `max(da, dp)` | `ca ∨ cp` | `S->O` |
| `OBJECTIFY` | `O × S → O` | — | `max(da, dp)` | `ca ∨ cp` | `O->S` |
| `COMPOSE_OO` | `O × O → O` | — | `max(da, dp)` | `ca ∨ cp` | `O->O` |
| `REACT_KAPPA` | `S × O ⇀ S` | `k > 0`, `cp = true` | `max(da, dp)` | `true` | `REACT_KAPPA` |

Прапори результату — OR прапорів входів; `COMPOSE_OO` додає `has_oo_comp`, `COPY_GEN` і `LIFT_KAPPA_S` — `has_sk_copy`, параметри `shifted_applied` і `lax_shift_conflict` — `shifted_kappa`.

`origin` результату: `origin` агента (якщо його немає, `atom(last_pol)`), а за наявності `origin` пацієнта — `compose(агент, пацієнт)`.

`content_sha256` результату: SHA-256 від `agent:OP`, а для бінарних операцій — від `agent:OP:patient`.

## Передумови гейта (не частина алгебри)

Для всіх операцій: `k ≥ 0`; однакові `trace_id` і `k` у входів та запиту; непорожні `node_id`; коректний `content_sha256`; агент має хоча б одне джерело-документ; немає порожніх `source_ids`; `acl_valid`; `d ≥ 0`; не більше одного різного `subject:`.

## Типізація тверджень

| Твердження | Статус типів |
|---|---|
| LC (початкова аксіома) | некоректно типізована, відкликана |
| LC-кандидат із `LIFT_KAPPA_S` | коректна, обидві сторони в `O` |
| AP, NA на `COMPOSE_OO` | коректні, усі операнди й результати в `O` |

## Відкриті зауваження

1. Узагальнене `op` з вихідного документа **не визначається лише режимами**: пару `(S, O)` мають і `SUBJECTIVIZE`, і `REACT_KAPPA`. Тому запис `op(a, p)` чи `Φ_a(x)` потребує назви операції.

## Спостережуваний результат гейта

Невизначена або відхилена операція: `block`, без вихідного вузла. Інакше вердикт `warn`, якщо є хоч одне попередження, і `allow` — якщо немає.

| Попередження (у такому порядку) | Умова |
|---|---|
| `EXPLICIT_LIFT_WITHOUT_SK_COPY` | `LIFT_KAPPA_S` без `has_sk_copy` |
| `COLLAPSED_PATIENT_WITHOUT_PRIMARY_CITATION` | `SUBJECTIVIZE`, пацієнт колапсований, `has_primary_citation = false` |
| `OO_COMPOSITION_DRIFT_RISK` | `COMPOSE_OO` |
| `LAX_SHIFT_DETECTED` | `lax_shift_conflict` |
| `DEPTH_THRESHOLD_REACHED` | задано `depth_threshold = τ` і сира глибина хоч одного входу `≥ τ`; вимагає NLI |

`τ < 0` відхиляється (`INVALID_DEPTH_THRESHOLD`), як і `τ > k` (`DEPTH_THRESHOLD_ABOVE_K`).

`requires_nli_check` істинний для `block`, `OBJECTIFY`, `COMPOSE_OO`, `REACT_KAPPA`, за `lax_shift_conflict`, за попередження про цитування та для `COPY_GEN` з `d_eff ≥ 1`.

`source_ids` результату: джерела агента, потім пацієнта, без повторів і в тому самому порядку.
