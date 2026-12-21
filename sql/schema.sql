CREATE TYPE qk_sigma AS ENUM ('S', 'K', 'O');
CREATE TYPE qk_op AS ENUM (
  'COPY_GEN', 'COLLAPSE_K', 'LIFT_KAPPA_S', 'SUBJECTIVIZE',
  'OBJECTIFY', 'COMPOSE_OO', 'REACT_KAPPA'
);
CREATE TYPE gate_verdict AS ENUM ('allow', 'warn', 'block');

CREATE TABLE rag_provenance_nodes (
  node_id UUID PRIMARY KEY,
  trace_id TEXT NOT NULL,
  k_level SMALLINT NOT NULL CHECK (k_level >= 0),
  sigma qk_sigma NOT NULL,
  has_collapse BOOLEAN NOT NULL DEFAULT FALSE,
  d_kappa_raw INT NOT NULL CHECK (d_kappa_raw >= 0),
  d_kappa_eff INT GENERATED ALWAYS AS (LEAST(d_kappa_raw, k_level)) STORED,
  origin_summary JSONB CHECK (origin_summary IS NULL OR (jsonb_typeof(origin_summary) = 'object' AND (origin_summary->>'leaf_count')::INT >= 1)),
  last_pol TEXT,
  has_oo_comp BOOLEAN NOT NULL DEFAULT FALSE,
  has_sk_copy BOOLEAN NOT NULL DEFAULT FALSE,
  shifted_kappa BOOLEAN NOT NULL DEFAULT FALSE,
  rho_k_hash CHAR(64) NOT NULL,
  content_sha256 CHAR(64) NOT NULL,
  policy_verdict gate_verdict NOT NULL DEFAULT 'allow',
  requires_nli BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_prov_trace ON rag_provenance_nodes (trace_id, created_at);
CREATE INDEX idx_prov_rho_k ON rag_provenance_nodes (k_level, sigma, rho_k_hash);
CREATE INDEX idx_prov_audit ON rag_provenance_nodes (policy_verdict, requires_nli)
  WHERE policy_verdict <> 'allow' OR requires_nli;

CREATE TABLE rag_provenance_edges (
  edge_id BIGSERIAL PRIMARY KEY,
  trace_id TEXT NOT NULL,
  op qk_op NOT NULL,
  agent_node_id UUID NOT NULL REFERENCES rag_provenance_nodes(node_id),
  patient_node_id UUID REFERENCES rag_provenance_nodes(node_id),
  output_node_id UUID NOT NULL REFERENCES rag_provenance_nodes(node_id),
  lift_explicit BOOLEAN NOT NULL DEFAULT FALSE,
  shifted_applied BOOLEAN NOT NULL DEFAULT FALSE,
  acl_valid BOOLEAN NOT NULL DEFAULT TRUE,
  gate_verdict gate_verdict NOT NULL DEFAULT 'allow',
  gate_reason TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_edges_output ON rag_provenance_edges (output_node_id);
CREATE INDEX idx_edges_trace_op ON rag_provenance_edges (trace_id, op);

CREATE TABLE rag_node_sources (
  node_id UUID NOT NULL REFERENCES rag_provenance_nodes(node_id) ON DELETE CASCADE,
  source_type TEXT NOT NULL,
  source_id TEXT NOT NULL,
  content_sha256 CHAR(64) NOT NULL,
  acl_epoch INT NOT NULL DEFAULT 0,
  PRIMARY KEY (node_id, source_type, source_id)
);
