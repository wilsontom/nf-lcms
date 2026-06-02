#!/usr/bin/env bash

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="${script_dir}"
default_apptainer_image="${repo_root}/containers/sarcol-xcms_0.1.0.sif"

usage() {
  cat <<'EOF'
Usage:
  ./run_workflow.sh [launcher options] [nextflow options and workflow params]

Launcher options:
  --profile hpc|local|auto
  --apptainer-image PATH
  --help

Examples:
  ./run_workflow.sh --polarity pos
  ./run_workflow.sh --profile hpc --apptainer-image /path/to/sarcol-xcms_0.1.0.sif --polarity pos
EOF
}

profile="auto"
apptainer_image="${APPTAINER_IMAGE:-}"
nextflow_args=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile)
      profile="${2:-}"
      shift 2
      ;;
    --apptainer-image)
      apptainer_image="${2:-}"
      shift 2
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      nextflow_args+=("$1")
      shift
      ;;
  esac
done

if ! command -v nextflow >/dev/null 2>&1; then
  echo "nextflow is required but was not found in PATH." >&2
  exit 1
fi

if [[ -z "${apptainer_image}" && -f "${default_apptainer_image}" ]]; then
  apptainer_image="${default_apptainer_image}"
fi

if [[ "${profile}" == "auto" ]]; then
  if command -v sbatch >/dev/null 2>&1 && command -v apptainer >/dev/null 2>&1 && [[ -n "${apptainer_image}" ]]; then
    profile="hpc"
  else
    profile="local"
  fi
fi

profile_args=()
param_args=()

case "${profile}" in
  hpc)
    if ! command -v sbatch >/dev/null 2>&1; then
      echo "hpc profile selected but sbatch is not available." >&2
      exit 1
    fi

    if ! command -v apptainer >/dev/null 2>&1; then
      echo "hpc profile selected but apptainer is not available." >&2
      exit 1
    fi

    if [[ -z "${apptainer_image}" ]]; then
      echo "hpc profile requires --apptainer-image PATH or ${default_apptainer_image} to exist." >&2
      exit 1
    fi

    profile_args=(-profile hpc)
    param_args=(--apptainer_image "${apptainer_image}")
    ;;
  local)
    if ! command -v Rscript >/dev/null 2>&1; then
      echo "local profile selected but Rscript is not available." >&2
      exit 1
    fi
    profile_args=(-profile local)
    ;;
  *)
    echo "Unsupported profile: ${profile}" >&2
    exit 1
    ;;
esac

cd "${repo_root}"

exec nextflow run main.nf "${profile_args[@]}" "${param_args[@]}" "${nextflow_args[@]}"
