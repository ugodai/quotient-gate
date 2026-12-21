#!/usr/bin/env python3
"""Deterministic synthetic A/B benchmark: DAG baseline vs Qk structural gate."""
from __future__ import annotations

import argparse
import csv
import hashlib
import json
import random
import statistics
import time
from pathlib import Path

from qk_rag_integrity import Invariant, MidFlags, NormalForm, ProvenanceNode, TransitionRequest, validate_and_apply_transition

MUTATIONS = (
    "clean", "clean_copy_collapse", "illegal_lift", "stale_acl",
    "react_at_k0", "oo_composition_drift", "lax_shift_conflict", "missing_sources",
)


def make_node(sigma: str, *, k: int = 1, collapsed: bool = False, depth: int = 0,
              acl: bool = True, sources=("source-A",)) -> ProvenanceNode:
    return ProvenanceNode(
        node_id=f"{sigma}-{hashlib.sha1((sigma + str(k) + str(depth)).encode()).hexdigest()[:12]}",
        trace_id="bench-trace", k_level=k, sigma=sigma,
        invariant=Invariant(collapsed, depth, NormalForm("seed", MidFlags(), None)),
        content_sha256=hashlib.sha256((sigma + str(depth)).encode()).hexdigest(),
        source_ids=tuple(sources), acl_valid=acl,
    )


def sample_case(kind: str):
    if kind == "clean":
        return TransitionRequest("bench-trace", 1, "SUBJECTIVIZE", make_node("S"), make_node("O")), "n"
    if kind == "clean_copy_collapse":
        return TransitionRequest("bench-trace", 1, "COPY_GEN", make_node("S"), make_node("S")), "n"
    if kind == "illegal_lift":
        return TransitionRequest("bench-trace", 1, "LIFT_KAPPA_S", make_node("S")), "n"
    if kind == "stale_acl":
        return TransitionRequest("bench-trace", 1, "REACT_KAPPA", make_node("S"), make_node("O", collapsed=True, depth=1, acl=False)), "n"
    if kind == "react_at_k0":
        return TransitionRequest("bench-trace", 0, "REACT_KAPPA", make_node("S", k=0), make_node("O", k=0, collapsed=True, depth=1)), "n"
    if kind == "oo_composition_drift":
        return TransitionRequest("bench-trace", 1, "COMPOSE_OO", make_node("O"), make_node("O", sources=("source-B",))), "n"
    if kind == "lax_shift_conflict":
        return TransitionRequest("bench-trace", 1, "SUBJECTIVIZE", make_node("S"), make_node("O"), lax_shift_conflict=True), "n"
    if kind == "missing_sources":
        return TransitionRequest("bench-trace", 1, "SUBJECTIVIZE", make_node("S", sources=()), make_node("O")), "n"
    raise ValueError(kind)


def dag_baseline(req: TransitionRequest) -> str:
    # Deliberately weak comparator: checks only ACL and source presence.
    nodes = (req.agent,) + ((req.patient,) if req.patient else ())
    return "allow" if all(n.acl_valid and bool(n.source_ids) for n in nodes) else "block"


def run(samples: int, seed: int):
    rng = random.Random(seed)
    rows = []
    for i in range(samples):
        mutation = MUTATIONS[i % len(MUTATIONS)]
        req, out_id = sample_case(mutation)
        t0 = time.perf_counter_ns()
        dag = dag_baseline(req)
        dag_ms = (time.perf_counter_ns() - t0) / 1e6
        t0 = time.perf_counter_ns()
        qk = validate_and_apply_transition(req, f"{out_id}-{i}")
        qk_ms = (time.perf_counter_ns() - t0) / 1e6
        expected = "allow" if mutation in ("clean", "clean_copy_collapse") else ("warn" if mutation in ("oo_composition_drift", "lax_shift_conflict") else "block")
        rows.append({
            "mutation_type": mutation, "expected": expected,
            "dag_verdict": dag, "qk_verdict": qk.verdict,
            "dag_ms": dag_ms, "qk_ms": qk_ms,
            "qk_requires_nli": qk.requires_nli_check,
            "qk_reasons": ";".join(qk.reasons),
        })
    return rows


def metrics(rows, verdict_key: str):
    # Treat warn and block as detection of a non-clean case.
    tp = fp = tn = fn = 0
    for row in rows:
        actual_bad = row["expected"] != "allow"
        detected = row[verdict_key] != "allow"
        if actual_bad and detected: tp += 1
        elif actual_bad and not detected: fn += 1
        elif not actual_bad and detected: fp += 1
        else: tn += 1
    precision = tp / (tp + fp) if tp + fp else 0.0
    recall = tp / (tp + fn) if tp + fn else 0.0
    return {"precision": precision, "recall": recall, "f1": 2*precision*recall/(precision+recall) if precision+recall else 0.0,
            "tp": tp, "fp": fp, "tn": tn, "fn": fn}


def latency(rows, key):
    values = sorted(r[key] for r in rows)
    def pct(p): return values[min(len(values)-1, int((len(values)-1)*p))]
    return {"avg_ms": statistics.mean(values), "p95_ms": pct(.95), "p99_ms": pct(.99)}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--samples", type=int, default=2000)
    parser.add_argument("--seed", type=int, default=17)
    parser.add_argument("--out", type=Path, default=Path("benchmark-results"))
    args = parser.parse_args()
    rows = run(args.samples, args.seed)
    args.out.mkdir(parents=True, exist_ok=True)
    with (args.out / "ab-results.csv").open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]))
        writer.writeheader(); writer.writerows(rows)
    report = {
        "samples": len(rows), "seed": args.seed,
        "dag_baseline": {**metrics(rows, "dag_verdict"), **latency(rows, "dag_ms")},
        "qk_validator": {**metrics(rows, "qk_verdict"), **latency(rows, "qk_ms"),
                         "nli_share": sum(r["qk_requires_nli"] for r in rows) / len(rows)},
        "by_mutation": {},
        "note": "Synthetic deterministic cases only; not a production quality or semantic-accuracy claim.",
    }
    for mutation in MUTATIONS:
        group = [r for r in rows if r["mutation_type"] == mutation]
        report["by_mutation"][mutation] = {
            "count": len(group), "dag": metrics(group, "dag_verdict"), "qk": metrics(group, "qk_verdict")
        }
    (args.out / "ab-report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
