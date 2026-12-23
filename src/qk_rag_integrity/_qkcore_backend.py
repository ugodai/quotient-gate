"""Optional qkcore (C) backend. Returns None when Python must decide."""

from __future__ import annotations

import functools
import importlib.util
import os
from pathlib import Path

from . import validator as v

_WRAPPER = Path(__file__).resolve().parents[1] / "qkcore" / "python" / "qkcore_ctypes.py"
_INT_LIMIT = 2**62


@functools.lru_cache(maxsize=None)
def _load(lib_path: str):
    spec = importlib.util.spec_from_file_location("qkcore_ctypes", _WRAPPER)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module, module.QkCoreBridge(lib_path)


def _fits(text: str) -> bool:
    return "\0" not in text and len(text.encode("utf-8")) < 128


def _plain(text: str) -> bool:
    # qkcore hashes labels without JSON escaping.
    return _fits(text) and text.isascii() and text.isprintable() and not set(text) & {'"', "\\"}


def _supported(node: v.ProvenanceNode) -> bool:
    origin = node.invariant.nf.origin_pol
    return (
        node.sigma in ("S", "K", "O")
        and all(map(_fits, (node.node_id, node.trace_id, *node.source_ids)))
        and len(node.content_sha256) <= 64 and "\0" not in node.content_sha256
        and abs(node.k_level) < _INT_LIMIT
        and abs(node.invariant.d_kappa_raw) < _INT_LIMIT
        and (origin is None or (
            origin.leaf_count < _INT_LIMIT
            and all(map(_plain, origin.preview))
            # qkcore's preview buffer is 512 bytes and truncates silently.
            and sum(map(len, origin.preview)) <= 150
        ))
    )


def try_validate(req: v.TransitionRequest, output_node_id: str):
    nodes = [n for n in (req.agent, req.patient) if n is not None]
    if not (
        output_node_id and _fits(output_node_id) and _fits(req.trace_id)
        and abs(req.k_level) < _INT_LIMIT
        and all(map(_supported, nodes))
        # qkcore drops sources beyond 64.
        and len({s for n in nodes for s in n.source_ids}) <= 64
    ):
        return None
    c, bridge = _load(os.environ["QKCORE_LIB"])
    if req.op not in c.OP_MAP:
        return None

    def to_c(n):
        origin = n.invariant.nf.origin_pol
        c_origin = None
        if origin is not None:
            c_origin = c.QkOrigin(
                valid=True, digest_hex=origin.digest.encode(),
                leaf_count=origin.leaf_count, preview_len=len(origin.preview),
            )
            for i, label in enumerate(origin.preview):
                c_origin.preview[i] = c.make_label(label)
        flags = n.invariant.nf.mid_flags
        return bridge.build_node(
            node_id=n.node_id, trace_id=n.trace_id, k_level=n.k_level, sigma=n.sigma,
            content_sha256=n.content_sha256, source_ids=n.source_ids, acl_valid=n.acl_valid,
            has_collapse=n.invariant.has_collapse, d_kappa_raw=n.invariant.d_kappa_raw,
            origin=c_origin,
            mid_flags=(flags.has_oo_comp, flags.has_sk_copy, flags.shifted_kappa),
        )

    d = bridge.validate_transition(
        trace_id=req.trace_id, k_level=req.k_level, op=req.op, agent=to_c(req.agent),
        patient=None if req.patient is None else to_c(req.patient),
        output_node_id=output_node_id, lift_explicit=req.lift_explicit,
        shifted_applied=req.shifted_applied, has_primary_citation=req.has_primary_citation,
        lax_shift_conflict=req.lax_shift_conflict,
    )
    # Reason names in bit order, which matches the Python append order.
    names = (
        "INVALID_K_LEVEL TRACE_ID_MISMATCH MISSING_NODE_ID K_LEVEL_MISMATCH "
        "INVALID_CONTENT_SHA256 MISSING_OR_INVALID_SOURCE_IDS ACL_INVALID INVALID_COLLAPSE_DEPTH "
        "INVALID_SIGMA_COPY_GEN INVALID_SIGMA_COLLAPSE_K INVALID_SIGMA_LIFT_KAPPA_S "
        "ILLEGAL_LIFT_KAPPA_S_NO_COPY_OR_EXPLICIT_MODE EXPLICIT_LIFT_WITHOUT_SK_COPY "
        "INVALID_SIGMA_SUBJECTIVIZE COLLAPSED_PATIENT_WITHOUT_PRIMARY_CITATION "
        "INVALID_SIGMA_OBJECTIFY INVALID_SIGMA_COMPOSE_OO OO_COMPOSITION_DRIFT_RISK "
        "REACT_KAPPA_FORBIDDEN_AT_K0 INVALID_SIGMA_REACT_KAPPA "
        "REACT_KAPPA_REQUIRES_COLLAPSED_PATIENT REACT_KAPPA_ACL_INVALID LAX_SHIFT_DETECTED "
        "UNKNOWN_OP ORIGIN_OVERFLOW HASH_BACKEND_ERROR SUBJECT_ORIGIN_CONFLICT"
    ).split()
    reasons = [name for i, name in enumerate(names) if d.reason_mask >> i & 1]
    node = None
    if d.has_output_node:
        o = d.output_node
        inv, co = o.invariant, o.invariant.nf.origin_pol
        node = v.ProvenanceNode(
            node_id=o.node_id.decode(), trace_id=o.trace_id.decode(), k_level=o.k_level,
            sigma=("S", "K", "O")[o.sigma],
            invariant=v.Invariant(inv.has_collapse, inv.d_kappa_raw, v.NormalForm(
                v.Origin(co.digest_hex.decode(), co.leaf_count,
                         tuple(co.preview[i].data.decode() for i in range(co.preview_len))),
                v.MidFlags(inv.nf.mid_flags.has_oo_comp, inv.nf.mid_flags.has_sk_copy,
                           inv.nf.mid_flags.shifted_kappa),
                inv.nf.last_pol.data.decode(),
            )),
            content_sha256=o.content_sha256.decode(),
            source_ids=tuple(o.source_ids[i].data.decode() for i in range(o.source_count)),
            acl_valid=o.acl_valid,
        )
    return v.GateDecision(c.VERDICT_NAMES[d.verdict], d.requires_nli_check, reasons, node,
                          d.computed_rho_k_hash.decode())
