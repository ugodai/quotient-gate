"""Witnesses for AP and NA (docs/A04-AP-NA-WITNESSES.md)."""
import hashlib
from dataclasses import replace

import pytest

from qk_rag_integrity import (
    Invariant, NormalForm, ProvenanceNode, TransitionRequest,
    compute_rho_k_hash, validate_and_apply_transition,
)


def atom(label, k):
    return ProvenanceNode(
        label, "t", k, "O", Invariant(nf=NormalForm(label)),
        hashlib.sha256(label.encode()).hexdigest(), ("source",),
    )


def compose(x, y):
    request = TransitionRequest("t", x.k_level, "COMPOSE_OO", x, y)
    return validate_and_apply_transition(request, "out").output_node


def only_origin_differs(x, y):
    same = replace(y.invariant.nf, origin_pol=x.invariant.nf.origin_pol)
    patched = replace(y, invariant=replace(y.invariant, nf=same))
    return compute_rho_k_hash(x) == compute_rho_k_hash(patched)


@pytest.mark.parametrize("k", (0, 1, 2, 10))
def test_polar_asymmetry(k):
    a, b = atom("A", k), atom("B", k)
    left, right = compose(a, b), compose(b, a)
    assert compute_rho_k_hash(left) != compute_rho_k_hash(right)
    assert only_origin_differs(left, right)


@pytest.mark.parametrize("k", (0, 1, 2, 10))
def test_non_associativity(k):
    a, b, c = (atom(label, k) for label in "ABC")
    left, right = compose(compose(a, b), c), compose(a, compose(b, c))
    assert compute_rho_k_hash(left) != compute_rho_k_hash(right)
    assert only_origin_differs(left, right)
