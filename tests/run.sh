#!/usr/bin/env bash
# Run the install test in a throwaway container.
#
# Usage: tests/run.sh [image] [headless|desktop] [fresh|existing]
#   e.g. tests/run.sh debian:13 headless existing
# Extra `docker run` options can be passed in DOCKER_RUN_ARGS,
#   e.g. DOCKER_RUN_ARGS="--dns 1.1.1.1" tests/run.sh
set -euo pipefail

IMAGE=${1:-ubuntu:24.04}
PROFILE=${2:-headless}
STATE=${3:-fresh}
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
read -ra EXTRA_ARGS <<< "${DOCKER_RUN_ARGS:-}"

docker run --rm "${EXTRA_ARGS[@]}" -v "$REPO_DIR:/src:ro" "$IMAGE" \
    bash /src/tests/container.sh "$PROFILE" "$STATE"
