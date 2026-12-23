from __future__ import annotations

import ctypes
import hashlib
import unicodedata
from pathlib import Path
from typing import Callable, Optional, Sequence

QKCORE_SHA256_HEX_LEN = 64
QKCORE_SHA256_BIN_LEN = 32
QKCORE_ORIGIN_PREVIEW_LIMIT = 4
QKCORE_MAX_LABEL_LEN = 128
QKCORE_MAX_ID_LEN = 128
QKCORE_MAX_SOURCES = 64

SIGMA_MAP = {"S": 0, "K": 1, "O": 2}
OP_MAP = {
    "COPY_GEN": 0,
    "COLLAPSE_K": 1,
    "LIFT_KAPPA_S": 2,
    "SUBJECTIVIZE": 3,
    "OBJECTIFY": 4,
    "COMPOSE_OO": 5,
    "REACT_KAPPA": 6,
}
VERDICT_NAMES = {0: "allow", 1: "warn", 2: "block"}

SHA256Callback = ctypes.CFUNCTYPE(
    ctypes.c_int,
    ctypes.POINTER(ctypes.c_uint8),
    ctypes.c_size_t,
    ctypes.POINTER(ctypes.c_uint8),
    ctypes.c_void_p,
)


class QkLabel(ctypes.Structure):
    _fields_ = [
        ("data", ctypes.c_char * QKCORE_MAX_LABEL_LEN),
        ("len", ctypes.c_size_t),
    ]


class QkMidFlags(ctypes.Structure):
    _fields_ = [
        ("has_oo_comp", ctypes.c_bool),
        ("has_sk_copy", ctypes.c_bool),
        ("shifted_kappa", ctypes.c_bool),
    ]


class QkOrigin(ctypes.Structure):
    _fields_ = [
        ("valid", ctypes.c_bool),
        ("digest_hex", ctypes.c_char * (QKCORE_SHA256_HEX_LEN + 1)),
        ("leaf_count", ctypes.c_uint64),
        ("preview_len", ctypes.c_size_t),
        ("preview", QkLabel * QKCORE_ORIGIN_PREVIEW_LIMIT),
    ]


class QkNormalForm(ctypes.Structure):
    _fields_ = [
        ("origin_pol", QkOrigin),
        ("mid_flags", QkMidFlags),
        ("last_pol", QkLabel),
        ("has_last_pol", ctypes.c_bool),
    ]


class QkInvariant(ctypes.Structure):
    _fields_ = [
        ("has_collapse", ctypes.c_bool),
        ("d_kappa_raw", ctypes.c_int64),
        ("nf", QkNormalForm),
    ]


class QkProvenanceNode(ctypes.Structure):
    _fields_ = [
        ("node_id", ctypes.c_char * QKCORE_MAX_ID_LEN),
        ("trace_id", ctypes.c_char * QKCORE_MAX_ID_LEN),
        ("k_level", ctypes.c_int64),
        ("sigma", ctypes.c_int),
        ("invariant", QkInvariant),
        ("content_sha256", ctypes.c_char * (QKCORE_SHA256_HEX_LEN + 1)),
        ("source_count", ctypes.c_size_t),
        ("source_ids", QkLabel * QKCORE_MAX_SOURCES),
        ("acl_valid", ctypes.c_bool),
    ]


class QkTransitionRequest(ctypes.Structure):
    _fields_ = [
        ("trace_id", ctypes.c_char * QKCORE_MAX_ID_LEN),
        ("k_level", ctypes.c_int64),
        ("op", ctypes.c_int),
        ("agent", ctypes.POINTER(QkProvenanceNode)),
        ("patient", ctypes.POINTER(QkProvenanceNode)),
        ("lift_explicit", ctypes.c_bool),
        ("shifted_applied", ctypes.c_bool),
        ("has_primary_citation", ctypes.c_bool),
        ("lax_shift_conflict", ctypes.c_bool),
        ("has_depth_threshold", ctypes.c_bool),
        ("depth_threshold", ctypes.c_int64),
    ]


class QkGateDecision(ctypes.Structure):
    _fields_ = [
        ("verdict", ctypes.c_int),
        ("requires_nli_check", ctypes.c_bool),
        ("reason_mask", ctypes.c_uint32),
        ("has_output_node", ctypes.c_bool),
        ("output_node", QkProvenanceNode),
        ("computed_rho_k_hash", ctypes.c_char * (QKCORE_SHA256_HEX_LEN + 1)),
    ]


class QkCoreCtx(ctypes.Structure):
    _fields_ = [
        ("sha256", SHA256Callback),
        ("sha256_ctx", ctypes.c_void_p),
    ]


def _make_hashlib_callback() -> tuple[SHA256Callback, Callable]:
    def _sha256_cb(data_ptr, length, out_ptr, _ctx):
        if not out_ptr or (length > 0 and not data_ptr):
            return -1
        raw = ctypes.string_at(data_ptr, length) if length > 0 else b""
        digest = hashlib.sha256(raw).digest()
        ctypes.memmove(out_ptr, digest, QKCORE_SHA256_BIN_LEN)
        return 0

    cb = SHA256Callback(_sha256_cb)
    return cb, _sha256_cb


def _set_fixed_str(struct, field: str, value: str, max_len: int) -> None:
    # Assign through the struct: reading a c_char array field returns a copy.
    encoded = value.encode("utf-8")
    if len(encoded) >= max_len:
        raise ValueError(f"String exceeds {max_len - 1} bytes: {value!r}")
    setattr(struct, field, encoded)


def make_label(text: str) -> QkLabel:
    lbl = QkLabel()
    _set_fixed_str(lbl, "data", text, QKCORE_MAX_LABEL_LEN)
    lbl.len = len(text.encode("utf-8"))
    return lbl


class QkCoreBridge:
    def __init__(self, lib_path: str | Path) -> None:
        self.lib = ctypes.CDLL(str(lib_path))
        self._cb, self._cb_ref = _make_hashlib_callback()
        self.ctx = QkCoreCtx(sha256=self._cb, sha256_ctx=None)

        self.lib.qk_origin_atom.argtypes = [
            ctypes.POINTER(QkCoreCtx),
            ctypes.c_char_p,
            ctypes.POINTER(QkOrigin),
        ]
        self.lib.qk_origin_atom.restype = ctypes.c_int

        self.lib.qk_origin_compose.argtypes = [
            ctypes.POINTER(QkCoreCtx),
            ctypes.POINTER(QkOrigin),
            ctypes.POINTER(QkOrigin),
            ctypes.POINTER(QkOrigin),
        ]
        self.lib.qk_origin_compose.restype = ctypes.c_int

        self.lib.qk_compute_rho_k_hash.argtypes = [
            ctypes.POINTER(QkCoreCtx),
            ctypes.POINTER(QkProvenanceNode),
            ctypes.c_char * (QKCORE_SHA256_HEX_LEN + 1),
        ]
        self.lib.qk_compute_rho_k_hash.restype = ctypes.c_int

        self.lib.qk_validate_and_apply_transition.argtypes = [
            ctypes.POINTER(QkCoreCtx),
            ctypes.POINTER(QkTransitionRequest),
            ctypes.c_char_p,
            ctypes.POINTER(QkGateDecision),
        ]
        self.lib.qk_validate_and_apply_transition.restype = None

    def origin_atom(self, label: str) -> QkOrigin:
        out = QkOrigin()
        data = unicodedata.normalize("NFC", label).encode("utf-8")
        rc = self.lib.qk_origin_atom(ctypes.byref(self.ctx), data, ctypes.byref(out))
        if rc != 0:
            raise RuntimeError(f"qk_origin_atom failed: {rc}")
        return out

    def origin_compose(self, left: QkOrigin, right: QkOrigin) -> QkOrigin:
        out = QkOrigin()
        rc = self.lib.qk_origin_compose(
            ctypes.byref(self.ctx), ctypes.byref(left), ctypes.byref(right), ctypes.byref(out)
        )
        if rc != 0:
            raise RuntimeError(f"qk_origin_compose failed: {rc}")
        return out

    def compute_rho_k_hash(self, node: QkProvenanceNode) -> str:
        buf = (ctypes.c_char * (QKCORE_SHA256_HEX_LEN + 1))()
        rc = self.lib.qk_compute_rho_k_hash(ctypes.byref(self.ctx), ctypes.byref(node), buf)
        if rc != 0:
            raise RuntimeError(f"qk_compute_rho_k_hash failed: {rc}")
        return buf.value.decode("ascii")

    def build_node(
        self,
        *,
        node_id: str,
        trace_id: str,
        k_level: int,
        sigma: str,
        content_sha256: str,
        source_ids: Sequence[str],
        acl_valid: bool = True,
        has_collapse: bool = False,
        d_kappa_raw: int = 0,
        origin: Optional[QkOrigin] = None,
        last_pol: Optional[str] = None,
        mid_flags: tuple[bool, bool, bool] = (False, False, False),
    ) -> QkProvenanceNode:
        node = QkProvenanceNode()
        _set_fixed_str(node, "node_id", node_id, QKCORE_MAX_ID_LEN)
        _set_fixed_str(node, "trace_id", trace_id, QKCORE_MAX_ID_LEN)
        node.k_level = k_level
        node.sigma = SIGMA_MAP[sigma]
        _set_fixed_str(node, "content_sha256", content_sha256, QKCORE_SHA256_HEX_LEN + 1)
        node.acl_valid = acl_valid

        node.source_count = len(source_ids)
        for i, src in enumerate(source_ids):
            node.source_ids[i] = make_label(unicodedata.normalize("NFC", src))

        node.invariant.has_collapse = has_collapse
        node.invariant.d_kappa_raw = d_kappa_raw
        if origin is not None:
            node.invariant.nf.origin_pol = origin
        node.invariant.nf.mid_flags = QkMidFlags(*mid_flags)
        if last_pol is not None:
            node.invariant.nf.last_pol = make_label(last_pol)
            node.invariant.nf.has_last_pol = True
        return node

    def validate_transition(
        self,
        *,
        trace_id: str,
        k_level: int,
        op: str,
        agent: QkProvenanceNode,
        output_node_id: str,
        patient: Optional[QkProvenanceNode] = None,
        lift_explicit: bool = False,
        shifted_applied: bool = False,
        has_primary_citation: bool = False,
        lax_shift_conflict: bool = False,
        depth_threshold: Optional[int] = None,
    ) -> QkGateDecision:
        req = QkTransitionRequest()
        _set_fixed_str(req, "trace_id", trace_id, QKCORE_MAX_ID_LEN)
        req.k_level = k_level
        req.op = OP_MAP[op]
        req.agent = ctypes.pointer(agent)
        req.patient = ctypes.pointer(patient) if patient is not None else None
        req.lift_explicit = lift_explicit
        req.shifted_applied = shifted_applied
        req.has_primary_citation = has_primary_citation
        req.lax_shift_conflict = lax_shift_conflict
        req.has_depth_threshold = depth_threshold is not None
        req.depth_threshold = depth_threshold or 0

        dec = QkGateDecision()
        self.lib.qk_validate_and_apply_transition(
            ctypes.byref(self.ctx),
            ctypes.byref(req),
            output_node_id.encode("utf-8"),
            ctypes.byref(dec),
        )
        return dec
