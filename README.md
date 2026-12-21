# Qₖ RAG Integrity

**Provenance-aware validation and algebraic integrity for RAG pipelines.**

`qk-rag-integrity` is a deterministic structural policy gate for RAG and multi-agent pipelines. It tracks provenance modes (`S`, `K`, `O`), bounded collapse depth, normal-form flags, source lineage, ACL validity, and risky transitions. It is designed to complement semantic checks such as NLI or LLM-as-a-judge—not replace them.

## Status

Early research / prototype (`0.1.0`). The Python transition validator and synthetic A/B harness are executable. The algebraic specification is preserved in [`docs/qk-factor-algebra-source.md`](docs/qk-factor-algebra-source.md). Some algebraic laws are specification goals and are **not yet established by the current implementation**; see [formalization notes](docs/formalization-notes.md).

## Install

```bash
python -m pip install -e '.[test]'
```

## Quick start

```python
import hashlib
from qk_rag_integrity import (
    Invariant, MidFlags, NormalForm, ProvenanceNode,
    TransitionRequest, validate_and_apply_transition,
)

content_hash = hashlib.sha256(b"retrieved chunk").hexdigest()
source = ProvenanceNode(
    node_id="node-1", trace_id="trace-1", k_level=1, sigma="K",
    invariant=Invariant(False, 0, NormalForm("S->K", MidFlags(has_sk_copy=True), None)),
    content_sha256=content_hash, source_ids=("chunk-42",), acl_valid=True,
)
result = validate_and_apply_transition(
    TransitionRequest("trace-1", 1, "COLLAPSE_K", source),
    output_node_id="node-2",
)

assert result.verdict == "allow"
assert result.output_node.sigma == "O"
assert result.output_node.invariant.has_collapse
```

## Transition policy at a glance

| Operation | Input | Output | Main policy |
|---|---|---|---|
| `COPY_GEN` | `(S, S)` | `K` | Marks copied lineage |
| `COLLAPSE_K` | `K` | `O` | Increments raw collapse depth |
| `LIFT_KAPPA_S` | `S` | `O` | Requires prior copy or explicit lift |
| `SUBJECTIVIZE` | `(S, O)` | `S` | Warns on collapsed input without primary citation |
| `OBJECTIFY` | `(O, S)` | `O` | Requests semantic review |
| `COMPOSE_OO` | `(O, O)` | `O` | Warns about composition drift; requests NLI |
| `REACT_KAPPA` | `(S, O)` | `S` | Requires `k > 0`, collapsed patient, valid ACL |

Every transition also checks trace and `k` consistency, nonnegative depth, SHA-256 syntax, source identifiers, and ACL validity. `compute_rho_k_hash` hashes the canonical projection with depth saturated at `k`.

## Run tests and benchmark

```bash
pytest
python benchmarks/run_ab.py --samples 2000 --seed 17 --out benchmark-results
```

The benchmark writes `ab-results.csv` and `ab-report.json`. It compares the Qₖ gate with an intentionally weak DAG baseline that checks only ACL and source presence. The data are synthetic; do not interpret the result as real-world hallucination-detection accuracy.

## Project layout

```text
src/qk_rag_integrity/   Python policy gate
schemas/                JSON Schema for provenance envelopes
sql/                    PostgreSQL persistence schema
benchmarks/             Synthetic A/B benchmark
 tests/                 Unit and optional Hypothesis tests
docs/                   Source specification and formalization notes
```

## License

MIT. See [`LICENSE`](LICENSE).
