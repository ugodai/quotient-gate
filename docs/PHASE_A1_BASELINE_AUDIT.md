
## 7. A-04 implementation increment — ordered bounded Origin

A first implementation increment has now been added:

- `Origin.atom(label)` creates a domain-separated SHA-256 atom commitment.
- `Origin.compose(left, right)` creates an order-sensitive composite commitment.
- The summary stores a leaf count and at most four preview labels; its digest
  remains fixed-size as history grows.
- Binary transitions compose agent origin on the left and patient origin on
  the right; unary transitions carry the agent origin.
- Legacy string values passed to `NormalForm` are normalized to `Origin`.
- The structural projection hash now includes the canonical Origin summary.
- JSON Schema and SQL representation were updated to store the summary.

Validation after this increment: `PYTHONPATH=src pytest -q` reports **10
passed, 1 skipped**. The skipped property module still requires Hypothesis.
`compileall` succeeds. This is implementation evidence, not a proof of
congruence or of the intended AP/NA properties. Equal-origin semantics and the
choice of grouping-sensitive composition remain explicit open decisions.
