#!/usr/bin/env bash
# backup-glm-models.sh — archive the GLM models to the NAS.
#
# USER DECISION 2026-12-10: archive ONLY the two full-precision upstream repos:
#   zai-org/GLM-5.3        (0.76 TB, BF16 safetensors)
#   zai-org/GLM-5.3-Flash  (0.33 TB, BF16 safetensors)
# NOTE: Flash is NOT a distillation of GLM-5.3 — they are two models in the
# family (Flash = smaller sibling, 320B/18B-active MoE). The unsloth "GGUF"
# repos are QUANTIZATIONS of these same weights (Q8/Q4/IQ1...) at ~1-8 bits —
# convenient ready-to-run sizes, not additional models. They are OPTIONAL:
# pass --with-ggufs for the practical Q4 quants, --everything for ALL permutations
# (~9.6 TB — the full unsloth repos are 2.55 + 5.95 TB of near-duplicates).
#
# Resumable: re-running skips verified files; it also auto-completes the shard
# that failed hash-check (model-00044).
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
H="$REPO/backup-hf-model.sh"
if [[ "${1:-}" == "--everything" ]]; then
    exec "$H" zai-org/GLM-5.3 zai-org/GLM-5.3-Flash unsloth/GLM-5.3-Flash-GGUF unsloth/GLM-5.3-GGUF "${@:2}"
fi
if [[ "${1:-}" == "--with-ggufs" ]]; then
    "$H" zai-org/GLM-5.3 || true
    "$H" zai-org/GLM-5.3-Flash || true
    "$H" unsloth/GLM-5.3-Flash-GGUF --include '^(BF16|UD-Q4_K_XL)/' || true
    "$H" unsloth/GLM-5.3-GGUF     --include '^UD-Q4_K_XL/' || true
    exit 0
fi
"$H" zai-org/GLM-5.3
"$H" zai-org/GLM-5.3-Flash
echo "Both BF16 upstream repos archived. (Optional extras: --with-ggufs, --everything)"
