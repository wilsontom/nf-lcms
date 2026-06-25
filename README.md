# nf-process-lcms

[![CI](https://github.com/wilsontom/nf-process-lcms/actions/workflows/ci.yml/badge.svg)](https://github.com/wilsontom/nf-process-lcms/actions/workflows/ci.yml)
[![Nextflow](https://img.shields.io/badge/nextflow-26.04.0-23aa62.svg)](https://www.nextflow.io/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

This repository contains a Nextflow workflow for LC-MS data processing with XCMS.

The repository includes a small bundled dataset in [testing/test-files](./testing/test-files) for smoke tests and workstation validation.

Main components:

- [scripts/optimise_xcms_params.R](./scripts/optimise_xcms_params.R): optional helper that creates `best_parameters_all_datasets.csv`
- [scripts/write_xcms_processing_script.R](./scripts/write_xcms_processing_script.R): generates a standalone XCMS processing script from a best-parameters CSV
- [main.nf](./main.nf): Nextflow workflow that processes LC-MS data with XCMS using a supplied `best_parameters_all_datasets.csv`
- [testing/best_parameters_all_datasets.csv](./testing/best_parameters_all_datasets.csv): bundled example parameter table for the included `testing/test-files` dataset
- [testing/run_smoke_test.sh](./testing/run_smoke_test.sh): smoke-test launcher for the bundled test assets
- [nextflow.config](./nextflow.config): local and HPC profiles
- [run_workflow.sh](./run_workflow.sh): launcher that prefers the HPC profile and falls back to local R

## Usage

The repository is packaged to run directly through the Nextflow workflow namespace, for example:

```bash
nextflow run <github-user-or-org>/nf-process-lcms --polarity pos
```

That command uses the bundled `testing/test-files` dataset and the bundled
`best_parameters_all_datasets.csv` file.

To run on your own data:

```bash
nextflow run <github-user-or-org>/nf-process-lcms \
  --input '/data/projectA,/data/projectB' \
  --best_parameters /path/to/best_parameters_all_datasets.csv \
  --polarity pos
```

The launcher also works for local clones:

```bash
./run_workflow.sh --polarity pos
```

## Quick Start

Create a best-parameters table outside the workflow if you do not already have one:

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
- `hpc`: runs with the SLURM executor and Apptainer enabled.

The `hpc` profile also accepts:

- `--apptainer_image`
- `--apptainer_cache_dir`
- `--apptainer_run_options`
- `--slurm_queue`
- `--slurm_account`
- `--slurm_cluster_options`
- `--slurm_per_cpu_mem true`
- `--cpus`
- `--jobid`: optional SLURM job name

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
  --max_files 2 \
  --cpus 2
```

If you omit `--input`, the workflow defaults to the bundled
`testing/test-files` directory. For real analyses, pass one or more dataset directories explicitly,
for example `--input '/data/projectA,/data/projectB'`.

The Nextflow workflow processes one polarity per run. Use:

- `--polarity pos` for positive-mode processing
- `--polarity neg` for negative-mode processing

The workflow uses `testing/best_parameters_all_datasets.csv` by
default. Override it with `--best_parameters /path/to/best_parameters_all_datasets.csv`
for real analyses.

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

When `--sample_info` is supplied, the saved `xcms_result.rds` also contains
the matched sample information in `pData(phenoData(xcms_result))`. The workflow
adds standard columns (`xcms_sample_id`, `xcms_sample_group`,
`xcms_sample_group_id`, and `xcms_input_file`) alongside the original columns
from `sample_info.csv`. If an original `sample_info.csv` column name conflicts
with an existing XCMS phenotype column, the original column is retained with a
`sample_info_` prefix. The full unfiltered CSV is also saved on the object as
`attr(xcms_result, "sample_info")$data`.

Published outputs are written directly into the first level of the output
directory. By default this is `nf-results`; if you set
`-output-dir /path/to/results`, files are written directly under
`/path/to/results`.

For each dataset and polarity, the workflow publishes:

- `<dataset>_<polarity>_process_xcms.R`
- `<dataset>_<polarity>_feature_values_into.csv`
- `<dataset>_<polarity>_feature_definitions.csv`
- `<dataset>_<polarity>_chrom_peaks.csv`
- `<dataset>_<polarity>_xcms_result.rds`
