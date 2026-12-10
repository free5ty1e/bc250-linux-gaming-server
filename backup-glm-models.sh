#!/usr/bin/env bash
# backup-glm-models.sh — preserve GLM-5.3 and GLM-5.3-Flash to the NAS.
#
# STORAGE-MINIMAL SET (recommended, ~2.4 TB total):
#   - upstream BF16 safetensors (canonical, requantizable): 0.76 + 0.33 TB
#   - Flash BF16 GGUF (ready-to-run llama.cpp):             0.64 TB
#   - UD-Q4_K_XL GGUFs (the practical inference quant):     0.20 + 0.47 TB
# The full unsloth GGUF repos contain ALL quant permutations (2.55 TB Flash +
# 5.95 TB GLM-5.3 = ~8.5 TB of near-duplicates) — pass --everything if you
# truly want every permutation (also note: GLM-5.3 GGUF BF16 alone is 1.51 TB).
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
H="$REPO/backup-hf-model.sh"
if [[ "${1:-}" == "--everything" ]]; then
    exec "$H" zai-org/GLM-5.3 zai-org/GLM-5.3-Flash unsloth/GLM-5.3-Flash-GGUF unsloth/GLM-5.3-GGUF "${@:2}"
fi
"$H" zai-org/GLM-5.3 || true                      # completes the 1 failed shard
"$H" unsloth/GLM-5.3-Flash-GGUF --include '^(BF16|UD-Q4_K_XL)/' || true   # skips BF16 already staged, fetches Q4
"$H" unsloth/GLM-5.3-GGUF     --include '^UD-Q4_K_XL/'                    # 0.47 TB
echo "GLM preservation set complete."
