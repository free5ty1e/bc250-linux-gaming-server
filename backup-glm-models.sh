#!/usr/bin/env bash
# backup-glm-models.sh — preserve GLM-5.3 and GLM-5.3-Flash (plus their unsloth
# GGUF repos) to the NAS via backup-hf-model.sh. Resumable: re-run to continue.
#
# Sizes (BF16 upstream): GLM-5.3 ≈ 0.76 TB, GLM-5.3-Flash ≈ 0.33 TB.
# Requires a writable NAS mount — see storage notes in .llm-wiki and config.env.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec "$REPO/backup-hf-model.sh" \
    zai-org/GLM-5.3 \
    zai-org/GLM-5.3-Flash \
    unsloth/GLM-5.3-Flash-GGUF \
    unsloth/GLM-5.3-GGUF \
    "$@"
