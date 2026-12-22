# Qₖ RAG Integrity

**Provenance-aware validation and algebraic integrity for RAG pipelines.**

This is a deterministic structural policy gate for RAG and multi-agent pipelines. It tracks provenance modes (**S**ubject, **K**opy, **O**bject), bounded collapse depth, normal-form flags, source lineage, ACL validity, and risky transitions. It is designed to complement semantic checks such as NLI or LLM-as-a-judge—not replace them.

![fast-origin-tag-filter](docs/fast-origin-tag-filter.png)

## Status

Early research / prototype (`0.1.0`). The Python transition validator and synthetic A/B harness are executable. The algebraic specification is preserved in [`docs/qk-factor-algebra-source.md`](docs/qk-factor-algebra-source.md)[span_1](start_span)[span_1](end_span). Some algebraic laws are specification goals and are **not yet established by the current implementation**; see [formalization notes](docs/formalization-notes.md)[span_2](start_span)[span_2](end_span).

## Algebraic model (Lax Quotient Trace Algebra)

![LQT-algebra](docs/LQT-algebra.png)

**Lax Quotient Trace Algebra ($\mathcal{Q}_k$)** is the project-specific mathematical framing behind the gate—not an external industry standard. Instead of logging only raw spans or flat edges, it models provenance states as a quotient algebra modulo a level-$k$ projection:

- **Subject modes (`S`, `K`, `O`):** active synthesis (`S`), copied/forwarded context (`K`), and fixed/objectified artifacts (`O`) treated as states of a single provenance carrier rather than unrelated types.
- **Bounded collapse depth:** tracks raw collapse depth alongside a $k$-saturated projection so streaming monitors (`k = 1`) stay compact while deeper histories remain inspectable.
- **Normal-form provenance (`NF`):** records origin, operation-specific `mid_flags` (such as `O+O` composition and `S+K` copy markers), and `last_pol` so order-sensitive and non-associative merges are not silently erased.
- **Controlled elevation & reactivation:** distinguishes guarded status promotion (partial lift / `LIFT_KAPPA_S`) and reactivation (`REACT_KAPPA`) from unguarded jumps.
- **Lax ordering:** captures directional trace shifts (`<=_lax`) as audit signals for pre-NLI gating rather than forcing artificial equality.

For origin-term canonicalization and unresolved algebraic obligations, see [`docs/A04-ORIGIN-ALGEBRA.md`](docs/A04-ORIGIN-ALGEBRA.md) and [`docs/PHASE_A_FORMAL_SPEC.md`](docs/PHASE_A_FORMAL_SPEC.md)[span_3](start_span)[span_3](end_span).

## Install

```bash
python -m pip install -e '.[test]'
```

## License

## NFRF License — Not for RF ("Russians Federation")

NFRF is a restrictive content and software license designed to prevent the direct or indirect use of licensed materials to provide strategic, military, intelligence, technological, scientific, economic, or institutional advantages to an aggressor state, its government, or entities acting on its behalf.

**NFRF does not restrict legitimate knowledge, research, or public discourse.** Nothing in this license is intended to limit or override statutory exceptions and limitations to copyright, including quotation, criticism, review, research, education, or any other uses permitted by applicable law.

The license preserves the distinction between legitimate access to knowledge and unauthorized exploitation of intellectual work for the strategic benefit of an aggressor.

All rights not expressly granted under this license remain reserved by their respective rights holders.

**License:** NFRF License, Version 0.1  
**Full text:** [LICENCE.md](LICENCE.md)

![Repository Views](https://viewcounter.live/?repo=ugodai%2Fquotient-gate&label=Repository%20Visitors)         
![Visitors](https://api.visitorbadge.io/api/combined?path=ugodai%2Fquotient-gate&label=%F0%9F%87%BA%F0%9F%87%A6&labelColor=%23ffd700&countColor=%230057b7&style=plastic&labelStyle=lower)
