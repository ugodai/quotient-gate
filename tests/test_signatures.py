"""The signature table of docs/PO-02-SIGNATURES.md against the validator."""
import hashlib
import itertools

import pytest

from qk_rag_integrity import (
    Invariant, MidFlags, NormalForm, ProvenanceNode, TransitionRequest,
    validate_and_apply_transition,
)

# op: (agent mode, patient mode or None, result mode)
SIGNATURES = {
    "COPY_GEN": ("S", "S", "K"),
    "COLLAPSE_K": ("K", None, "O"),
    "LIFT_KAPPA_S": ("S", None, "O"),
    "SUBJECTIVIZE": ("S", "O", "S"),
    "OBJECTIFY": ("O", "S", "O"),
    "COMPOSE_OO": ("O", "O", "O"),
    "REACT_KAPPA": ("S", "O", "S"),
}


def node(sigma, depth):
    return ProvenanceNode(
        "n", "t", 1, sigma, Invariant(True, depth, NormalForm(None, MidFlags())),
        hashlib.sha256(b"x").hexdigest(), ("source",),
    )


@pytest.mark.parametrize("op", SIGNATURES)
def test_operation_is_defined_exactly_on_its_signature(op):
    agent_mode, patient_mode, result_mode = SIGNATURES[op]
    for a, p in itertools.product("SKO", (None, "S", "K", "O")):
        request = TransitionRequest(
            "t", 1, op, node(a, 2), None if p is None else node(p, 5), lift_explicit=True
        )
        out = validate_and_apply_transition(request, "out").output_node
        assert (out is not None) == ((a, p) == (agent_mode, patient_mode))
        if out is not None:
            depth = 3 if op in ("COLLAPSE_K", "LIFT_KAPPA_S") else 5
            assert (out.sigma, out.invariant.d_kappa_raw) == (result_mode, depth)
