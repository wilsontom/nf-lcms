#!/usr/bin/env bash

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "${script_dir}/.." && pwd)"
launcher="${repo_root}/run_workflow.sh"

output="${OUTPUT:-${repo_root}/nf-results/smoke-test}"
input="${INPUT:-${repo_root}/testing/test-files}"
polarity="${POLARITY:-pos}"
max_files="${MAX_FILES:-2}"
cpus="${CPUS:-1}"
resume_flag="${RESUME_FLAG:-}"
profile="${PROFILE:-auto}"
apptainer_image="${APPTAINER_IMAGE:-}"
best_parameters="${BEST_PARAMETERS:-${repo_root}/testing/best_parameters_all_datasets.csv}"

if [[ ! -x "${launcher}" ]]; then
  echo "run_workflow.sh is required but was not found or is not executable: ${launcher}" >&2
  exit 1
fi

if [[ ! -f "${best_parameters}" ]]; then
  echo "best_parameters_all_datasets.csv is required for the smoke test: ${best_parameters}" >&2
  exit 1
fi

mkdir -p "${output}"

cd "${repo_root}"

echo "Running smoke test with:"
echo "  input=${input}"
echo "  polarity=${polarity}"
echo "  max_files=${max_files}"
echo "  cpus=${cpus}"
echo "  output=${output}"
echo "  profile=${profile}"

launcher_args=(
  --profile "${profile}"
)

if [[ -n "${apptainer_image}" ]]; then
  launcher_args+=(--apptainer-image "${apptainer_image}")
fi

nextflow_args=(
  -output-dir "${output}"
  --input "${input}"
  --best_parameters "${best_parameters}"
  --polarity "${polarity}"
  --max_files "${max_files}"
  --cpus "${cpus}"
)

if [[ -n "${resume_flag}" ]]; then
  nextflow_args=("${resume_flag}" "${nextflow_args[@]}")
fi

exec "${launcher}" "${launcher_args[@]}" "${nextflow_args[@]}"
