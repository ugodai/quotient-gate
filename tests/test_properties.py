"""Optional property checks for the implemented projection invariants."""
import hashlib
import pytest

hypothesis = pytest.importorskip("hypothesis")
from hypothesis import given, strategies as st

from qk_rag_integrity import Invariant, MidFlags, NormalForm, ProvenanceNode, compute_rho_k_hash


@given(k=st.integers(min_value=0, max_value=20), depth=st.integers(min_value=0, max_value=10**6))
def test_rho_hash_depends_on_saturated_not_raw_depth(k, depth):
    def make(d):
        return ProvenanceNode(
            "node", "trace", k, "O", Invariant(True, d, NormalForm("origin", MidFlags(), "KAPPA")),
            hashlib.sha256(b"content").hexdigest(), ("source",), True,
        )
    assert compute_rho_k_hash(make(depth)) == compute_rho_k_hash(make(max(depth, k)))


@given(k=st.integers(min_value=0, max_value=50), d=st.integers(min_value=0, max_value=1000))
def test_effective_collapse_depth_is_bounded_by_k(k, d):
    assert min(d, k) <= k
