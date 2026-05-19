# SARCoL XCMS Workflow

This repository contains a small XCMS workflow for LC-MS mzML data where files may contain mixed positive and negative scans.

The repository includes a small bundled dataset in [test-files](./test-files) for
smoke tests and workstation validation.

Main components:

- [scripts/optimise_xcms_params.R](./scripts/optimise_xcms_params.R): optimises XCMS peak detection, RT alignment, and peak grouping parameters
- [scripts/write_xcms_processing_script.R](./scripts/write_xcms_processing_script.R): generates a standalone XCMS processing script from a `best_parameters.csv` file
- [main.nf](./main.nf): Nextflow workflow that runs optimisation, generates processing scripts, and runs processing
- [nextflow.config](./nextflow.config): local, SLURM, and SLURM+Apptainer profiles
- [SLURM_USAGE.md](./SLURM_USAGE.md): basic HPC usage instructions
- [containers/Dockerfile](./containers/Dockerfile): portable container recipe for the core R/XCMS runtime
- [containers/apptainer.def](./containers/apptainer.def): Apptainer recipe for workstation or HPC builds
- [run_workflow.sh](./run_workflow.sh): launcher that prefers Apptainer, falls back to Docker, then local R
- [run_slurm_workflow.sh](./run_slurm_workflow.sh): launcher for SLURM shared-R or SLURM+Apptainer execution

## Portable Usage

The easiest workstation setup is to use the launcher:

```bash
./run_workflow.sh --polarity pos
```

The launcher automatically:

- uses Apptainer when available
- falls back to Docker when Apptainer is unavailable
- falls back to the plain local profile when neither container runtime is installed
- builds the default Docker image `sarcol-xcms:0.1.0` on first use
- defaults to the bundled `test-files` dataset when you do not pass `--input`

To build the container manually:

```bash
docker build -t sarcol-xcms:0.1.0 -f containers/Dockerfile .
```

To build an Apptainer image manually:

```bash
apptainer build containers/sarcol-xcms_0.1.0.sif containers/apptainer.def
```

If you do not want to use containers, install the local R dependencies with:

```bash
Rscript scripts/install_workflow_deps.R
```

Or restore the recorded R environment:

```bash
Rscript -e 'install.packages("renv", repos = "https://cloud.r-project.org"); renv::restore(lockfile = "renv.lock")'
```

The optional LAMP stage still requires a LAMP-capable image or a site-specific
install command. The core packaged runtime covers the XCMS stages by default.

## Quick Start

Optimise parameters directly in R:

```bash
Rscript scripts/optimise_xcms_params.R \
  --polarities=positive,negative \
  test-files
```

When a dataset contains files with `QC` in the filename, the optimisation step
automatically uses only those QC files. If no QC-labelled files are present, it
falls back to using all mzML files in the dataset.

Generate a processing script from one optimisation result:

```bash
Rscript scripts/write_xcms_processing_script.R \
  --best=xcms-optimisation/test-files/positive/best_parameters.csv \
  --output=process_test_files_positive.R
```

Run the generated processing script:

```bash
Rscript process_test_files_positive.R --outdir=processed-test-files-positive test-files
```

## Nextflow

Run the whole workflow locally:

```bash
nextflow run main.nf --polarity pos
```

Run through the launcher with automatic container selection:

```bash
./run_workflow.sh --input 'test-files' --polarity pos
```

Run directly with the Docker profile:

```bash
nextflow run main.nf -profile docker --container_image sarcol-xcms:0.1.0 --polarity pos
```

Run directly with the Apptainer profile:

```bash
nextflow run main.nf -profile apptainer \
  --apptainer_image containers/sarcol-xcms_0.1.0.sif \
  --polarity pos
```

To publish results somewhere else, set a base output directory:

```bash
nextflow run main.nf --polarity pos -output-dir /path/to/results
```

Reduced test run:

```bash
nextflow run main.nf \
  --input 'test-files' \
  --polarity pos \
  --max_files 2
```

If you omit `--input`, the workflow defaults to the bundled `test-files`
directory. For real analyses, pass one or more dataset directories explicitly,
for example `--input '/data/projectA,/data/projectB'`.

The Nextflow workflow processes one polarity per run. Use:

- `--polarity pos` for positive-mode processing
- `--polarity neg` for negative-mode processing

The workflow uses Nextflow workflow outputs. The preferred way to change the
published results location is `-output-dir /path/to/results`. A compatibility
alias `--output /path/to/results` is also supported.

If you supply `--sample_info sample_info.csv`, the processing stage uses that CSV
to define XCMS sample groups. The file must contain:

- a sample identifier column such as `sample`, `sample_name`, `sample_id`, `file`, `file_name`, or `filename`
- a grouping column such as `sample_group`, `group`, `class`, or `sample_class`

Sample identifiers are matched against mzML basenames with or without the
polarity suffix added by the workflow.

Default published outputs:

- `nf-results/optimisation`
- `nf-results/processing-scripts`
- `nf-results/processed`
- `nf-results/lamp-input`

If you set `-output-dir /path/to/results`, those become:

- `/path/to/results/optimisation`
- `/path/to/results/processing-scripts`
- `/path/to/results/processed`
- `/path/to/results/lamp-input`

Optional LAMP annotation stage:

- disabled by default with `lamp_enabled = false`
- when enabled, writes to `nf-results/lamp-annotation` by default or `/path/to/results/lamp-annotation` when `-output-dir /path/to/results` is set
- the core packaged image does not install `lamp`; supply a custom image with `--lamp_container_image` or `--lamp_apptainer_image` if you enable this stage

Example:

```bash
nextflow run main.nf \
  --input 'test-files' \
  --polarity pos \
  --lamp_enabled true
```

## SLURM

For cluster usage, see [SLURM_USAGE.md](./SLURM_USAGE.md).

Dedicated SLURM launcher examples:

```bash
./run_slurm_workflow.sh \
  --profile shared \
  --input '/path/to/projectA' \
  --polarity pos \
  --queue short \
  --account my_account
```

```bash
./run_slurm_workflow.sh \
  --profile apptainer \
  --input '/path/to/projectA,/path/to/projectB' \
  --polarity neg \
  --queue standard \
  --account my_account \
  --apptainer-image /path/to/xcms_r_env.sif
```

Basic shared-R example:

```bash
nextflow run main.nf -profile slurm \
  --input '/path/to/projectA,/path/to/projectB' \
  --polarity pos \
  --slurm_queue standard \
  --slurm_account my_account
```

Basic Apptainer example:

```bash
nextflow run main.nf -profile slurm_apptainer \
  --input '/path/to/projectA,/path/to/projectB' \
  --polarity neg \
  --slurm_queue standard \
  --slurm_account my_account \
  --apptainer_image /path/to/xcms_r_env.sif \
  --lamp_enabled true \
  --lamp_apptainer_image /path/to/lamp_env.sif
```
