import hashlib

from qk_rag_integrity import (
    Invariant, MidFlags, NormalForm, ProvenanceNode, TransitionRequest,
    compute_rho_k_hash, validate_and_apply_transition,
)


def node(sigma="S", *, k=1, collapse=False, depth=0, flags=None, sources=("src-1",), acl=True):
    return ProvenanceNode(
        node_id=f"{sigma}-id", trace_id="trace-1", k_level=k, sigma=sigma,
        invariant=Invariant(collapse, depth, NormalForm("seed", flags or MidFlags(), None)),
        content_sha256=hashlib.sha256(sigma.encode()).hexdigest(),
        source_ids=sources, acl_valid=acl,
    )


def test_copy_then_collapse_and_preserve_copy_flag():
    result = validate_and_apply_transition(
        TransitionRequest("trace-1", 1, "COPY_GEN", node(), node(sources=("src-2",))), "copy"
    ,)
    assert result.verdict == "allow"
    assert result.output_node.sigma == "K"
    assert result.output_node.invariant.nf.mid_flags.has_sk_copy
    collapsed = validate_and_apply_transition(
        TransitionRequest("trace-1", 1, "COLLAPSE_K", result.output_node), "object"
    )
    assert collapsed.output_node.sigma == "O"
    assert collapsed.output_node.invariant.has_collapse
    assert collapsed.output_node.invariant.d_kappa_raw == 1
    assert collapsed.output_node.source_ids == ("src-1", "src-2")


def test_lift_requires_copy_or_explicit_permission():
    denied = validate_and_apply_transition(
        TransitionRequest("trace-1", 1, "LIFT_KAPPA_S", node()), "lift-denied"
    )
    assert denied.verdict == "block"
    assert denied.reasons == ["ILLEGAL_LIFT_KAPPA_S_NO_COPY_OR_EXPLICIT_MODE"]

    allowed = validate_and_apply_transition(
        TransitionRequest("trace-1", 1, "LIFT_KAPPA_S", node(), lift_explicit=True), "lift-ok"
    )
    assert allowed.verdict == "warn"
    assert "EXPLICIT_LIFT_WITHOUT_SK_COPY" in allowed.reasons
    assert allowed.output_node.invariant.d_kappa_raw == 1


def test_reactivation_requires_nonzero_k_and_collapsed_acl_valid_patient():
    active = node("S", k=1)
    collapsed = node("O", k=1, collapse=True, depth=1)
    ok = validate_and_apply_transition(
        TransitionRequest("trace-1", 1, "REACT_KAPPA", active, collapsed), "react"
    )
    assert ok.verdict == "allow"
    assert ok.requires_nli_check
    assert ok.output_node.sigma == "S"
    assert ok.output_node.invariant.has_collapse

    k0 = validate_and_apply_transition(
        TransitionRequest("trace-1", 0, "REACT_KAPPA", node("S", k=0), node("O", k=0, collapse=True)), "k0"
    )
    assert k0.verdict == "block"
    assert k0.reasons == ["REACT_KAPPA_FORBIDDEN_AT_K0"]

    stale_acl = validate_and_apply_transition(
        TransitionRequest("trace-1", 1, "REACT_KAPPA", active, node("O", k=1, collapse=True, acl=False)), "stale"
    )
    assert stale_acl.verdict == "block"
    assert stale_acl.reasons == ["ACL_INVALID"]


def test_oo_composition_warns_and_requests_nli():
    result = validate_and_apply_transition(
        TransitionRequest("trace-1", 1, "COMPOSE_OO", node("O"), node("O", sources=("src-2",))), "compose"
    )
    assert result.verdict == "warn"
    assert result.requires_nli_check
    assert result.output_node.invariant.nf.mid_flags.has_oo_comp


def test_lax_shift_is_monotone_flag_and_requires_nli():
    result = validate_and_apply_transition(
        TransitionRequest("trace-1", 1, "SUBJECTIVIZE", node("S"), node("O"), lax_shift_conflict=True), "shift"
    )
    assert result.verdict == "warn"
    assert result.requires_nli_check
    assert result.output_node.invariant.nf.mid_flags.shifted_kappa


def test_rho_hash_uses_saturated_depth():
    low = node("O", k=1, collapse=True, depth=1)
    high = node("O", k=1, collapse=True, depth=99)
    assert compute_rho_k_hash(low) == compute_rho_k_hash(high)


def test_mismatched_trace_is_blocked():
    result = validate_and_apply_transition(
        TransitionRequest("different-trace", 1, "COLLAPSE_K", node("K")), "bad-trace"
    )
    assert result.verdict == "block"
    assert result.reasons == ["TRACE_ID_MISMATCH"]
