#!/usr/bin/env bash

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="${script_dir}"

usage() {
  cat <<'EOF'
Usage:
  ./run_slurm_workflow.sh [launcher options] [nextflow options and workflow params]

Launcher options:
  --profile shared|apptainer|auto
  --queue NAME
  --account NAME
  --cluster-options TEXT
  --per-cpu-mem
  --apptainer-image PATH
  --lamp-apptainer-image PATH
  --apptainer-cache-dir PATH
  --apptainer-run-options TEXT
  --help

Examples:
  ./run_slurm_workflow.sh --profile shared --input '/path/to/projectA' --polarity pos --queue short --account my_account
  ./run_slurm_workflow.sh --profile apptainer --input '/path/to/projectA,/path/to/projectB' --polarity neg --queue standard --account my_account --apptainer-image /path/to/xcms_r_env.sif
EOF
}

profile="${PROFILE:-auto}"
slurm_queue="${SLURM_QUEUE:-}"
slurm_account="${SLURM_ACCOUNT:-}"
slurm_cluster_options="${SLURM_CLUSTER_OPTIONS:-}"
slurm_per_cpu_mem="${SLURM_PER_CPU_MEM:-false}"
apptainer_image="${APPTAINER_IMAGE:-}"
lamp_apptainer_image="${LAMP_APPTAINER_IMAGE:-}"
apptainer_cache_dir="${APPTAINER_CACHE_DIR:-}"
apptainer_run_options="${APPTAINER_RUN_OPTIONS:-}"
nextflow_args=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile)
      profile="${2:-}"
      shift 2
      ;;
    --queue)
      slurm_queue="${2:-}"
      shift 2
      ;;
    --account)
      slurm_account="${2:-}"
      shift 2
      ;;
    --cluster-options)
      slurm_cluster_options="${2:-}"
      shift 2
      ;;
    --per-cpu-mem)
      slurm_per_cpu_mem="true"
      shift
      ;;
    --apptainer-image)
      apptainer_image="${2:-}"
      shift 2
      ;;
    --lamp-apptainer-image)
      lamp_apptainer_image="${2:-}"
      shift 2
      ;;
    --apptainer-cache-dir)
      apptainer_cache_dir="${2:-}"
      shift 2
      ;;
    --apptainer-run-options)
      apptainer_run_options="${2:-}"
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

if ! command -v sbatch >/dev/null 2>&1; then
  echo "sbatch is required but was not found in PATH." >&2
  exit 1
fi

if [[ "${profile}" == "auto" ]]; then
  if [[ -n "${apptainer_image}" || -n "${lamp_apptainer_image}" ]]; then
    profile="apptainer"
  else
    profile="shared"
  fi
fi

profile_args=()
param_args=()

case "${profile}" in
  shared)
    profile_args=(-profile slurm)
    ;;
  apptainer)
    profile_args=(-profile slurm_apptainer)

    if [[ -z "${apptainer_image}" ]]; then
      echo "apptainer SLURM profile requires --apptainer-image PATH." >&2
      exit 1
    fi

    param_args+=(--apptainer_image "${apptainer_image}")

    if [[ -n "${lamp_apptainer_image}" ]]; then
      param_args+=(--lamp_apptainer_image "${lamp_apptainer_image}")
    fi

    if [[ -n "${apptainer_cache_dir}" ]]; then
      param_args+=(--apptainer_cache_dir "${apptainer_cache_dir}")
    fi

    if [[ -n "${apptainer_run_options}" ]]; then
      param_args+=(--apptainer_run_options "${apptainer_run_options}")
    fi
    ;;
  *)
    echo "Unsupported profile: ${profile}" >&2
    exit 1
    ;;
esac

if [[ -n "${slurm_queue}" ]]; then
  param_args+=(--slurm_queue "${slurm_queue}")
fi

if [[ -n "${slurm_account}" ]]; then
  param_args+=(--slurm_account "${slurm_account}")
fi

if [[ -n "${slurm_cluster_options}" ]]; then
  param_args+=(--slurm_cluster_options "${slurm_cluster_options}")
fi

if [[ "${slurm_per_cpu_mem}" == "true" ]]; then
  param_args+=(--slurm_per_cpu_mem true)
fi

cd "${repo_root}"

log_dir="${repo_root}/logs"
timestamp="$(date +"%Y%m%d_%H%M%S")"
log_file="${log_dir}/run_slurm_workflow_${timestamp}.log"

mkdir -p "${log_dir}"

echo "Launching workflow with:"
echo "  profile=${profile}"
if [[ -n "${slurm_queue}" ]]; then
  echo "  slurm_queue=${slurm_queue}"
fi
if [[ -n "${slurm_account}" ]]; then
  echo "  slurm_account=${slurm_account}"
fi
if [[ "${profile}" == "apptainer" ]]; then
  echo "  apptainer_image=${apptainer_image}"
fi

echo "  log_file=${log_file}"

nohup nextflow run main.nf "${profile_args[@]}" "${param_args[@]}" "${nextflow_args[@]}" \
  >"${log_file}" 2>&1 < /dev/null &

echo "Workflow started in background (PID $!)."
