"""Finite congruence check (A-05, C1 and C2). Evidence for these states, not a proof."""
import hashlib
import itertools

import pytest

from qk_rag_integrity import (
    Invariant, MidFlags, NormalForm, Origin, ProvenanceNode, TransitionRequest,
    compute_rho_k_hash, validate_and_apply_transition,
)

UNARY = ("COLLAPSE_K", "LIFT_KAPPA_S")
BINARY = ("COPY_GEN", "SUBJECTIVIZE", "OBJECTIFY", "COMPOSE_OO", "REACT_KAPPA")
PARAMETERS = (
    {},
    {"lift_explicit": True, "has_primary_citation": True},
    {"shifted_applied": True},
    {"lax_shift_conflict": True},
)


def states(k):
    digest = Origin.atom("seed").digest
    origins = [None, Origin(digest, 1, ("a",)), Origin(digest, 1, ("b",))]
    flags = [MidFlags(), MidFlags(has_sk_copy=True)]
    # Depths k and k + 2 differ only above the saturation level.
    for sigma, collapsed, depth, origin, mid in itertools.product(
        "SKO", (False, True), sorted({0, k, k + 2}), origins, flags
    ):
        yield ProvenanceNode(
            "n", "t", k, sigma, Invariant(collapsed, depth, NormalForm(origin, mid)),
            hashlib.sha256(b"x").hexdigest(), ("source",),
        )


@pytest.mark.parametrize("parameters", PARAMETERS)
@pytest.mark.parametrize("k", range(4))
@pytest.mark.parametrize("op", UNARY + BINARY)
def test_equivalent_inputs_give_equivalent_results(k, op, parameters):
    nodes = [(node, compute_rho_k_hash(node)) for node in states(k)]
    patients = [(None, None)] if op in UNARY else nodes
    seen = {}
    for (agent, a_key), (patient, p_key) in itertools.product(nodes, patients):
        result = validate_and_apply_transition(TransitionRequest("t", k, op, agent, patient, **parameters), "out")
        outcome = result.computed_rho_k_hash  # empty when undefined
        assert seen.setdefault((a_key, p_key), outcome) == outcome


@pytest.mark.parametrize("op", UNARY)
def test_unary_operations_reject_a_patient(op):
    node = next(states(1))
    result = validate_and_apply_transition(TransitionRequest("t", 1, op, node, node), "out")
    assert result.reasons == ["UNEXPECTED_PATIENT"]
