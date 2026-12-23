"""PO-03 and PO-04 (docs/A04-NF-MERGE-ORIGIN.md)."""
import hashlib

from qk_rag_integrity import (
    Invariant, NormalForm, Origin, ProvenanceNode, TransitionRequest,
    validate_and_apply_transition,
)

A, B, C = (Origin.atom(label) for label in "ABC")


def test_composition_is_ordered_not_idempotent_and_not_flattened():
    assert Origin.compose(A, B) != Origin.compose(B, A)
    assert Origin.compose(A, A) != A
    assert Origin.compose(Origin.compose(A, B), C) != Origin.compose(A, Origin.compose(B, C))


def test_leaf_count_overflow_is_blocked():
    def compose_with_itself(node):
        request = TransitionRequest("t", 1, "COMPOSE_OO", node, node)
        return validate_and_apply_transition(request, "out")

    node = ProvenanceNode(
        "n", "t", 1, "O", Invariant(nf=NormalForm("A")),
        hashlib.sha256(b"x").hexdigest(), ("source",),
    )
    # Each self-composition doubles leaf_count.
    for _ in range(63):
        node = compose_with_itself(node).output_node
    assert node.invariant.nf.origin_pol.leaf_count == 2**63
    result = compose_with_itself(node)
    assert (result.verdict, result.reasons) == ("block", ["ORIGIN_OVERFLOW"])


def test_atom_labels_are_nfc_normalized():
    composed, decomposed = "caf\u00e9", "cafe\u0301"
    assert composed != decomposed
    assert Origin.atom(composed) == Origin.atom(decomposed)
    assert Origin.atom(decomposed).preview == (composed,)
    assert NormalForm(decomposed).origin_pol == Origin.atom(composed)
