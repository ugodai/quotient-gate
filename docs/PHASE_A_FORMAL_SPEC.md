# Qk RAG Integrity — Phase A Formal Specification

**Document status:** consolidated decision record / draft specification  
**Project baseline:** `q_k_rag_llm.md`, version `0.3-lax`  
**Audit phase:** Phase A  
**Normative status:** approved design decisions are distinguished from unproven mathematical claims.

> This document records the decisions approved during the Phase A review. Approval of a design decision does not constitute a proof of an algebraic law or evidence that an implementation conforms to it.

## 1. Scope and terminology

The audited structure is the factor algebra \(\mathcal Q_k\), with modes
\(\Sigma=\{S,K,O\}\), invariant history \(I\), and abstraction level
\(k\in\mathbb N_0\). The projection is written \(\rho_k\), and the
induced equivalence is:

\[
I_1\sim_k I_2\iff \rho_k(I_1)=\rho_k(I_2).
\]

For complete states, mode equality is also required:

\[
(\sigma_1,I_1)\equiv_k(\sigma_2,I_2)
\iff \sigma_1=\sigma_2\land I_1\sim_k I_2.
\]

The terms **approved** and **proved** are not interchangeable. This document
uses **approved** for a specification/design choice and **proved** only when a
mathematical proof or exhaustive finite verification has actually been
completed and recorded.

### 1.1. A-01: level zero

The projection is the same at every level:

\[
\rho_k(I)=(has\_collapse,\ \min(d_\kappa,k),\ nf_k(I)).
\]

At \(k=0\) the effective depth is zero. Provenance and collapse evidence stay
observable, so \(Q_0\) is not claimed to have three elements.
`REACT_KAPPA` is rejected at \(k=0\) (A-06).

### 1.2. A-02: level infinity

\[
\rho_\infty(I)=(has\_collapse,\ d_\kappa,\ nf_\infty(I)),
\qquad Q_\infty=M/{\equiv_\infty}.
\]

Only the projected invariant information is kept. The former claim
\(Q_\infty\cong M\) is withdrawn.

Typing note: the decision was stated as \(M/{\sim_\infty}\). Here
\(\sim_\infty\) is a relation on histories \(I\), while
\(M=\Sigma\times\mathcal I\), so the quotient of \(M\) is taken by
\(\equiv_\infty\), which also requires equal modes.

In code, a finite state behaves as at level infinity when `k_level` is at least
its raw depth. `preview` is one example of data that the projection does not keep.

## 2. Decision register

| ID | Topic | Decision | Status |
|---|---|---|---|
| A-01 | \(Q_0\) | Option B: one universal projection; no three-element claim (section 1.1) | Approved |
| A-02 | \(Q_\infty\) | Option B: \(Q_\infty\) is a quotient of \(M\), not asserted isomorphic to \(M\) (section 1.2) | Approved |
| A-03 | Lax-Commutation (LC) | Withdraw the original axiom as ill-typed under current signatures; prove the separate `LIFT_KAPPA_S` candidate under the approved lax preorder (see `A03-LC-CANDIDATE.md`) | Original LC is not an axiom; candidate proved as a proposition |
| A-04 | `nf_merge` | Monotone OR for `mid_flags`; current operation supplies `last_pol`; differing origins combine into ordered `Composite` | Approved design; algebraic laws remain open |
| A-05 | Congruence | Use a canonical bounded representation of `Origin` in the projected normal form, rather than retaining an unbounded full composition tree | Approved architectural direction; representation remains open; congruence proved for the reference kernel |
| A-06 | `REACT_KAPPA` at \(k=0\) | Operation is undefined / rejected at zero level | Approved normative requirement |
| A-07 | Depth | Keep raw depth independent of \(k\); define effective depth as \(\min(d_{raw},k)\) | Approved specification decision |

The original wording of options A and B is not preserved. Sections 1.1 and 1.2
record the approved mathematical decisions. Where the source document
(`qk-factor-algebra-source.md`, section 1.4) differs, this record takes precedence.

## 3. A-03 — Lax-Commutation status

### 3.1 Withdrawal of the original formula

The original candidate was:

\[
\overline\kappa(\overline{op}(a,p))
\preceq_{lax}
\overline{op}(\overline\kappa(a),\overline\kappa(p)).
\]

Under the current signatures, the left side accepts \(a,p\in S\), because
\(\overline{op}:S\times S\to K\) and
\(\overline\kappa:K\to O\). The right side attempts to apply
\(\overline\kappa\) directly to \(S\)-typed inputs, although that operator is
not defined on \(S\). Thus the original formula is ill-typed and is withdrawn
as an axiom. No change to operator signatures is authorized merely to preserve
that formula.

### 3.2 Separate candidate for investigation

The separate statement, with `a, p` in mode `S` and both liftable, is:

\[
\overline\kappa(\mathrm{COPY\_GEN}(a,p))
\preceq_{lax}
\mathrm{COMPOSE\_OO}(\widehat\kappa_S(a),\widehat\kappa_S(p)).
\]

The approved preorder is `x ≼lax y` iff `has_collapse(x)` implies `has_collapse(y)`,
`d_eff(x) <= d_eff(y)`, and `mid_flags(x)` is a componentwise subset of `mid_flags(y)`.

The statement is **proved** for every `k` in `A03-LC-CANDIDATE.md`. It is a
proposition about these two operations, not a revival of the original axiom.

## 4. A-04 — `nf_merge` approved design

Let a normal form be represented abstractly as:

\[
NF=(Origin, MidFlags, LastPol).
\]

For an operation \(op\) with polarity label \(pol(op)\), the approved merge
design is:

\[
NF_a\oplus_{op}NF_p=
\left(Origin_a\diamond Origin_p,
      Flags_a\lor Flags_p\lor Flags_{op},
      pol(op)\right).
\]

Requirements:

1. **Monotone flags:** `mid_flags` are merged componentwise with Boolean OR.
2. **Operation contribution:** flags required by the current operation are included in `Flags_op`.
3. **Last operation:** `last_pol` records the current operation, not a symmetric merge of operand values.
4. **Ordered provenance:** when operand origins differ, their combination preserves operand order. In particular, `Composite(A,B)` and `Composite(B,A)` are distinct unless a separately specified equivalence proves otherwise.

The following are deliberately unresolved: the exact identity rule for equal
origins; whether nested composites are retained or flattened; the canonical
encoding of composites; and whether any associativity, idempotence, or
congruence law holds. No such law may be assumed from the design alone.

## 5. A-05 — Congruence and bounded canonical Origin

The approved architectural direction is that the projected normal form uses a
**canonical bounded representation** of `Origin`, not an unbounded full tree
of all historical compositions.

The central congruence obligation for every operation \(op\) is:

\[
 x\equiv_k x'\land y\equiv_k y'
 \Longrightarrow
 op(x,y)\equiv_k op(x',y'),
\]

where both applications are defined. For partial operations, definedness must
also be invariant under equivalence: equivalent inputs must not disagree about
whether the operation is permitted.

A sufficient functional form to investigate is:

\[
\rho_k(op(x,y))=F_{op,k}(\rho_k(x),\rho_k(y)).
\]

This equation is a proof target, not an established result. Before claiming
congruence, the implementation/specification must define:

- the bounded `Origin` data type and its finite bound;
- deterministic canonicalization;
- order preservation under canonicalization;
- equality of canonical representations;
- behavior when the bound is reached (including whether truncation, summary,
  or explicit overflow/conflict evidence is used);
- invariance of every partial-operation precondition under \(\equiv_k\).

The representation must not silently discard information that can affect
future operation results or definedness. If that cannot be guaranteed, the
proposed quotient is not yet a well-defined algebra.

## 6. A-06 — `REACT_KAPPA` at zero level

The normative precondition is:

\[
REACT\_KAPPA(x)\text{ is defined only if }
 mode(x)=O\;\land\;has\_collapse(x)=true\;\land\;k>0,
\]

in addition to the operation's other existing preconditions (including valid
ACL/evidence checks where applicable).

Therefore:

\[
k=0\Longrightarrow REACT\_KAPPA=\bot,
\]

where \(\bot\) denotes an undefined/rejected operation.

Keep these concepts separate:

- `Collapse Evidence`: evidence that a collapse occurred;
- `Reactivation Permission`: authorization to reactivate under the current
  level and all other preconditions.

The existence of collapse evidence does not by itself grant permission to
reactivate. The evidence must remain observable even when \(k=0\).

## 7. A-07 — Raw and effective depth

Define raw depth independently of the abstraction level:

\[
d_{raw}\in\mathbb N_0.
\]

Define effective projected depth by:

\[
d_{eff}(k)=\min(d_{raw},k).
\]

Approved invariants:

1. **Non-negativity:** \(d_{raw}\geq0\).
2. **Bounded projection:** \(0\leq d_{eff}(k)\leq k\).
3. **Monotonicity:** for fixed \(d_{raw}\), if \(k_1\leq k_2\), then
   \(d_{eff}(k_1)\leq d_{eff}(k_2)\).
4. **Raw preservation:** changing \(k\) does not change \(d_{raw}\).
5. **Zero-level projection:** \(d_{eff}(0)=0\), while collapse evidence remains
   separately observable.

Implementations must never use `d_eff` as the source for updating historical
raw depth. For example, if `d_raw=12`, then projections at `k=4` and `k=8`
are respectively 4 and 8, while `d_raw` remains 12 in both cases.

## 8. Consolidated proof obligations

The following obligations remain open and must be discharged before Phase A can
be described as a completed formal audit:

| ID | Obligation | Minimum evidence required |
|---|---|---|
| PO-01 | A-01 / A-02 semantics (recorded, see sections 1.1 and 1.2) | Definitions in the spec and matching tests |
| PO-02 | Type correctness (recorded, see `PO-02-SIGNATURES.md`) | A complete signature table and type-check of every operator and axiom/candidate |
| PO-03 | `nf_merge` determinism (recorded, see `A04-NF-MERGE-ORIGIN.md`; awaiting approval) | Unambiguous field-level definition and deterministic implementation |
| PO-04 | Origin canonicalization (recorded, see `A04-NF-MERGE-ORIGIN.md`; awaiting approval) | Defined bounded representation, canonical form, and order-preservation proof/tests |
| PO-05 | Congruence (proved for the reference kernel, see `A05-CONGRUENCE-PROOF.md`) | Proof or exhaustive finite model check for each operation, including partial-operation definedness |
| PO-06 | LC candidate (discharged, see `A03-LC-CANDIDATE.md`) | Define `can_lift`, lax preorder, and prove or refute the `LIFT_KAPPA_S` candidate |
| PO-07 | AP (witness recorded, see `A04-AP-NA-WITNESSES.md`) | A well-typed witness showing non-commutativity under the chosen equivalence |
| PO-08 | NA (witness recorded, see `A04-AP-NA-WITNESSES.md`) | A well-typed witness showing non-associativity under the chosen equivalence |
| PO-09 | Collapse/reactivation | Verify evidence preservation and all `REACT_KAPPA` preconditions, especially at `k=0` |
| PO-10 | Depth projection | Prove the five A-07 properties and verify raw-depth preservation in transitions |
| PO-11 | Implementation conformance | Differential/property-based tests against the normative transition specification |

## 9. Acceptance criteria for Phase A

Phase A may be marked **formally complete** only when:

- all operator signatures and partial-operation preconditions are explicit;
- A-01 and A-02 are fully documented;
- the A-03 original LC axiom is absent from the active axiom set, and the lift-based
  candidate is marked as a hypothesis or has a recorded proof;
- `nf_merge` and bounded `Origin` canonicalization are fully specified;
- congruence is proved or its failure is documented with a counterexample;
- AP and NA have valid witnesses or are withdrawn/reformulated;
- A-06 and A-07 have executable tests;
- all tests pass against the implementation, with no claim of proof based only
  on tests.

## 10. Suggested test obligations

The following are test requirements, not implementation code:

- For all generated non-negative `d_raw` and `k`, assert
  `d_eff == min(d_raw, k)` and `0 <= d_eff <= k`.
- For fixed `d_raw` and `k1 <= k2`, assert projected depth monotonicity.
- Re-project a state at multiple `k` values and assert raw depth is unchanged.
- At `k=0`, assert `REACT_KAPPA` is rejected even when collapse evidence is true.
- At `k>0`, reject reactivation without collapse evidence; separately test ACL and
  other authorization preconditions.
- Assert `mid_flags` merge componentwise by OR and never lose a true flag.
- Assert `last_pol` equals the current operation label.
- Assert ordered origin composition distinguishes operand order where required.
- Generate equivalent input representatives and check both output equivalence
  and agreement on partial-operation definedness.
- Keep the LC candidate tests separate from tests for accepted axioms.

## 11. Current conclusion

Phase A has a set of approved design decisions, but it is **not yet a completed
formal audit**. In particular, A-05 congruence is proved only for the reference Python kernel, A-04's
`Origin` canonicalization remains underspecified, and the lift-based LC
candidate is proved under the approved lax preorder. Passing tests can establish
implementation-level evidence for tested cases; they do not replace the
mathematical proof obligations above.
