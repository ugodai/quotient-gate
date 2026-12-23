"""Depth threshold: k must be at least tau, and min(d, tau) cannot be coarsened."""
import hashlib

import pytest

from qk_rag_integrity import (
    Invariant, NormalForm, ProvenanceNode, TransitionRequest, compute_rho_k_hash,
    validate_and_apply_transition,
)

WARNING = "DEPTH_THRESHOLD_REACHED"


def node(sigma, depth, k):
    return ProvenanceNode(
        "n", "t", k, sigma, Invariant(False, depth, NormalForm("A")),
        hashlib.sha256(b"x").hexdigest(), ("source",),
    )


def run(k, op, agent, patient=None, tau=None):
    request = TransitionRequest("t", k, op, agent, patient, depth_threshold=tau)
    return validate_and_apply_transition(request, "out")


def test_threshold_above_k_is_rejected():
    result = run(1, "COLLAPSE_K", node("K", 0, 1), tau=2)
    assert result.reasons == ["DEPTH_THRESHOLD_ABOVE_K"]


@pytest.mark.parametrize("tau", range(5))
def test_equivalent_states_get_the_same_warning(tau):
    for k in range(tau, 6):
        nodes = [node("K", d, k) for d in range(9)]
        seen = {}
        for x in nodes:
            warned = WARNING in run(k, "COLLAPSE_K", x, tau=tau).reasons
            assert seen.setdefault(compute_rho_k_hash(x), warned) == warned


@pytest.mark.parametrize("sigma", "SKO")
@pytest.mark.parametrize("d, e", [(0, 1), (1, 3), (2, 9)])
def test_different_saturated_depths_are_distinguished_by_a_context(sigma, d, e):
    tau = k = 3
    x, y = node(sigma, d, k), node(sigma, e, k)

    def deepen(z):  # one step: raw depth grows by exactly one
        if z.sigma == "O":
            z = run(k, "SUBJECTIVIZE", node("S", 0, k), z).output_node
        if z.sigma == "S":
            z = run(k, "COPY_GEN", z, node("S", 0, k)).output_node
        return run(k, "COLLAPSE_K", z).output_node

    for _ in range(max(0, tau - e)):
        x, y = deepen(x), deepen(y)
    observe = {"S": ("LIFT_KAPPA_S", None), "K": ("COLLAPSE_K", None), "O": ("COMPOSE_OO", node("O", 0, k))}

    def warned(z):
        op, patient = observe[z.sigma]
        request = TransitionRequest("t", k, op, z, patient, True, depth_threshold=tau)
        return WARNING in validate_and_apply_transition(request, "out").reasons

    assert (warned(x), warned(y)) == (False, True)
