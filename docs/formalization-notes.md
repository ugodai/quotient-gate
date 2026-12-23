# Formalization notes and open points

This repository distinguishes the supplied Qₖ specification from executable behavior. The source document is retained verbatim in `qk-factor-algebra-source.md`.

## Implemented

- Structural transition table used by the Python validator.
- Monotone merge of `has_oo_comp`, `has_sk_copy`, and `shifted_kappa` flags.
- Raw collapse-depth tracking and effective depth `min(d_kappa_raw, k_level)`.
- Canonical `rho_k` hashing.
- Policy decisions (`allow`, `warn`, `block`) and `requires_nli_check` routing.
- Basic envelope consistency checks: trace, `k`, nonnegative depth, digest syntax, source IDs, and ACL.

## Not yet proven or fully implemented

- The full quotient construction `Q_k = M / ≡_k` as a mathematical object.
- Congruence over arbitrary finite expression trees.
- General proofs of polar asymmetry (AP) and non-associativity (NA) for all states; witnesses are in [`A04-AP-NA-WITNESSES.md`](A04-AP-NA-WITNESSES.md).
- The original lax-commutation (LC) axiom, which is ill-typed. A lift-based variant is proved in [`A03-LC-CANDIDATE.md`](A03-LC-CANDIDATE.md).
- A complete equivalence between the Python policy gate and every axiom/table row in the specification.

## LC typing issue to resolve

The displayed LC law is

`κ̄(op̄(a, p)) ≼lax op̄(κ̄(a), κ̄(p))`.

In the transition table, `κ̄` is defined on `K`-mode elements, while `op̄` is partial and its listed input/output modes do not make both sides defined for a common unrestricted pair `(a, p)`. In particular, the right side requires `κ̄(a)` and `κ̄(p)` to exist, while the left side requires `op̄(a,p)` to land in `K`. A formal LC statement therefore needs an explicitly typed domain, additional operators, or a revised law. The implementation deliberately does not invent those missing definitions.

## Important interpretation

The gate checks structural provenance and policy conditions. It cannot determine whether a natural-language claim is true, whether a source semantically entails a claim, or whether two citations are genuinely independent. Those require retrieval-aware semantic checks and/or human review.
