# Qₖ RAG Integrity — Phase A: Formal Correctness Audit

**Scope:** specification `Q_k (0.3-lax)` as supplied in `q_k_rag_llm.md`.

**Status:** specification audit started; implementation conformance is pending access to the current repository checkout.

## Executive summary

The specification is a useful basis for a structural provenance gate, but it is not yet a closed mathematical contract. Several claims need clarification before they can be turned into sound property-based tests or proof obligations. In particular, the quotient projection, the `k=0` and `k=∞` descriptions, the lax-comutation law, and the exact `nf_merge` function need tightening.

## Findings

### A-01 — `k=0` is not necessarily a three-element quotient

The stated projection is

`rho_k(I) = (has_collapse, min(d_kappa, k), nf_k(I))`.

At `k=0`, the depth component is always zero, but `has_collapse` and `nf_k(I)` remain observable. Since `nf_k` contains `origin_pol`, three monotone flags, and `last_pol`, the quotient can contain more than three classes. The claim that `Q_0` is a three-element Markov collapse therefore does not follow from the current definition.

**Needed decision:** either (a) define a special `rho_0` that discards collapse history and normal-form fields, or (b) revise the prose and stop calling `Q_0` a three-element quotient.

### A-02 — `k=∞` does not imply `Q_∞ ≅ M` as currently written

Even if `min(d, ∞)=d`, `rho_∞` still retains only `has_collapse`, raw depth, and the selected normal-form fields. If the invariant space `I` contains any other information, distinct invariants can remain identified. Thus the isomorphism requires an additional restriction: `I` must consist exactly of the fields represented by `rho`, or the projection must preserve the full invariant.

**Needed decision:** define `I` as the canonical tuple, or weaken/remove the isomorphism claim.

### A-03 — LC is not well-typed under the listed operator signatures

The law is stated as:

`kappa_bar(op_bar(a,p)) <=_lax op_bar(kappa_bar(a), kappa_bar(p))`.

But `kappa_bar` is defined on `K`-mode values only. The transition table has `COPY_GEN: (S,S) -> K`, while `LIFT_KAPPA_S: S -> O`; it does not define `kappa_bar` on arbitrary `S` or `O`. Therefore neither side is generally defined for arbitrary `a,p`, and the right side is not typeable for the obvious `(S,S)` case without additional overloads or a restricted domain.

**Needed decision:** supply a typed domain/codomain for LC and define every operator application appearing on both sides. Until then LC must be marked unproven and excluded from executable conformance claims.

### A-04 — `nf_merge` is a required but undefined part of the algebra

Congruence depends on deterministic merging of `origin_pol`, `mid_flags`, and `last_pol`. The specification names `nf_merge` but does not define conflict resolution, especially when both operands have distinct non-null origins or different last operations.

**Needed decision:** specify a total deterministic merge function, including ordering/precedence and whether operand order matters. This decision directly affects AP, NA, and congruence tests.

### A-05 — Congruence is a conditional theorem, not an automatic property

The congruence claim can be tested/proved if every operation's output projection depends only on the input projections at the same `k`. This requires:

1. `nf_merge` depends only on projected normal forms and operation polarity;
2. depth arithmetic commutes with saturation (`min(max(d1,d2),k)` and increment rules);
3. collapse booleans and flags are updated only from projected fields;
4. all partial-operation preconditions are themselves quotient-invariant.

The current specification does not yet state these conditions explicitly.

### A-06 — `k=0` reactivation prohibition needs to be an explicit policy axiom

The prose says reactivation loses correctness at `k=0`; the operation definition separately requires a collapsed patient. The prohibition `k > 0` is therefore an additional policy restriction, not a consequence of the displayed `react` signature alone.

**Needed decision:** retain `k > 0` as a normative precondition and include it in the formal operator signature.

### A-07 — `d_kappa` needs one canonical meaning

The specification uses both raw depth and saturated quotient depth. The table sometimes writes `max(d_a,d_p)` as output in `Q_k`, while the implementation model tracks raw depth. State explicitly that the runtime stores `d_raw`, while quotient comparison and quotient-level outputs use `d_eff=min(d_raw,k)`.

## Proof and test obligations

| ID | Obligation | Test/proof approach | Status |
|---|---|---|---|
| P-01 | Projection is deterministic and canonical | Canonical serialization and repeatability | Ready |
| P-02 | `~_k` is an equivalence relation | Reflexive, symmetric, transitive property tests | Ready once invariant domain is fixed |
| P-03 | `≡_k` is an equivalence relation | Same plus sigma equality | Ready |
| P-04 | Transition congruence | Generate equivalent input pairs; compare output projections | Blocked by `nf_merge` definition |
| P-05 | Partiality is quotient-invariant | Equivalent inputs must agree on defined/undefined | Blocked by full precondition definitions |
| P-06 | Collapse depth saturation | `min(d+1,k)` bounded and stable above `k` | Ready |
| P-07 | Flags are monotone | No transition changes `true` back to `false` | Ready |
| P-08 | `REACT_KAPPA` preserves collapse evidence | Collapsed input required; output retains evidence | Ready |
| P-09 | AP witness | Find valid typed operands with distinct outputs under swap | Blocked by general `op` definition |
| P-10 | NA witness | Find valid typed operands with distinct bracketings | Blocked by general `op` and `nf_merge` |
| P-11 | LC | Typed proof/counterexample | Blocked: ill-typed as written |
| P-12 | `Q_0` cardinality claim | Enumerate quotient classes on minimal carrier | Contradicted by current projection unless special-cased |
| P-13 | `Q_∞ ≅ M` | Prove injectivity/surjectivity of projection | Requires invariant-carrier restriction |

## Required spec decisions before claiming full Phase A pass

1. Define the exact invariant carrier `I`.
2. Define `nf_merge` as a total deterministic function.
3. Resolve whether `rho_0` is special or whether the three-element claim is withdrawn.
4. Resolve the `k=∞` carrier/isomorphism claim.
5. Rewrite LC with explicit typed domains and codomains.
6. Make the `k>0` reactivation precondition explicit.
7. State raw-depth versus effective-depth semantics consistently.

## Recommended Phase A exit criteria

Phase A can be called complete only when:

- the seven decisions above are recorded in the normative spec;
- every operation has an explicit typed signature and preconditions;
- `nf_merge` has an executable reference definition;
- property-based tests pass for equivalence, congruence, partiality, saturation, and flag monotonicity;
- AP and NA have concrete valid witnesses (not merely prose assertions);
- LC is either proved on a precisely typed domain or explicitly deferred/removed from the claimed algebraic guarantees.

## Current limitation

This audit is based on the supplied specification document. The active local Git checkout is not mounted in this workspace, so no claim is made here that the current Python implementation passes or fails these obligations. To produce an implementation-conformance patch, the current repository must be uploaded as a ZIP (including `src/`, `tests/`, and `pyproject.toml`).
