import hashlib
from dataclasses import replace

import pytest

from qk_rag_integrity import (
    Invariant, MidFlags, NormalForm, Origin, ProvenanceNode, TransitionRequest,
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


def test_origin_composition_is_ordered_and_bounded():
    left = Origin.atom("left")
    right = Origin.atom("right")
    lr = Origin.compose(left, right)
    rl = Origin.compose(right, left)
    assert lr != rl
    assert lr.leaf_count == 2
    assert lr.preview == ("left", "right")
    assert len(lr.digest) == 64


def test_origin_composition_has_fixed_size_summary_for_long_histories():
    origin = Origin.atom("seed")
    for index in range(1000):
        origin = Origin.compose(origin, Origin.atom(f"leaf-{index}"))
    assert origin.leaf_count == 1001
    assert len(origin.preview) == Origin.PREVIEW_LIMIT
    assert len(origin.digest) == 64


def test_binary_transition_composes_agent_and_patient_origins():
    agent = node("O")
    patient = node("O", sources=("src-2",))
    result = validate_and_apply_transition(
        TransitionRequest("trace-1", 1, "COMPOSE_OO", agent, patient), "ordered"
    )
    origin = result.output_node.invariant.nf.origin_pol
    assert isinstance(origin, Origin)
    assert origin.leaf_count == 2
    assert origin.preview == ("seed", "seed")


def test_origin_atom_and_composition_are_deterministic():
    assert Origin.atom("same") == Origin.atom("same")
    left, right = Origin.atom("left"), Origin.atom("right")
    assert Origin.compose(left, right) == Origin.compose(left, right)


def test_origin_equality_ignores_diagnostic_preview():
    original = Origin.atom("origin")
    alternate_preview = Origin(
        digest=original.digest,
        leaf_count=original.leaf_count,
        preview=("different diagnostic label",),
    )
    assert original == alternate_preview
    assert hash(original) == hash(alternate_preview)
    assert len({original, alternate_preview}) == 1


def test_origin_composition_is_ordered_grouping_sensitive_and_non_idempotent():
    a, b, c = (Origin.atom(label) for label in ("A", "B", "C"))
    assert Origin.compose(a, b) != Origin.compose(b, a)
    assert Origin.compose(Origin.compose(a, b), c) != Origin.compose(
        a, Origin.compose(b, c)
    )
    assert Origin.compose(a, a) != a


def test_origin_composition_respects_semantic_equality_of_children():
    original = Origin.atom("origin")
    equivalent = Origin(
        digest=original.digest,
        leaf_count=original.leaf_count,
        preview=("alternate preview",),
    )
    other = Origin.atom("other")
    assert Origin.compose(original, other) == Origin.compose(equivalent, other)
    assert Origin.compose(other, original) == Origin.compose(other, equivalent)


def test_subject_source_id_is_inherited_by_every_descendant():
    def run(op, *operands):
        return validate_and_apply_transition(
            TransitionRequest("trace-1", 1, op, *operands), op
        ).output_node

    subject = node("S", sources=("subject:alice", "src-1"))
    copy = run("COPY_GEN", subject, node("S"))
    collapsed = run("COLLAPSE_K", copy)
    for child in (copy, collapsed, run("COMPOSE_OO", node("O"), collapsed),
                  run("OBJECTIFY", node("O"), subject)):
        assert "subject:alice" in child.source_ids


def test_two_different_subjects_are_blocked():
    result = validate_and_apply_transition(
        TransitionRequest(
            "trace-1", 1, "COPY_GEN",
            node("S", sources=("subject:alice", "src-1")),
            node("S", sources=("subject:bob", "src-2")),
        ),
        "mixed",
    )
    assert result.verdict == "block"
    assert result.reasons == ["SUBJECT_CONFLICT"]


def test_subject_alone_is_not_a_document_source():
    result = validate_and_apply_transition(
        TransitionRequest("trace-1", 1, "COLLAPSE_K", node("K", sources=("subject:alice",))), "x"
    )
    assert result.reasons == ["MISSING_OR_INVALID_SOURCE_IDS"]


def test_content_hash_commits_to_the_patient():
    def content(patient_text):
        patient = replace(node("O"), content_sha256=hashlib.sha256(patient_text).hexdigest())
        request = TransitionRequest("trace-1", 1, "COMPOSE_OO", node("O"), patient)
        return validate_and_apply_transition(request, "out").output_node.content_sha256

    assert content(b"first") != content(b"second")


def test_unary_content_hash_is_unchanged():
    agent = node("K")
    result = validate_and_apply_transition(
        TransitionRequest("trace-1", 1, "COLLAPSE_K", agent), "out"
    )
    expected = hashlib.sha256(f"{agent.content_sha256}:COLLAPSE_K".encode()).hexdigest()
    assert result.output_node.content_sha256 == expected


@pytest.mark.parametrize("agent_acl, patient_acl", [(False, True), (True, False)])
def test_reactivation_still_checks_both_acls(agent_acl, patient_acl):
    request = TransitionRequest(
        "trace-1", 1, "REACT_KAPPA",
        node("S", acl=agent_acl), node("O", collapse=True, depth=1, acl=patient_acl),
    )
    assert validate_and_apply_transition(request, "x").reasons == ["ACL_INVALID"]


def test_source_ids_are_nfc_normalized():
    composed, decomposed = "subject:Jos\u00e9", "subject:Jose\u0301"
    request = TransitionRequest(
        "trace-1", 1, "COPY_GEN",
        node("S", sources=(composed, "src-1")), node("S", sources=(decomposed, "src-2")),
    )
    result = validate_and_apply_transition(request, "copy")
    assert result.verdict == "allow"
    assert result.output_node.source_ids == (composed, "src-1", "src-2")
