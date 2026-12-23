
from __future__ import annotations

from dataclasses import dataclass, field
import hashlib
import json
import os
import unicodedata
from typing import Literal, Optional, Union

Sigma = Literal["S", "K", "O"]
OpName = Literal[
    "COPY_GEN", "COLLAPSE_K", "LIFT_KAPPA_S", "SUBJECTIVIZE",
    "OBJECTIFY", "COMPOSE_OO", "REACT_KAPPA",
]
Verdict = Literal["allow", "warn", "block"]


@dataclass(frozen=True)
class MidFlags:
    has_oo_comp: bool = False
    has_sk_copy: bool = False
    shifted_kappa: bool = False


@dataclass(frozen=True, eq=False)
class Origin:
    """Fixed-size, ordered provenance summary."""

    digest: str
    leaf_count: int
    preview: tuple[str, ...] = ()

    PREVIEW_LIMIT = 4
    MAX_LEAF_COUNT = 2**64 - 1

    def __post_init__(self) -> None:
        if len(self.digest) != 64 or any(c not in "0123456789abcdef" for c in self.digest):
            raise ValueError("origin digest must be a lowercase SHA-256 hex digest")
        if self.leaf_count < 1:
            raise ValueError("origin leaf_count must be >= 1")
        if self.leaf_count > self.MAX_LEAF_COUNT:
            raise ValueError("origin leaf_count exceeds 64 bits")
        if len(self.preview) > self.PREVIEW_LIMIT:
            raise ValueError("origin preview exceeds fixed bound")
        if any(not isinstance(item, str) or not item for item in self.preview):
            raise ValueError("origin preview labels must be non-empty strings")

    def __eq__(self, other: object):
        if not isinstance(other, Origin):
            return NotImplemented
        return (self.digest, self.leaf_count) == (other.digest, other.leaf_count)

    def __hash__(self) -> int:
        return hash((self.digest, self.leaf_count))

    @classmethod
    def atom(cls, label: str) -> "Origin":
        if not label:
            raise ValueError("origin label must be non-empty")
        # Canonically equivalent spellings (NFC, NFD) name the same origin.
        label = unicodedata.normalize("NFC", label)
        digest = hashlib.sha256(b"qk-origin-atom-v1\0" + label.encode("utf-8")).hexdigest()
        return cls(digest=digest, leaf_count=1, preview=(label,))

    @classmethod
    def compose(cls, left: "Origin", right: "Origin") -> "Origin":
        payload = (
            b"qk-origin-composite-v1\0"
            + left.leaf_count.to_bytes(8, "big") + bytes.fromhex(left.digest)
            + right.leaf_count.to_bytes(8, "big") + bytes.fromhex(right.digest)
        )
        digest = hashlib.sha256(payload).hexdigest()
        preview = (left.preview + right.preview)[: cls.PREVIEW_LIMIT]
        return cls(digest=digest, leaf_count=left.leaf_count + right.leaf_count, preview=preview)

    def to_dict(self) -> dict[str, object]:
        return {"digest": self.digest, "leaf_count": self.leaf_count, "preview": list(self.preview)}


@dataclass(frozen=True)
class NormalForm:
    origin_pol: Optional[Union[str, Origin]] = None
    mid_flags: MidFlags = field(default_factory=MidFlags)
    last_pol: Optional[str] = None

    def __post_init__(self) -> None:
        if isinstance(self.origin_pol, str):
            object.__setattr__(self, "origin_pol", Origin.atom(self.origin_pol))


@dataclass(frozen=True)
class Invariant:
    has_collapse: bool = False
    d_kappa_raw: int = 0
    nf: NormalForm = field(default_factory=NormalForm)


@dataclass(frozen=True)
class ProvenanceNode:
    node_id: str
    trace_id: str
    k_level: int
    sigma: Sigma
    invariant: Invariant
    content_sha256: str
    source_ids: tuple[str, ...] = ()
    acl_valid: bool = True

    def __post_init__(self) -> None:
        # Canonically equivalent spellings (NFC, NFD) name the same source or Subject.
        object.__setattr__(
            self, "source_ids",
            tuple(
                unicodedata.normalize("NFC", s) if isinstance(s, str) else s for s in self.source_ids
            ),
        )


@dataclass(frozen=True)
class TransitionRequest:
    trace_id: str
    k_level: int
    op: OpName
    agent: ProvenanceNode
    patient: Optional[ProvenanceNode] = None
    lift_explicit: bool = False
    shifted_applied: bool = False
    has_primary_citation: bool = False
    lax_shift_conflict: bool = False
    # Gate policy: warn when an input's raw depth reaches this value. Needs k >= threshold.
    depth_threshold: Optional[int] = None


@dataclass
class GateDecision:
    verdict: Verdict
    requires_nli_check: bool
    reasons: list[str] = field(default_factory=list)
    output_node: Optional[ProvenanceNode] = None
    computed_rho_k_hash: str = ""


# A source ID with this prefix names a Subject, not a document.
SUBJECT_PREFIX = "subject:"


def compute_rho_k_hash(node: ProvenanceNode) -> str:
    """Hash the canonical, k-truncated structural projection rho_k(node)."""
    d_eff = min(node.invariant.d_kappa_raw, node.k_level)
    origin = node.invariant.nf.origin_pol
    payload = {
        "k_level": node.k_level,
        "sigma": node.sigma,
        "has_collapse": node.invariant.has_collapse,
        "d_kappa_eff": d_eff,
        # preview is diagnostic only (A-05, section 9), so it is not hashed.
        "origin": (
            {"digest": origin.digest, "leaf_count": origin.leaf_count}
            if isinstance(origin, Origin) else None
        ),
        "last_pol": node.invariant.nf.last_pol,
        "mid_flags": {
            "has_oo_comp": node.invariant.nf.mid_flags.has_oo_comp,
            "has_sk_copy": node.invariant.nf.mid_flags.has_sk_copy,
            "shifted_kappa": node.invariant.nf.mid_flags.shifted_kappa,
        },
    }
    canonical = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(canonical).hexdigest()


def _merge_mid_flags(
    a: MidFlags, p: Optional[MidFlags], op: OpName, shifted_applied: bool
) -> MidFlags:
    p_flags = p or MidFlags()
    return MidFlags(
        has_oo_comp=a.has_oo_comp or p_flags.has_oo_comp or op == "COMPOSE_OO",
        has_sk_copy=a.has_sk_copy or p_flags.has_sk_copy or op in ("COPY_GEN", "LIFT_KAPPA_S"),
        shifted_kappa=a.shifted_kappa or p_flags.shifted_kappa or shifted_applied,
    )


def validate_and_apply_transition(req: TransitionRequest, output_node_id: str) -> GateDecision:
    """Validate a Qₖ transition and construct its output node.

    Uses qkcore when QKCORE_LIB names its shared library. Inputs that qkcore
    cannot represent exactly are handled by the Python implementation.
    """
    if os.environ.get("QKCORE_LIB"):
        from . import _qkcore_backend

        decision = _qkcore_backend.try_validate(req, output_node_id)
        if decision is not None:
            return decision
    return _validate_python(req, output_node_id)


def _validate_python(req: TransitionRequest, output_node_id: str) -> GateDecision:
    reasons: list[str] = []
    verdict: Verdict = "allow"
    requires_nli = False

    def block(reason: str) -> GateDecision:
        return GateDecision("block", True, [reason], None, "")

    def warn(reason: str) -> None:
        nonlocal verdict
        if verdict != "block":
            verdict = "warn"
        reasons.append(reason)

    a, p = req.agent, req.patient

    if req.k_level < 0:
        return block("INVALID_K_LEVEL")
    if a.trace_id != req.trace_id or (p is not None and p.trace_id != req.trace_id):
        return block("TRACE_ID_MISMATCH")
    if not a.node_id or (p is not None and not p.node_id):
        return block("MISSING_NODE_ID")
    if a.k_level != req.k_level or (p is not None and p.k_level != req.k_level):
        return block("K_LEVEL_MISMATCH")

    digest_re = __import__("re").compile(r"^[a-f0-9]{64}$")
    if not digest_re.fullmatch(a.content_sha256) or (p is not None and not digest_re.fullmatch(p.content_sha256)):
        return block("INVALID_CONTENT_SHA256")
    if all(s.startswith(SUBJECT_PREFIX) for s in a.source_ids) or any(not source_id for source_id in a.source_ids):
        return block("MISSING_OR_INVALID_SOURCE_IDS")
    if p is not None and any(not source_id for source_id in p.source_ids):
        return block("MISSING_OR_INVALID_SOURCE_IDS")
    if not a.acl_valid or (p is not None and not p.acl_valid):
        return block("ACL_INVALID")
    if a.invariant.d_kappa_raw < 0 or (p is not None and p.invariant.d_kappa_raw < 0):
        return block("INVALID_COLLAPSE_DEPTH")

    tau = req.depth_threshold
    if tau is not None:
        if tau < 0:
            return block("INVALID_DEPTH_THRESHOLD")
        # Above k, equivalent states could get different decisions.
        if tau > req.k_level:
            return block("DEPTH_THRESHOLD_ABOVE_K")

    if req.op in ("COLLAPSE_K", "LIFT_KAPPA_S") and p is not None:
        return block("UNEXPECTED_PATIENT")

    if req.op == "COPY_GEN":
        if p is None or not (a.sigma == "S" and p.sigma == "S"):
            return block("INVALID_SIGMA_COPY_GEN")
        out_sigma, pol_label = "K", "S->K"
        d_raw = max(a.invariant.d_kappa_raw, p.invariant.d_kappa_raw)
        has_collapse = a.invariant.has_collapse or p.invariant.has_collapse
        requires_nli = min(d_raw, req.k_level) >= 1

    elif req.op == "COLLAPSE_K":
        if a.sigma != "K":
            return block("INVALID_SIGMA_COLLAPSE_K")
        out_sigma, pol_label = "O", "KAPPA"
        d_raw, has_collapse = a.invariant.d_kappa_raw + 1, True

    elif req.op == "LIFT_KAPPA_S":
        if a.sigma != "S":
            return block("INVALID_SIGMA_LIFT_KAPPA_S")
        if not (a.invariant.nf.mid_flags.has_sk_copy or req.lift_explicit):
            return block("ILLEGAL_LIFT_KAPPA_S_NO_COPY_OR_EXPLICIT_MODE")
        out_sigma, pol_label = "O", "LIFT_KAPPA_S"
        d_raw, has_collapse = a.invariant.d_kappa_raw + 1, True
        if not a.invariant.nf.mid_flags.has_sk_copy and req.lift_explicit:
            warn("EXPLICIT_LIFT_WITHOUT_SK_COPY")

    elif req.op == "SUBJECTIVIZE":
        if p is None or not (a.sigma == "S" and p.sigma == "O"):
            return block("INVALID_SIGMA_SUBJECTIVIZE")
        out_sigma, pol_label = "S", "S->O"
        d_raw = max(a.invariant.d_kappa_raw, p.invariant.d_kappa_raw)
        has_collapse = a.invariant.has_collapse or p.invariant.has_collapse
        if p.invariant.has_collapse and not req.has_primary_citation:
            warn("COLLAPSED_PATIENT_WITHOUT_PRIMARY_CITATION")
            requires_nli = True

    elif req.op == "OBJECTIFY":
        if p is None or not (a.sigma == "O" and p.sigma == "S"):
            return block("INVALID_SIGMA_OBJECTIFY")
        out_sigma, pol_label = "O", "O->S"
        d_raw = max(a.invariant.d_kappa_raw, p.invariant.d_kappa_raw)
        has_collapse = a.invariant.has_collapse or p.invariant.has_collapse
        requires_nli = True

    elif req.op == "COMPOSE_OO":
        if p is None or not (a.sigma == "O" and p.sigma == "O"):
            return block("INVALID_SIGMA_COMPOSE_OO")
        out_sigma, pol_label = "O", "O->O"
        d_raw = max(a.invariant.d_kappa_raw, p.invariant.d_kappa_raw)
        has_collapse = a.invariant.has_collapse or p.invariant.has_collapse
        warn("OO_COMPOSITION_DRIFT_RISK")
        requires_nli = True

    elif req.op == "REACT_KAPPA":
        if req.k_level == 0:
            return block("REACT_KAPPA_FORBIDDEN_AT_K0")
        if p is None or not (a.sigma == "S" and p.sigma == "O"):
            return block("INVALID_SIGMA_REACT_KAPPA")
        if not p.invariant.has_collapse:
            return block("REACT_KAPPA_REQUIRES_COLLAPSED_PATIENT")
        out_sigma, pol_label = "S", "REACT_KAPPA"
        d_raw, has_collapse = max(a.invariant.d_kappa_raw, p.invariant.d_kappa_raw), True
        requires_nli = True

    else:
        return block(f"UNKNOWN_OP_{req.op}")

    if req.lax_shift_conflict:
        warn("LAX_SHIFT_DETECTED")
        requires_nli = True

    if tau is not None and any(n.invariant.d_kappa_raw >= tau for n in (a, p) if n is not None):
        warn("DEPTH_THRESHOLD_REACHED")
        requires_nli = True

    # source_ids are inherited by every child, so a Subject is never lost.
    sources = a.source_ids + (p.source_ids if p else ())
    if len({s for s in sources if s.startswith(SUBJECT_PREFIX)}) > 1:
        return block("SUBJECT_CONFLICT")

    a_origin = a.invariant.nf.origin_pol
    if a_origin is None:
        a_origin = Origin.atom(pol_label)
    elif isinstance(a_origin, str):
        a_origin = Origin.atom(a_origin)

    p_origin = p.invariant.nf.origin_pol if p is not None else None
    if p_origin is None:
        origin = a_origin
    else:
        if isinstance(p_origin, str):
            p_origin = Origin.atom(p_origin)
        if a_origin.leaf_count + p_origin.leaf_count > Origin.MAX_LEAF_COUNT:
            return block("ORIGIN_OVERFLOW")
        origin = Origin.compose(a_origin, p_origin)

    mid_flags = _merge_mid_flags(
        a.invariant.nf.mid_flags,
        p.invariant.nf.mid_flags if p else None,
        req.op,
        req.shifted_applied or req.lax_shift_conflict,
    )

    out_inv = Invariant(
        has_collapse=has_collapse,
        d_kappa_raw=d_raw,
        nf=NormalForm(origin, mid_flags, pol_label),
    )

    merged_sources = tuple(dict.fromkeys(a.source_ids + (p.source_ids if p else ())))

    # Binary operations commit to both contents; unary hashes are unchanged.
    content = f"{a.content_sha256}:{req.op}"
    if p is not None:
        content += f":{p.content_sha256}"

    out_node = ProvenanceNode(
        node_id=output_node_id,
        trace_id=req.trace_id,
        k_level=req.k_level,
        sigma=out_sigma,
        invariant=out_inv,
        content_sha256=hashlib.sha256(content.encode()).hexdigest(),
        source_ids=merged_sources,
        acl_valid=a.acl_valid and (p.acl_valid if p else True),
    )

    return GateDecision(
        verdict,
        requires_nli,
        reasons,
        out_node,
        compute_rho_k_hash(out_node),
    )
