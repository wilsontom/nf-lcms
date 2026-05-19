#!/usr/bin/env bash

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="${script_dir}"
default_docker_image="sarcol-xcms:0.1.0"
default_apptainer_image="${repo_root}/containers/sarcol-xcms_0.1.0.sif"

usage() {
  cat <<'EOF'
Usage:
  ./run_workflow.sh [launcher options] [nextflow options and workflow params]

Launcher options:
  --profile docker|apptainer|local|auto
  --container-image IMAGE
  --apptainer-image PATH
  --no-build
  --help

Examples:
  ./run_workflow.sh --polarity pos
  ./run_workflow.sh --profile docker --input 'test-files' --polarity neg
  ./run_workflow.sh --profile apptainer --apptainer-image containers/sarcol-xcms_0.1.0.sif --polarity pos
EOF
}

profile="auto"
container_image="${CONTAINER_IMAGE:-${default_docker_image}}"
apptainer_image="${APPTAINER_IMAGE:-}"
build_if_missing=1
nextflow_args=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile)
      profile="${2:-}"
      shift 2
      ;;
    --container-image)
      container_image="${2:-}"
      shift 2
      ;;
    --apptainer-image)
      apptainer_image="${2:-}"
      shift 2
      ;;
    --no-build)
      build_if_missing=0
      shift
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

if [[ "${profile}" == "auto" ]]; then
  if command -v apptainer >/dev/null 2>&1; then
    profile="apptainer"
  elif command -v docker >/dev/null 2>&1; then
    profile="docker"
  else
    profile="local"
  fi
fi

profile_args=()
param_args=()

case "${profile}" in
  docker)
    if ! command -v docker >/dev/null 2>&1; then
      echo "docker profile selected but docker is not available." >&2
      exit 1
    fi

    if ! docker image inspect "${container_image}" >/dev/null 2>&1; then
      if [[ "${build_if_missing}" -eq 0 ]]; then
        echo "Container image ${container_image} was not found. Build it first or omit --no-build." >&2
        exit 1
      fi

      echo "Building Docker image ${container_image} from containers/Dockerfile"
      docker build -t "${container_image}" -f "${repo_root}/containers/Dockerfile" "${repo_root}"
    fi

    profile_args=(-profile docker)
    param_args=(--container_image "${container_image}")
    ;;
  apptainer)
    if ! command -v apptainer >/dev/null 2>&1; then
      echo "apptainer profile selected but apptainer is not available." >&2
      exit 1
    fi

    if [[ -z "${apptainer_image}" && -f "${default_apptainer_image}" ]]; then
      apptainer_image="${default_apptainer_image}"
    fi

    if [[ -z "${apptainer_image}" ]]; then
      echo "apptainer profile requires --apptainer-image PATH or ${default_apptainer_image} to exist." >&2
      exit 1
    fi

    profile_args=(-profile apptainer)
    param_args=(--apptainer_image "${apptainer_image}")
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

exec nextflow run main.nf "${profile_args[@]}" "${param_args[@]}" "${nextflow_args[@]}"
