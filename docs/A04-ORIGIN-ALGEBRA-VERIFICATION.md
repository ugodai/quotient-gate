# A-04.2 — Origin construction verification

**Status:** executable checks for the implemented representation; not a
formal proof of the complete Qₖ algebra.

## Equality contract

Two `Origin` values are semantically equal exactly when both their
`digest` and `leaf_count` match. The `preview` is bounded diagnostic metadata
and is deliberately excluded from equality and hashing. This makes the
implementation match the representation contract stated in
`A04-ORIGIN-ALGEBRA.md`.

The commitment is computed with SHA-256 and domain-separated encodings.
Treating equal commitments as equal expressions therefore relies on the
engineering assumption of SHA-256 collision resistance; it is not a
mathematical proof that collisions are impossible.

## Executable properties covered

The tests exercise:

- deterministic atom and binary-composition construction;
- operand-order sensitivity;
- grouping sensitivity (associativity is not claimed);
- non-idempotence of `compose(A, A)`;
- equality and hashing independent of diagnostic preview;
- composition consistency when child values are semantically equal;
- inclusion of `leaf_count` in semantic equality;
- agent-left / patient-right composition in a binary transition; and
- bounded preview size for long histories.

These are implementation-level regression checks for the constructors and
their current transition integration.

## Claims deliberately not made

This increment does not prove:

- collision freedom or cryptographic security of SHA-256;
- full congruence for every Qₖ operation or every state projection;
- associativity, commutativity, or idempotence;
- serialization round-trip equivalence across all supported formats;
- equivalence of partial-operation definedness under quotienting; or
- hash agility / migration behavior if the commitment algorithm changes.

Those obligations require separate specifications and proofs. In particular,
constructor-level consistency must not be presented as a theorem about the
entire Qₖ transition system.
