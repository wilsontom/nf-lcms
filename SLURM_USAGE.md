# Running On SLURM

This workflow can run on an HPC cluster with SLURM using either:

- the `slurm` profile for a shared R installation on the cluster
- the `slurm_apptainer` profile for a containerized R/XCMS environment

Portable build assets for that containerized path are now included in this repo:

- `containers/Dockerfile` for a Docker build
- `containers/apptainer.def` for an Apptainer build
- `scripts/install_workflow_deps.R` for the underlying R package bootstrap
- `run_slurm_workflow.sh` for a SLURM-specific launch path

## 1. Basic Requirements

You need:

- `nextflow` available on the login node
- `sbatch` available on the login node
- access to the project directory from compute nodes
- `Rscript` plus the required R packages for the `slurm` profile
- `apptainer` for the `slurm_apptainer` profile

## 2. Test The Config

Check that the SLURM profile resolves:

```bash
nextflow config -profile slurm
```

Or for the Apptainer profile:

```bash
nextflow config -profile slurm_apptainer
```

## 3. Run With Shared Cluster R

You can use the dedicated launcher:

```bash
./run_slurm_workflow.sh \
  --profile shared \
  --input '/path/to/projectA,/path/to/projectB' \
  --polarity pos \
  --queue standard \
  --account my_account \
  --sample_info sample_info.csv
```

Or call Nextflow directly.

Example:

```bash
nextflow run main.nf -profile slurm \
  --input '/path/to/projectA,/path/to/projectB' \
  --polarity pos \
  --sample_info sample_info.csv \
  --slurm_queue standard \
  --slurm_account my_account
```

Useful options:

- `--max_files 2` for a small test run
- `-output-dir /path/to/results` to publish results outside the project directory
- `--sample_info sample_info.csv` to provide XCMS sample grouping metadata during processing
- `--slurm_queue` to select the SLURM partition
- `--slurm_account` to pass `--account=...`
- `--slurm_cluster_options` for extra raw SLURM flags
- `--slurm_per_cpu_mem true` if your cluster expects memory as `--mem-per-cpu`

Example with extra cluster options:

```bash
nextflow run main.nf -profile slurm \
  --input '/path/to/projectA' \
  --polarity pos \
  --sample_info sample_info.csv \
  --max_files 2 \
  --slurm_queue short \
  --slurm_account my_account \
  --slurm_cluster_options '--qos=test'
```

## 4. Run With Apptainer

You can use the dedicated launcher:

```bash
./run_slurm_workflow.sh \
  --profile apptainer \
  --input '/path/to/projectA,/path/to/projectB' \
  --polarity pos \
  --queue standard \
  --account my_account \
  --sample_info sample_info.csv \
  --apptainer-image /path/to/xcms_r_env.sif
```

Or call Nextflow directly.

Example:

```bash
nextflow run main.nf -profile slurm_apptainer \
  --input '/path/to/projectA,/path/to/projectB' \
  --polarity pos \
  --sample_info sample_info.csv \
  --slurm_queue standard \
  --slurm_account my_account \
  --apptainer_image /path/to/xcms_r_env.sif
```

To build that image from this repository:

```bash
apptainer build xcms_r_env.sif containers/apptainer.def
```

Optional Apptainer settings:

```bash
--apptainer_cache_dir /scratch/$USER/apptainer-cache
--apptainer_run_options '--bind /scratch,/project'
```

The `slurm_apptainer` profile enables Apptainer and sets:

- `process.executor = 'slurm'`
- `apptainer.enabled = true`
- `apptainer.autoMounts = true`

If you also want to run the downstream LAMP annotation stage, enable it and
provide a LAMP-capable container image:

```bash
nextflow run main.nf -profile slurm_apptainer \
  --input '/path/to/projectA,/path/to/projectB' \
  --polarity neg \
  --sample_info sample_info.csv \
  --slurm_queue standard \
  --slurm_account my_account \
  --apptainer_image /path/to/xcms_r_env.sif \
  --lamp_enabled true \
  --lamp_apptainer_image /path/to/lamp_env.sif
```

If the same container image contains both the R/XCMS stack and LAMP, you can
omit `--lamp_apptainer_image` and just use `--apptainer_image`.

The bundled container recipes install the XCMS runtime only. If you need LAMP
in the same image, extend `containers/Dockerfile` or `containers/apptainer.def`
with your site-specific LAMP installation step.

## 5. Resource Defaults

The SLURM profiles define these defaults in [nextflow.config](./nextflow.config):

- `OPTIMISE_XCMS`: `8` CPUs, `32 GB`, `24h`
- `GENERATE_PROCESSING_SCRIPT`: `1` CPU, `2 GB`, `1h`
- `RUN_XCMS_PROCESSING`: `8` CPUs, `32 GB`, `24h`

These are only starting points. Increase memory or walltime if your full datasets need more.

## 6. Parallelisation Behavior

The optimiser script automatically uses the task CPU allocation passed by Nextflow.

- In Nextflow, `OPTIMISE_XCMS` calls `scripts/optimise_xcms_params.R --workers=${task.cpus}`
- If a dataset includes filenames containing `QC`, optimisation is restricted to those QC files
- On SLURM, that means candidate parameter sets are evaluated in parallel inside each optimisation job

If you want to change CPU allocation, edit the relevant `cpus` setting in [nextflow.config](./nextflow.config).

## 7. Recommended First Run

Start with a small validation run:

```bash
nextflow run main.nf -profile slurm \
  --input '/path/to/projectA' \
  --polarity pos \
  --sample_info sample_info.csv \
  --max_files 2 \
  --slurm_queue short \
  --slurm_account my_account
```

If that completes cleanly, remove `--max_files 2` and repeat for any additional datasets or the other polarity as needed.

## 8. Outputs

By default, outputs are published to:

- `nf-results/optimisation`
- `nf-results/processing-scripts`
- `nf-results/processed`
- `nf-results/lamp-input`

If you set `-output-dir /path/to/results`, those become:

- `/path/to/results/optimisation`
- `/path/to/results/processing-scripts`
- `/path/to/results/processed`
- `/path/to/results/lamp-input`

If `--lamp_enabled true` is used, additional LAMP annotation outputs are
published to:

- `nf-results/lamp-annotation`

Or to `/path/to/results/lamp-annotation` when `-output-dir /path/to/results` is set.

The Nextflow work directory remains in `work/` unless you set `-work-dir`.

## 9. Common Issues

- If jobs submit but fail immediately, check that compute nodes can see the project path.
- If `slurm` works but `slurm_apptainer` fails, verify that the `.sif` image path is readable from compute nodes.
- If `--lamp_enabled true` is set, verify that `lamp` is available inside the LAMP container.
- If memory requests are rejected, try `--slurm_per_cpu_mem true` if your site uses per-CPU memory accounting.
- If your site requires additional SLURM flags, pass them through `--slurm_cluster_options`.
