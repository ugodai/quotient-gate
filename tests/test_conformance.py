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
            hashlib.sha256(sources[0].encode() if sources else b"").hexdigest(), sources, acl,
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
    tau = draw(st.sampled_from([None, None, -1, 0, 1, k, k + 1]))
    return TransitionRequest("t", k, op, agent, patient, *flags, depth_threshold=tau)


def model(r):
    """Return the expected result, or None where the operation is undefined."""
    a, p = r.agent, r.patient
    agent_mode, patient_mode, result_mode, pol = TABLE[r.op]
    operands = [a] if p is None else [a, p]
    tau = r.depth_threshold
    if tau is not None and not 0 <= tau <= r.k_level:
        return None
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


def model_gate(r, result):
    """Verdict, NLI flag, warnings, sources and content hash of the gate."""
    if result is None:
        return ("block", True, None)
    a, p = r.agent, r.patient
    uncited = (
        r.op == "SUBJECTIVIZE" and p.invariant.has_collapse and not r.has_primary_citation
    )
    warnings = [name for name, applies in (
        ("EXPLICIT_LIFT_WITHOUT_SK_COPY",
         r.op == "LIFT_KAPPA_S" and not a.invariant.nf.mid_flags.has_sk_copy),
        ("COLLAPSED_PATIENT_WITHOUT_PRIMARY_CITATION", uncited),
        ("OO_COMPOSITION_DRIFT_RISK", r.op == "COMPOSE_OO"),
        ("LAX_SHIFT_DETECTED", r.lax_shift_conflict),
        ("DEPTH_THRESHOLD_REACHED", r.depth_threshold is not None and any(
            n.invariant.d_kappa_raw >= r.depth_threshold for n in (a, p) if n)),
    ) if applies]
    nli = (
        r.op in ("OBJECTIFY", "COMPOSE_OO", "REACT_KAPPA") or r.lax_shift_conflict or uncited
        or (r.op == "COPY_GEN" and min(result[2], r.k_level) >= 1)
        or "DEPTH_THRESHOLD_REACHED" in warnings
    )
    sources = a.source_ids + (p.source_ids if p else ())
    content = f"{a.content_sha256}:{r.op}" + (f":{p.content_sha256}" if p else "")
    return (
        "warn" if warnings else "allow", nli,
        (warnings, tuple(dict.fromkeys(sources)), hashlib.sha256(content.encode()).hexdigest()),
    )


def observed_gate(decision):
    node = decision.output_node
    details = None if node is None else (decision.reasons, node.source_ids, node.content_sha256)
    return (decision.verdict, decision.requires_nli_check, details)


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
    decision = validate_and_apply_transition(request_, "out")
    expected = model(request_)
    assert observed(decision) == expected
    assert observed_gate(decision) == model_gate(request_, expected)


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
