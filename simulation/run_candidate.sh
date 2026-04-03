#!/usr/bin/env bash
# Wrapper for validating a real pipeline artifact (TorchScript .pt or OTA-style .tar.gz).
# Defaults to --input-mode images and repo test_assets/images.
# Example: ./run_candidate.sh ~/Downloads/model.tar.gz --max-latency-ms 30000
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
if [[ $# -lt 1 ]]; then
  echo "usage: $0 <path-to-model.pt-or-tar.gz> [extra run_gate.py args...]" >&2
  exit 1
fi
MODEL="$1"
shift
exec python "$ROOT/run_gate.py" --model "$MODEL" --input-mode images "$@"
