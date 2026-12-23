"""A-01 and A-02 (docs/PHASE_A_FORMAL_SPEC.md, sections 1.1 and 1.2)."""
import hashlib
import itertools

from qk_rag_integrity import (
    Invariant, NormalForm, Origin, ProvenanceNode, compute_rho_k_hash,
)


def rho(k, depth=0, collapsed=False, origin="A", sigma="O"):
    return compute_rho_k_hash(ProvenanceNode(
        "n", "t", k, sigma, Invariant(collapsed, depth, NormalForm(origin)),
        hashlib.sha256(b"x").hexdigest(), ("source",),
    ))


def test_q0_saturates_depth_but_keeps_provenance_and_collapse_evidence():
    assert rho(0, depth=0, collapsed=True) == rho(0, depth=7, collapsed=True)
    classes = {rho(0, collapsed=c, origin=o) for c, o in itertools.product((False, True), "AB")}
    assert len(classes) == 4  # already more than three


def test_q_infinity_keeps_raw_depth():
    depths = (0, 1, 2, 1000)
    assert len({rho(10**9, depth=d) for d in depths}) == len(depths)


def test_q_infinity_is_a_quotient_not_the_carrier():
    digest = Origin.atom("A").digest
    first, second = (Origin(digest, 1, (label,)) for label in ("x", "y"))
    assert first.preview != second.preview
    assert rho(10**9, origin=first) == rho(10**9, origin=second)


def test_equivalence_of_states_requires_equal_mode():
    assert rho(10**9, sigma="S") != rho(10**9, sigma="O")
