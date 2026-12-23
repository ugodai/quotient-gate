"""PO-11: property-based tests against a model of docs/PO-02-SIGNATURES.md."""
import dataclasses
import hashlib
import os

import pytest
from hypothesis import given, settings, strategies as st

from qk_rag_integrity import (
    Invariant, MidFlags, NormalForm, Origin, ProvenanceNode, TransitionRequest,
    validate_and_apply_transition,
)

# op: (agent mode, patient mode or None, result mode, last_pol)
TABLE = {
    "COPY_GEN": ("S", "S", "K", "S->K"),
    "COLLAPSE_K": ("K", None, "O", "KAPPA"),
    "LIFT_KAPPA_S": ("S", None, "O", "LIFT_KAPPA_S"),
    "SUBJECTIVIZE": ("S", "O", "S", "S->O"),
    "OBJECTIFY": ("O", "S", "O", "O->S"),
    "COMPOSE_OO": ("O", "O", "O", "O->O"),
    "REACT_KAPPA": ("S", "O", "S", "REACT_KAPPA"),
}


def nodes(sigma, k):
    depths = st.sampled_from([0, 1, k, k + 3, 10**9])
    return st.builds(
        lambda mode, collapsed, depth, flags, origin, sources, acl: ProvenanceNode(
            "n", "t", k, mode, Invariant(collapsed, depth, NormalForm(origin, MidFlags(*flags))),
            hashlib.sha256(b"x").hexdigest(), sources, acl,
        ),
        sigma, st.booleans(), depths, st.tuples(*[st.booleans()] * 3),
        st.sampled_from([None, "A", "B"]),
        st.sampled_from([("d",), ("d", "subject:a"), ("e", "subject:b"), ("subject:a",), ()]),
        st.sampled_from([True, True, True, False]),
    )


@st.composite
def requests(draw):
    k = draw(st.integers(0, 3))
    op = draw(st.sampled_from(sorted(TABLE)))
    agent_mode, patient_mode, _, _ = TABLE[op]
    # Mostly well-typed operands, so that defined transitions are common.
    mode = lambda wanted: st.sampled_from([wanted or "O"] * 6 + list("SKO"))
    agent = draw(nodes(mode(agent_mode), k))
    patient = draw(nodes(mode(patient_mode), k))
    if draw(st.integers(0, 7)) == 0:
        patient = None if patient_mode else patient
    elif patient_mode is None:
        patient = None
    flags = [draw(st.booleans()) for _ in range(4)]
    return TransitionRequest("t", k, op, agent, patient, *flags)


def model(r):
    """Return the expected result, or None where the operation is undefined."""
    a, p = r.agent, r.patient
    agent_mode, patient_mode, result_mode, pol = TABLE[r.op]
    operands = [a] if p is None else [a, p]
    subjects = {s for n in operands for s in n.source_ids if s.startswith("subject:")}
    if not all(n.acl_valid for n in operands) or len(subjects) > 1:
        return None
    if all(s.startswith("subject:") for s in a.source_ids):
        return None
    if (p is None) != (patient_mode is None) or a.sigma != agent_mode:
        return None
    if p is not None and p.sigma != patient_mode:
        return None
    mid = a.invariant.nf.mid_flags
    if r.op == "LIFT_KAPPA_S" and not (mid.has_sk_copy or r.lift_explicit):
        return None
    if r.op == "REACT_KAPPA" and not (r.k_level > 0 and p.invariant.has_collapse):
        return None
    step = r.op in ("COLLAPSE_K", "LIFT_KAPPA_S")
    origin = a.invariant.nf.origin_pol or Origin.atom(pol)
    if p is not None and p.invariant.nf.origin_pol is not None:
        origin = Origin.compose(origin, p.invariant.nf.origin_pol)
    flags = [any(vars(n.invariant.nf.mid_flags)[name] for n in operands) for name in vars(mid)]
    added = (
        r.op == "COMPOSE_OO",
        r.op in ("COPY_GEN", "LIFT_KAPPA_S"),
        r.shifted_applied or r.lax_shift_conflict,
    )
    return (
        result_mode,
        step or r.op == "REACT_KAPPA" or any(n.invariant.has_collapse for n in operands),
        max(n.invariant.d_kappa_raw for n in operands) + step,
        tuple(x or y for x, y in zip(flags, added)),
        pol,
        (origin.digest, origin.leaf_count),
    )


def observed(decision):
    node = decision.output_node
    if node is None:
        return None
    nf = node.invariant.nf
    return (
        node.sigma, node.invariant.has_collapse, node.invariant.d_kappa_raw,
        tuple(vars(nf.mid_flags).values()), nf.last_pol,
        (nf.origin_pol.digest, nf.origin_pol.leaf_count),
    )


@settings(max_examples=2000, deadline=None)
@given(requests())
def test_validator_matches_the_model(request_):
    assert observed(validate_and_apply_transition(request_, "out")) == model(request_)


@pytest.mark.skipif(not os.environ.get("QKCORE_LIB"), reason="QKCORE_LIB is not set")
@settings(max_examples=2000, deadline=None)
@given(requests())
def test_c_backend_matches_python(request_):
    from qk_rag_integrity import _qkcore_backend, validator

    native = _qkcore_backend.try_validate(request_, "out")
    assert native is not None
    assert dataclasses.asdict(native) == dataclasses.asdict(
        validator._validate_python(request_, "out")
    )
