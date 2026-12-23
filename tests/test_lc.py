"""LC candidate (docs/A03-LC-CANDIDATE.md): finite check of the statement."""
import hashlib
import itertools

from qk_rag_integrity import (
    Invariant, MidFlags, NormalForm, ProvenanceNode, TransitionRequest,
    validate_and_apply_transition,
)


def run(k, op, agent, patient=None):
    request = TransitionRequest("t", k, op, agent, patient, lift_explicit=True)
    return validate_and_apply_transition(request, op).output_node


def test_lax_commutation_candidate():
    for k in range(4):
        flags = [MidFlags(*bits) for bits in itertools.product((False, True), repeat=3)]
        states = [
            ProvenanceNode(
                "n", "t", k, "S", Invariant(collapsed, depth, NormalForm(None, mid)),
                hashlib.sha256(b"x").hexdigest(), ("source",),
            )
            for collapsed, depth, mid in itertools.product((False, True), (0, 1, k, k + 2), flags)
        ]
        for a, p in itertools.product(states, repeat=2):
            left = run(k, "COLLAPSE_K", run(k, "COPY_GEN", a, p))
            right = run(k, "COMPOSE_OO", run(k, "LIFT_KAPPA_S", a), run(k, "LIFT_KAPPA_S", p))
            assert left.invariant.has_collapse <= right.invariant.has_collapse
            assert min(left.invariant.d_kappa_raw, k) <= min(right.invariant.d_kappa_raw, k)
            x, y = (tuple(vars(n.invariant.nf.mid_flags).values()) for n in (left, right))
            assert all(i <= j for i, j in zip(x, y))
            # Strict unless an input already records an O+O composition.
            had_oo = a.invariant.nf.mid_flags.has_oo_comp or p.invariant.nf.mid_flags.has_oo_comp
            assert (x == y) == had_oo
