# A-04 — Bounded Ordered Origin Algebra

**Status:** first implementation increment; algebraic properties beyond the
stated construction are not assumed.

## Representation

`Origin` is an immutable summary with:

- `digest`: a SHA-256 commitment to the ordered provenance expression;
- `leaf_count`: number of atomic origin leaves represented;
- `preview`: at most four labels, for bounded diagnostics only.

An atom is created by `Origin.atom(label)`. A binary composition is created by
`Origin.compose(left, right)` and hashes a domain separator, the left count and
digest, then the right count and digest. Consequently operand order matters:
`compose(A, B) != compose(B, A)` for distinct inputs. Grouping also remains
significant; associativity is not claimed.

The representation has constant-size digest and bounded preview, while
`leaf_count` records the represented number of leaves. The digest is a
cryptographic commitment, not a reversible encoding of the full history.

## Merge integration

For binary transitions, the output origin is the ordered composition of agent
origin (left) and patient origin (right). For unary transitions, the agent
origin is carried forward. Legacy string constructor values are normalized to
atomic `Origin` values in `NormalForm`, preserving source compatibility for
existing Python call sites.

## Explicitly unresolved

- Whether equal-origin composition should remain `Composite(A, A)` or have a
  special identity/idempotence rule.
- Whether grouping-sensitive composition is the intended algebraic semantics.
- Whether SHA-256 commitment equality is the accepted semantic equality for
  the quotient, including threat-model assumptions about collisions.
- Whether the four-label preview should be a prefix or another diagnostic view.
- Whether all operations should compose provenance, including unary transitions.

No associativity, commutativity, idempotence, or congruence theorem is inferred
from this implementation. Those remain separate proof obligations.
