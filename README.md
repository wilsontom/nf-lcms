# nf-process-lcms

[![CI](https://github.com/wilsontom/nf-process-lcms/actions/workflows/ci.yml/badge.svg)](https://github.com/wilsontom/nf-process-lcms/actions/workflows/ci.yml)
[![Nextflow](https://img.shields.io/badge/nextflow-26.04.0-23aa62.svg)](https://www.nextflow.io/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

This repository contains a Nextflow workflow that optimises XCMS parameters and
processes LC-MS data in the same run. It can also process data with a supplied
parameter table.

The repository includes a small bundled dataset in [testing/test-files](./testing/test-files) for smoke tests and workstation validation.

Main components:

- [main.nf](./main.nf): entry workflow for input discovery, stage selection, and output publishing
- [subworkflows/optimise_lcms.nf](./subworkflows/optimise_lcms.nf): runs [the XCMS optimiser](./scripts/optimise_xcms_params.R) and emits a parameter table for each dataset
- [subworkflows/process_lcms.nf](./subworkflows/process_lcms.nf): generates a processing script and runs XCMS
- [scripts/write_xcms_processing_script.R](./scripts/write_xcms_processing_script.R): generates a standalone XCMS processing script from a best-parameters CSV
- [testing/best_parameters_all_datasets.csv](./testing/best_parameters_all_datasets.csv): bundled example parameter table for the included `testing/test-files` dataset
- [testing/run_smoke_test.sh](./testing/run_smoke_test.sh): smoke-test launcher for the bundled test assets
- [nextflow.config](./nextflow.config): local and HPC profiles
- [run_workflow.sh](./run_workflow.sh): launcher that selects SLURM, local Apptainer, or local R

## Usage

The repository is packaged to run directly through the Nextflow workflow namespace, for example:

```bash
nextflow run <github-user-or-org>/nf-process-lcms --polarity pos
```

That command optimises parameters and processes the bundled
`testing/test-files` dataset.

To optimise and process your own data:

```bash
nextflow run <github-user-or-org>/nf-process-lcms \
  --input '/data/projectA,/data/projectB' \
  --polarity pos
```

To reuse an existing parameter table, add
`--best_parameters /path/to/best_parameters_all_datasets.csv`.

The launcher also works for local clones:

```bash
./run_workflow.sh --polarity pos
```

## Quick Start

You can also create a best-parameters table outside Nextflow:

```bash
Rscript scripts/optimise_xcms_params.R \
  --polarities=positive,negative \
  testing/test-files
```

This writes `xcms-optimisation/best_parameters_all_datasets.csv`.

Generate a processing script for one dataset and polarity:

```bash
Rscript scripts/write_xcms_processing_script.R \
  --best=xcms-optimisation/best_parameters_all_datasets.csv \
  --dataset=test-files \
  --polarity=pos \
  --output=process_test_files_positive.R
```

Run the generated processing script:

```bash
Rscript process_test_files_positive.R --outdir=processed-test-files-positive --cpus=4 testing/test-files
```
 
## Profiles

- `local`: runs with the local executor and a local R installation.
- `apptainer`: runs with the local executor inside an Apptainer image.
- `hpc`: runs with the SLURM executor and Apptainer enabled.

Both container profiles accept `--apptainer_image`, `--apptainer_cache_dir`,
and `--apptainer_run_options`. With SLURM, use a cache directory accessible
to the compute nodes.

The `hpc` profile also accepts:

- `--slurm_queue`
- `--slurm_account`
- `--slurm_cluster_options`
- `--slurm_per_cpu_mem true`
- `--cpus`
- `--jobid`: optional SLURM job name

### Images from GitHub Container Registry

Pass a registry URI as the image. Use `docker://` for a Docker or OCI
container image, or `oras://` for a SIF published directly as an OCI artifact.
The image must contain R, XCMS, MSnbase, and BiocParallel.

```bash
./run_workflow.sh \
  --apptainer-image docker://ghcr.io/OWNER/IMAGE:TAG \
  --polarity pos
```

The launcher uses SLURM when `sbatch` is available and otherwise runs
Apptainer locally. You can also pass the URI through `APPTAINER_IMAGE` when
using the launcher, or pass it directly to Nextflow:

```bash
nextflow run main.nf -profile hpc \
  --apptainer_image oras://ghcr.io/OWNER/IMAGE:TAG \
  --polarity pos
```

Use `-profile apptainer` to run the same image on a Linux machine without
SLURM. For a private image, log in on the machine launching Nextflow with
`apptainer registry login --username YOUR_GITHUB_USER docker://ghcr.io`
and enter a token with access to the package when prompted.

## Nextflow

Run the whole workflow locally:

```bash
nextflow run main.nf --polarity pos
```

Run through the launcher with automatic container selection:

```bash
./run_workflow.sh --polarity pos
```

Run directly with the HPC profile:

```bash
nextflow run main.nf -profile hpc \
  --apptainer_image /path/to/xcms_0.1.0.sif \
  --polarity pos \
  --cpus 4
```

Run directly with the local profile:

```bash
nextflow run main.nf -profile local \
  --polarity pos
```

To publish results somewhere else, set a base output directory:

```bash
nextflow run main.nf \
  --polarity pos \
  -output-dir /path/to/results
```

Reduced test run:

```bash
nextflow run main.nf \
  --input 'testing/test-files' \
  --polarity pos \
  --optimisation_max_files 2 \
  --max_files 2 \
  --cpus 2
```

If you omit `--input`, the workflow defaults to the bundled
`testing/test-files` directory. For real analyses, pass one or more dataset directories explicitly,
for example `--input '/data/projectA,/data/projectB'`.
Use distinct directory basenames because the workflow uses each basename as its
dataset ID.

The Nextflow workflow processes one polarity per run. Use:

- `--polarity pos` for positive-mode processing
- `--polarity neg` for negative-mode processing

By default, the optimiser evaluates the input mzML files for the selected
polarity as one sample group. Use `--optimisation_max_files N` to limit the
number of input files considered for optimisation. Use `--max_files N` to
limit the number considered for processing. Both default to `0` for no limit.

When you supply `--best_parameters`, the workflow skips optimisation.
For a processing-only check on the bundled data, use
`--best_parameters testing/best_parameters_all_datasets.csv`.

Use `--cpus N` to request `N` CPU cores for each XCMS processing task. The
`xcms_heavy` Nextflow tasks request that count from the selected executor, and
the generated processing script uses it as the BiocParallel worker count for
XCMS peak detection and registers it as the default backend for later
BiocParallel-aware steps. The default is `--cpus 1`.

That CSV must contain at least:

- `dataset`
- `polarity`
- `peak_ppm`
- `peakwidth_min`
- `peakwidth_max`
- `peak_snthresh`
- `obiwarp_binSize`
- `obiwarp_response`
- `obiwarp_gapInit`
- `obiwarp_gapExtend`
- `grouping_bw`
- `grouping_minFraction`
- `grouping_binSize`

The `dataset` column must match the basename of each input directory. For
example, `--input /data/projectA` expects `dataset=projectA` in the parameter
table.

The workflow uses Nextflow workflow outputs. The preferred way to change the
published results location is `-output-dir /path/to/results`. A compatibility
alias `--output /path/to/results` is also supported.

If you supply `--sample_info sample_info.csv`, the processing stage first
filters the input directory to the mzML files listed in that CSV, then uses the
same CSV to define XCMS sample groups. Extra mzML files in the input directory
are ignored. Samples listed in `sample_info.csv` must have matching mzML files,
otherwise the run fails. The file must contain:

- a sample identifier column such as `sample`, `sample_name`, `sample_id`, `file`, `file_name`, or `filename`
- a grouping column such as `sample_group`, `group`, `class`, or `sample_class`

Sample identifiers are matched against mzML basenames with or without the
polarity suffix added by the workflow.
The optimiser uses the input dataset with its own file limit.

When `--sample_info` is supplied, the saved `xcms_result.rds` also contains
the matched sample information in `pData(phenoData(xcms_result))`. The workflow
adds standard columns (`xcms_sample_id`, `xcms_sample_group`,
`xcms_sample_group_id`, and `xcms_input_file`) alongside the original columns
from `sample_info.csv`. If an original `sample_info.csv` column name conflicts
with an existing XCMS phenotype column, the original column is retained with a
`sample_info_` prefix. The full unfiltered CSV is also saved on the object as
`attr(xcms_result, "sample_info")$data`.

The default output directory is `nf-results`. Optimisation publishes its
parameter tables and diagnostics directly in `01-optimisation/`. Each
`<dataset>_<polarity>_best_parameters_all_datasets.csv` can be reused for that
dataset and polarity.

For each dataset and polarity, the workflow publishes the processing files
directly in `02-processed/`:

- `<dataset>_<polarity>_process_xcms.R`
- `<dataset>_<polarity>_feature_values_into.csv`
- `<dataset>_<polarity>_feature_definitions.csv`
- `<dataset>_<polarity>_chrom_peaks.csv`
- `<dataset>_<polarity>_xcms_result.rds`
