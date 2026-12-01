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
  --profile hpc|apptainer|local|auto
  --apptainer-image PATH_OR_URI
  --help

Examples:
  ./run_workflow.sh --polarity pos
  ./run_workflow.sh --profile hpc --apptainer-image /path/to/sarcol-xcms_0.1.0.sif --polarity pos
  ./run_workflow.sh --apptainer-image docker://ghcr.io/OWNER/IMAGE:TAG --polarity pos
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
    --apptainer-image|--apptainer_image)
      if [[ -z "${2:-}" || "${2}" == -* ]]; then
        echo "$1 requires a local SIF path or a registry URI." >&2
        exit 1
      fi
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

if [[ -z "${apptainer_image}" && -f "${default_apptainer_image}" ]] && command -v apptainer >/dev/null 2>&1; then
  apptainer_image="${default_apptainer_image}"
fi

if [[ "${profile}" == "auto" ]]; then
  if [[ -z "${apptainer_image}" ]]; then
    profile="local"
  elif command -v sbatch >/dev/null 2>&1; then
    profile="hpc"
  else
    profile="apptainer"
  fi
fi

launcher_args=(-profile "${profile}")

case "${profile}" in
  hpc|apptainer)
    if [[ "${profile}" == "hpc" ]] && ! command -v sbatch >/dev/null 2>&1; then
      echo "hpc profile selected but sbatch is not available." >&2
      exit 1
    fi

    if ! command -v apptainer >/dev/null 2>&1; then
      echo "${profile} profile selected but apptainer is not available." >&2
      exit 1
    fi

    if [[ -z "${apptainer_image}" ]]; then
      echo "${profile} profile requires --apptainer-image PATH_OR_URI or ${default_apptainer_image} to exist." >&2
      exit 1
    fi

    launcher_args+=(--apptainer_image "${apptainer_image}")
    ;;
  local)
    if ! command -v Rscript >/dev/null 2>&1; then
      echo "local profile selected but Rscript is not available." >&2
      exit 1
    fi
    ;;
  *)
    echo "Unsupported profile: ${profile}" >&2
    exit 1
    ;;
esac

cd "${repo_root}"

exec nextflow run main.nf "${launcher_args[@]}" ${nextflow_args[@]+"${nextflow_args[@]}"}
