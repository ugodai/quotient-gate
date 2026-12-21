# Повний експорт: Фактор-алгебра $\mathcal{Q}_k$ (`0.3-lax`) та аудит галюцинацій у RAG / Multi-Agent системах

Цей документ містить повний контекст проєкту: математичну специфікацію $\mathcal{Q}_k$, порівняння з науковими/інженерними аналогами, архітектуру контролю галюцинацій, JSON/SQL-схеми метаданих, Python-валідатор переходів і бенчмарк-скрипт для A/B-тестування проти простого DAG.

---

## 1. Специфікація фактор-алгебри $\mathcal{Q}_k$ (`0.3-lax`)

- **Версія:** `0.3-lax` | **Нотація:** `op(агент, пацієнт)` | **Колапс:** $\kappa$ | **Підняття:** $\widehat{\kappa}_S$ (`LIFT_KAPPA_S`) | **Інваріант:** $I \in \mathcal{I}$

### 1.1. Визначення
- **Модальний носій:** $M = \Sigma \times \mathcal{I}$, де $\Sigma = \{S, K, O\}$ — режими одного Суб'єкта ($S$ — активний, $K$ — копія, $O$ — зафіксований/об'єктний), $\mathcal{I}$ — простір інваріантів історії.
- **Канонічна нормалізація:**
  $$\operatorname{nf}_k(I) = \bigl(\mathrm{origin\_pol},\; \mathrm{mid\_flags},\; \mathrm{last\_pol}\bigr)$$
  де $\mathrm{mid\_flags}$ містить монотонні булеві прапори внутрішніх подій (`has_oo_comp`, `has_sk_copy`, `shifted_kappa`).
- **Проєкція рівня $k \in \mathbb{N}_0$:**
  $$\rho_k(I) = \bigl(\mathrm{has\_collapse}(\kappa, I),\; \min(d_\kappa(I), k),\; \operatorname{nf}_k(I)\bigr)$$
- **Еквівалентність, конгруенція та зсувний порядок:**
  - $I_1 \sim_k I_2 \iff \rho_k(I_1) = \rho_k(I_2)$
  - $(\sigma_1, I_1) \equiv_k (\sigma_2, I_2) \iff \sigma_1 = \sigma_2 \land I_1 \sim_k I_2$
  - $x \preceq_{\mathrm{lax}} y$ — квазіпорядок зсуву слідів колапсу (монотонність `has_collapse` та узгодженість $\min(d_\kappa, k)$ без вимоги $x \equiv_k y$).
- **Фактор-алгебра:** $\mathcal{Q}_k = M / {\equiv_k}$ з елементами $[\sigma, I]_k$.
- **Оператори:**
  - $\overline{\operatorname{op}}([a]_k, [p]_k) = [\operatorname{op}(a, p)]_k$
  - $\Phi_a(x) \equiv \overline{\operatorname{op}}([S, I_a]_k, x)$, $\Psi_p(x) \equiv \overline{\operatorname{op}}([O, I_p]_k, x)$
  - $\overline{\kappa}([K, d]_k) = [O, \min(d+1, k)]_k$
  - $\widehat{\kappa}_S([S, I]_k) \rightharpoonup [O, I']_k$ (часткове підняття при $\mathrm{can\_lift}(S, I)$, див. аксіому 7)
  - $\overline{\operatorname{react}}_\kappa([S, d_a]_k, [O, d_o]_k) \rightharpoonup [S, \max(d_a, d_o)]_k$ (при $\mathrm{has\_collapse}(\kappa, I_O) = \top$).

### 1.2. Аксіоми
1. **Єдність носія:** $S, K, O$ — стани одного Суб'єкта, а не сторонні типи.
2. **Конгруенція:** для фіксованої полярності $e = \operatorname{pol}(\sigma_a, \sigma_p)$ та детермінованого `nf_merge` відношення $\equiv_k$ зберігається на скінченних деревах виразів і під повторним $\overline{\operatorname{react}}_\kappa$.
3. **Полярна асиметрія (AP):** $\overline{\operatorname{op}}$ некомутативний.
4. **Неасоціативність (NA):** $\overline{\operatorname{op}}(\overline{\operatorname{op}}(a, o_1), o_2) \neq \overline{\operatorname{op}}(a, \overline{\operatorname{op}}(o_1, o_2))$ за рахунок збереження `nf_k`.
5. **Lax-комутування (LC):** $\overline{\kappa}(\overline{\operatorname{op}}(a, p)) \preceq_{\mathrm{lax}} \overline{\operatorname{op}}(\overline{\kappa}(a), \overline{\kappa}(p))$, фіксуючи зсув через `shifted_kappa = true`.
6. **Незабування колапсу:** $\overline{\kappa}$ і $\widehat{\kappa}_S$ не стирають походження; реактивація вимагає $\mathrm{has\_collapse}(\kappa, I_O) = \top$ і не ототожнює відновлений $S$ із первинним $[S, 0]_k$.
7. **Часткове підняття (`LIFT_KAPPA_S`):** визначено лише за умови $\mathrm{can\_lift}(S, I)$ (`has_sk_copy = true` або `lift_explicit = true`). Фіксує `last_pol = LIFT_KAPPA_S`, `has_collapse = true`, `d_kappa + 1` (з насиченням на $k$).

### 1.3. Таблиця переходів
| Перехід / Операція | Вхід (агент, пацієнт) | Умова | Вихід у $\mathcal{Q}_k$ | Оновлення інваріанта / слід |
| :--- | :--- | :--- | :--- | :--- |
| Породження копії | $([S, d_a]_k, [S, d_p]_k)$ | — | $[K, \max(d_a, d_p)]_k$ | `nf_merge` з `(S, K)`, `has_sk_copy = true` |
| Колапс $\overline{\kappa}$ | $[K, d]_k$ | — | $[O, \min(d+1, k)]_k$ | `has_collapse = true`, `d_kappa + 1`, мітка $\kappa$ |
| Підняття $\widehat{\kappa}_S$ | $[S, d]_k$ | $\mathrm{can\_lift}(S, I)$ | $[O, \min(d+1, k)]_k$ | `has_collapse = true`, `d_kappa + 1`, `last_pol = LIFT_KAPPA_S` |
| Суб'єктивікація | $([S, d_a]_k, [O, d_o]_k)$ | — | $[S, \max(d_a, d_o)]_k$ | `nf_merge` з `(S, O)` |
| Об'єктифікація | $([O, d_o]_k, [S, d_a]_k)$ | — | $[O, \max(d_a, d_o)]_k$ | `nf_merge` з `(O, S)` |
| Композиція | $([O, d_1]_k, [O, d_2]_k)$ | — | $[O, \max(d_1, d_2)]_k$ | `nf_merge` з `(O, O)`, `has_oo_comp = true` |
| Реактивація $\overline{\operatorname{react}}_\kappa$ | $([S, d_a]_k, [O, d_o]_k)$ | $\mathrm{has\_collapse}=\top$ | $[S, \max(d_a, d_o)]_k$ | Додає `react(κ)` без стирання $\kappa$ або `mid_flags` |

### 1.4. Режими $k$
- **$k = 0$:** 3-елементний марковський колапс; $\overline{\operatorname{react}}_\kappa$ втрачає коректність.
- **$k = 1$:** мінімальна скінченна фактор-алгебра зі збереженням (AP), (NA), (LC) та `LIFT_KAPPA_S`.
- **$k = \infty$:** вільна алгебра історії $\mathcal{Q}_\infty \cong M$ без склеювання.

### 1.5. Виявлені зауваження до вихідного псевдокоду
- У `lift_kappa_s` значення `d_kappa = state.inv.d_kappa + 1` оновлювалось без насичення `min(..., k)`.
- `react_kappa` було описано в аксіомах/таблиці, але не винесено окремою функцією.

---

## 2. Аналоги та практичні кейси

### Аналоги
- **Provenance semirings** — напівкільця походження даних у БД та логіці.
- **Скінченні абстракції / бісимуляція / $k$-обмежений лінеадж** — стиснення історії з контролем втрати точності.
- **Lax-морфізми та 2-категорійні алгебри** — напрямлений зсув/ослаблення замість строгої рівності.
- **Операди / неасоціативні алгебри** — залежність результату від порядку та дужок.
- **Coeffects / Graded monads / Capability systems** — контроль режимів роботи з ресурсами без «тихого забування» походження.

### Основні практичні кейси
1. **Аудит і контроль галюцинацій у multi-agent / RAG-системах** (деталізовано нижче).
2. **Data Governance / GDPR** — анонімізація ($\kappa$), монотонна оцінка ризику ($\preceq_{\mathrm{lax}}$), вимога явного дозволу перед деідентифікацією (`can_lift`).
3. **Статичний аналіз, збірки та query planners** — інвалідація кешу за класом еквівалентності історії $\equiv_k$.
4. **OSINT, журналістика, юридичний proof-chain** — відстеження ланцюжків переказу та `has_oo_comp`.
5. **Кібербезпека / threat hunting** — виявлення ескалації привілеїв через нелегітимне підняття артефакту (`LIFT_KAPPA_S`).

---

## 3. Архітектура RAG / Multi-Agent аудиту на базі $\mathcal{Q}_k$

### Мапінг
| Елемент $\mathcal{Q}_k$ | Роль у RAG / multi-agent |
| :--- | :--- |
| $S$ | Активний агент-синтезатор, planner, tool-caller |
| $K$ | Скопійований чанк, цитата, пересланий контекст між агентами |
| $O$ | Верифіковане джерело, schema-validated tool output, заморожений меморандум |
| $\overline{\kappa}$ | Chunk compression, summarisation, PII redaction |
| $\widehat{\kappa}_S$ (`LIFT_KAPPA_S`) | Перетворення висновку агента на «опорний факт» |
| $\overline{\operatorname{react}}_\kappa$ | Повторне залучення раніше згорнутого факту після нового retrieval/ACL |

### Класи галюцинацій, які ловлять інваріанти
1. **Echo-chamber** (`has_sk_copy` + повторний синтез як нібито незалежні підтвердження).
2. **Телефонний ефект композиції** (`has_oo_comp` при зливанні двох стиснутих довідок).
3. **Прихований дрейф після стиснення** (`shifted_kappa` / $\preceq_{\mathrm{lax}}$).
4. **Нелегітимна канонізація гіпотези** (`LIFT_KAPPA_S` без `has_sk_copy` та без `lift_explicit`).

### Роль у пайплайні
$\mathcal{Q}_k$ **не замінює** NLI/LLM-as-a-judge (бо не знає семантики тексту), а працює як **детермінований структурний policy gate**, який блокує очевидні порушення та спрямовує дорогу семантичну перевірку лише на ризиковані гілки (`requires_nli_check = true`).

---

## 4. JSON Schema та PostgreSQL-схема

### 4.1. JSON Schema (`qk-rag-provenance.v1.json`)
```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "https://example.local/schemas/qk-rag-provenance.v1.json",
  "title": "QK Rag Provenance Envelope",
  "type": "object",
  "required": ["node_id", "trace_id", "k_level", "sigma", "invariant", "sources"],
  "properties": {
    "node_id": { "type": "string", "format": "uuid" },
    "trace_id": { "type": "string", "minLength": 1 },
    "parent_node_ids": {
      "type": "array",
      "items": { "type": "string", "format": "uuid" },
      "maxItems": 2
    },
    "k_level": { "type": "integer", "minimum": 0 },
    "sigma": { "type": "string", "enum": ["S", "K", "O"] },
    "invariant": {
      "type": "object",
      "required": ["has_collapse", "d_kappa", "nf"],
      "properties": {
        "has_collapse": { "type": "boolean" },
        "d_kappa": { "type": "integer", "minimum": 0 },
        "nf": {
          "type": "object",
          "required": ["origin_pol", "mid_flags", "last_pol"],
          "properties": {
            "origin_pol": { "type": ["string", "null"] },
            "mid_flags": {
              "type": "object",
              "required": ["has_oo_comp", "has_sk_copy", "shifted_kappa"],
              "properties": {
                "has_oo_comp": { "type": "boolean" },
                "has_sk_copy": { "type": "boolean" },
                "shifted_kappa": { "type": "boolean" }
              },
              "additionalProperties": false
            },
            "last_pol": { "type": ["string", "null"] }
          },
          "additionalProperties": false
        }
      },
      "additionalProperties": false
    },
    "sources": {
      "type": "array",
      "items": {
        "type": "object",
        "required": ["source_type", "source_id", "content_sha256"],
        "properties": {
          "source_type": { "type": "string", "enum": ["chunk", "tool_output", "agent_msg", "policy_doc"] },
          "source_id": { "type": "string" },
          "content_sha256": { "type": "string", "pattern": "^[a-f0-9]{64}$" },
          "acl_epoch": { "type": "integer", "minimum": 0 }
        }
      }
    },
    "audit_flags": {
      "type": "object",
      "properties": {
        "requires_nli_check": { "type": "boolean" },
        "policy_verdict": { "type": "string", "enum": ["allow", "warn", "block"] },
        "reasons": { "type": "array", "items": { "type": "string" } }
      }
    }
  }
}
```

### 4.2. SQL-схема (PostgreSQL)
```sql
CREATE TYPE qk_sigma AS ENUM ('S', 'K', 'O');
CREATE TYPE qk_op AS ENUM (
  'COPY_GEN',       -- (S, S) -> K
  'COLLAPSE_K',     -- K -> O (kappa_bar)
  'LIFT_KAPPA_S',   -- S -> O (partial lift)
  'SUBJECTIVIZE',   -- (S, O) -> S
  'OBJECTIFY',      -- (O, S) -> O
  'COMPOSE_OO',     -- (O, O) -> O
  'REACT_KAPPA'     -- (S, O) -> S when has_collapse(O) = true
);
CREATE TYPE gate_verdict AS ENUM ('allow', 'warn', 'block');

CREATE TABLE rag_provenance_nodes (
  node_id          UUID PRIMARY KEY,
  trace_id         TEXT NOT NULL,
  k_level          SMALLINT NOT NULL CHECK (k_level >= 0),
  sigma            qk_sigma NOT NULL,
  has_collapse     BOOLEAN NOT NULL DEFAULT FALSE,
  d_kappa_raw      INT NOT NULL CHECK (d_kappa_raw >= 0),
  d_kappa_eff      INT GENERATED ALWAYS AS (LEAST(d_kappa_raw, k_level)) STORED,
  origin_pol       TEXT,
  last_pol         TEXT,
  has_oo_comp      BOOLEAN NOT NULL DEFAULT FALSE,
  has_sk_copy      BOOLEAN NOT NULL DEFAULT FALSE,
  shifted_kappa    BOOLEAN NOT NULL DEFAULT FALSE,
  rho_k_hash       CHAR(64) NOT NULL,
  content_sha256   CHAR(64) NOT NULL,
  policy_verdict   gate_verdict NOT NULL DEFAULT 'allow',
  requires_nli     BOOLEAN NOT NULL DEFAULT FALSE,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_prov_trace ON rag_provenance_nodes (trace_id, created_at);
CREATE INDEX idx_prov_rho_k ON rag_provenance_nodes (k_level, sigma, rho_k_hash);
CREATE INDEX idx_prov_audit ON rag_provenance_nodes (policy_verdict, requires_nli)
  WHERE policy_verdict <> 'allow' OR requires_nli;

CREATE TABLE rag_provenance_edges (
  edge_id          BIGSERIAL PRIMARY KEY,
  trace_id         TEXT NOT NULL,
  op               qk_op NOT NULL,
  agent_node_id    UUID NOT NULL REFERENCES rag_provenance_nodes(node_id),
  patient_node_id  UUID REFERENCES rag_provenance_nodes(node_id),
  output_node_id   UUID NOT NULL REFERENCES rag_provenance_nodes(node_id),
  lift_explicit    BOOLEAN NOT NULL DEFAULT FALSE,
  shifted_applied  BOOLEAN NOT NULL DEFAULT FALSE,
  acl_valid        BOOLEAN NOT NULL DEFAULT TRUE,
  gate_verdict     gate_verdict NOT NULL DEFAULT 'allow',
  gate_reason      TEXT,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_edges_output ON rag_provenance_edges (output_node_id);
CREATE INDEX idx_edges_trace_op ON rag_provenance_edges (trace_id, op);

CREATE TABLE rag_node_sources (
  node_id          UUID NOT NULL REFERENCES rag_provenance_nodes(node_id) ON DELETE CASCADE,
  source_type      TEXT NOT NULL,
  source_id        TEXT NOT NULL,
  content_sha256   CHAR(64) NOT NULL,
  acl_epoch        INT NOT NULL DEFAULT 0,
  PRIMARY KEY (node_id, source_type, source_id)
);
```

---

## 5. Python-валідатор переходів $\mathcal{Q}_k$ та Policy Gate

```python
from __future__ import annotations

from dataclasses import dataclass, field
import hashlib
import json
from typing import Literal, Optional

Sigma = Literal["S", "K", "O"]
OpName = Literal[
    "COPY_GEN",
    "COLLAPSE_K",
    "LIFT_KAPPA_S",
    "SUBJECTIVIZE",
    "OBJECTIFY",
    "COMPOSE_OO",
    "REACT_KAPPA",
]
Verdict = Literal["allow", "warn", "block"]


@dataclass(frozen=True)
class MidFlags:
    has_oo_comp: bool = False
    has_sk_copy: bool = False
    shifted_kappa: bool = False


@dataclass(frozen=True)
class NormalForm:
    origin_pol: Optional[str]
    mid_flags: MidFlags
    last_pol: Optional[str]


@dataclass(frozen=True)
class Invariant:
    has_collapse: bool
    d_kappa_raw: int
    nf: NormalForm


@dataclass(frozen=True)
class ProvenanceNode:
    node_id: str
    trace_id: str
    k_level: int
    sigma: Sigma
    invariant: Invariant
    content_sha256: str
    source_ids: tuple[str, ...] = ()
    acl_valid: bool = True


@dataclass(frozen=True)
class TransitionRequest:
    trace_id: str
    k_level: int
    op: OpName
    agent: ProvenanceNode
    patient: Optional[ProvenanceNode] = None
    lift_explicit: bool = False
    shifted_applied: bool = False
    has_primary_citation: bool = False
    lax_shift_conflict: bool = False


@dataclass
class GateDecision:
    verdict: Verdict
    requires_nli_check: bool
    reasons: list[str] = field(default_factory=list)
    output_node: Optional[ProvenanceNode] = None
    computed_rho_k_hash: str = ""


def compute_rho_k_hash(node: ProvenanceNode) -> str:
    d_eff = min(node.invariant.d_kappa_raw, node.k_level)
    payload = {
        "k_level": node.k_level,
        "sigma": node.sigma,
        "has_collapse": node.invariant.has_collapse,
        "d_kappa_eff": d_eff,
        "origin_pol": node.invariant.nf.origin_pol,
        "last_pol": node.invariant.nf.last_pol,
        "mid_flags": {
            "has_oo_comp": node.invariant.nf.mid_flags.has_oo_comp,
            "has_sk_copy": node.invariant.nf.mid_flags.has_sk_copy,
            "shifted_kappa": node.invariant.nf.mid_flags.shifted_kappa,
        },
    }
    canonical = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(canonical).hexdigest()


def _merge_mid_flags(
    a: MidFlags,
    p: Optional[MidFlags],
    op: OpName,
    shifted_applied: bool,
) -> MidFlags:
    p_flags = p or MidFlags()
    return MidFlags(
        has_oo_comp=a.has_oo_comp or p_flags.has_oo_comp or (op == "COMPOSE_OO"),
        has_sk_copy=(
            a.has_sk_copy
            or p_flags.has_sk_copy
            or (op in ("COPY_GEN", "LIFT_KAPPA_S"))
        ),
        shifted_kappa=a.shifted_kappa or p_flags.shifted_kappa or shifted_applied,
    )


def validate_and_apply_transition(req: TransitionRequest, output_node_id: str) -> GateDecision:
    reasons: list[str] = []
    verdict: Verdict = "allow"
    requires_nli = False

    def block(reason: str) -> GateDecision:
        reasons.append(reason)
        return GateDecision("block", True, reasons, None, "")

    def warn(reason: str) -> None:
        nonlocal verdict
        if verdict != "block":
            verdict = "warn"
        reasons.append(reason)

    a, p = req.agent, req.patient
    if req.k_level < 0:
        return block("INVALID_K_LEVEL")
    if a.k_level != req.k_level or (p is not None and p.k_level != req.k_level):
        return block("K_LEVEL_MISMATCH")

    if req.op == "COPY_GEN":
        if p is None or not (a.sigma == "S" and p.sigma == "S"):
            return block("INVALID_SIGMA_COPY_GEN")
        out_sigma, pol_label = "K", "S->K"
        d_raw = max(a.invariant.d_kappa_raw, p.invariant.d_kappa_raw)
        has_collapse = a.invariant.has_collapse or p.invariant.has_collapse
        if min(d_raw, req.k_level) >= 1:
            requires_nli = True
    elif req.op == "COLLAPSE_K":
        if a.sigma != "K":
            return block("INVALID_SIGMA_COLLAPSE_K")
        out_sigma, pol_label = "O", "KAPPA"
        d_raw = a.invariant.d_kappa_raw + 1
        has_collapse = True
    elif req.op == "LIFT_KAPPA_S":
        if a.sigma != "S":
            return block("INVALID_SIGMA_LIFT_KAPPA_S")
        if not (a.invariant.nf.mid_flags.has_sk_copy or req.lift_explicit):
            return block("ILLEGAL_LIFT_KAPPA_S_NO_COPY_OR_EXPLICIT_MODE")
        out_sigma, pol_label = "O", "LIFT_KAPPA_S"
        d_raw = a.invariant.d_kappa_raw + 1
        has_collapse = True
        if not a.invariant.nf.mid_flags.has_sk_copy and req.lift_explicit:
            warn("EXPLICIT_LIFT_WITHOUT_SK_COPY")
    elif req.op == "SUBJECTIVIZE":
        if p is None or not (a.sigma == "S" and p.sigma == "O"):
            return block("INVALID_SIGMA_SUBJECTIVIZE")
        out_sigma, pol_label = "S", "S->O"
        d_raw = max(a.invariant.d_kappa_raw, p.invariant.d_kappa_raw)
        has_collapse = a.invariant.has_collapse or p.invariant.has_collapse
        if p.invariant.has_collapse and not req.has_primary_citation:
            warn("COLLAPSED_PATIENT_WITHOUT_PRIMARY_CITATION")
            requires_nli = True
    elif req.op == "OBJECTIFY":
        if p is None or not (a.sigma == "O" and p.sigma == "S"):
            return block("INVALID_SIGMA_OBJECTIFY")
        out_sigma, pol_label = "O", "O->S"
        d_raw = max(a.invariant.d_kappa_raw, p.invariant.d_kappa_raw)
        has_collapse = a.invariant.has_collapse or p.invariant.has_collapse
        requires_nli = True
    elif req.op == "COMPOSE_OO":
        if p is None or not (a.sigma == "O" and p.sigma == "O"):
            return block("INVALID_SIGMA_COMPOSE_OO")
        out_sigma, pol_label = "O", "O->O"
        d_raw = max(a.invariant.d_kappa_raw, p.invariant.d_kappa_raw)
        has_collapse = a.invariant.has_collapse or p.invariant.has_collapse
        warn("OO_COMPOSITION_DRIFT_RISK")
        requires_nli = True
    elif req.op == "REACT_KAPPA":
        if req.k_level == 0:
            return block("REACT_KAPPA_FORBIDDEN_AT_K0")
        if p is None or not (a.sigma == "S" and p.sigma == "O"):
            return block("INVALID_SIGMA_REACT_KAPPA")
        if not p.invariant.has_collapse:
            return block("REACT_KAPPA_REQUIRES_COLLAPSED_PATIENT")
        if not p.acl_valid or not a.acl_valid:
            return block("REACT_KAPPA_ACL_INVALID")
        out_sigma, pol_label = "S", "REACT_KAPPA"
        d_raw = max(a.invariant.d_kappa_raw, p.invariant.d_kappa_raw)
        has_collapse = True
        requires_nli = True
    else:
        return block(f"UNKNOWN_OP_{req.op}")

    if req.lax_shift_conflict:
        warn("LAX_SHIFT_DETECTED")
        requires_nli = True

    origin_pol = a.invariant.nf.origin_pol if a.invariant.nf.origin_pol is not None else pol_label
    mid_flags = _merge_mid_flags(
        a.invariant.nf.mid_flags,
        p.invariant.nf.mid_flags if p else None,
        req.op,
        req.shifted_applied or req.lax_shift_conflict,
    )
    out_inv = Invariant(
        has_collapse=has_collapse,
        d_kappa_raw=d_raw,
        nf=NormalForm(origin_pol=origin_pol, mid_flags=mid_flags, last_pol=pol_label),
    )
    merged_sources = tuple(dict.fromkeys(a.source_ids + (p.source_ids if p else ())))
    out_node = ProvenanceNode(
        node_id=output_node_id,
        trace_id=req.trace_id,
        k_level=req.k_level,
        sigma=out_sigma,
        invariant=out_inv,
        content_sha256=hashlib.sha256(f"{a.content_sha256}:{req.op}".encode()).hexdigest(),
        source_ids=merged_sources,
        acl_valid=a.acl_valid and (p.acl_valid if p else True),
    )
    return GateDecision(verdict, requires_nli, reasons, out_node, compute_rho_k_hash(out_node))
```

---

## 6. Методика A/B-перевірки та статус бенчмарку

- **Статус виконання:** бенчмарк-скрипт не запускався в чаті (немає виконання коду). Потрібен локальний запуск на Python 3.10+.
- **Порівняння:** `DAG Baseline` (перевіряє лише `acl_valid` і наявність `source_ids`) проти `Q_k Validator (k=1)` на 2000 синтетичних трас із мутаціями: `clean`, `clean_copy_collapse`, `illegal_lift`, `stale_acl`, `react_at_k0`, `oo_composition_drift`, `lax_shift_conflict`, `missing_sources`.
- **Метрики:** Precision, Recall, `% викликів NLI` (`nli_share`), Avg / P95 / P99 latency (ms).

---

## 7. Наступні рекомендовані кроки для іншої LLM
1. Додати в бенчмарк розбивку Recall за кожним `mutation_type` та окремий F1 для `block` проти `warn`.
2. Написати property-based тести (Hypothesis) для перевірки аксіом конгруенції $\equiv_k$, (AP), (NA) та `lax_shift_kappa` для $k \in \{0, 1, 2\}$.
3. Оптимізувати `compute_rho_k_hash` (уникати `json.dumps` на гарячому шляху) та інтегрувати реальний `content_sha256` артефактів.