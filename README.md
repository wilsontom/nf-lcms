# nf-lcms

[![CI](https://github.com/wilsontom/nf-lcms/actions/workflows/ci.yml/badge.svg)](https://github.com/wilsontom/nf-lcms/actions/workflows/ci.yml) [![Nextflow](https://img.shields.io/badge/nextflow-26.04.0-23aa62.svg)](https://www.nextflow.io/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

A Nextflow workflow for processing liquid chromatography–mass spectrometry
(LC–MS) data with [XCMS](https://bioconductor.org/packages/xcms). It optimises
parameters for peak detection, retention-time alignment, and peak grouping,
then uses them to process each dataset.

## Requirements

Use Nextflow 25.10.0 or later and an R installation with `xcms`, `MSnbase`,
and `BiocParallel`. CI uses Nextflow 26.04.0 and R 4.3.3. The package versions
are recorded in [renv.lock](renv.lock). To install the dependencies into the
R environment used by Nextflow, run the following in R.

```r
install.packages("BiocManager", repos = "https://cloud.r-project.org")
BiocManager::install(c("xcms", "MSnbase", "BiocParallel"))
```

Supply centroided MS1 data in mzML format. The workflow also accepts
gzip-compressed mzML files. Convert and centroid vendor files first. Use a
directory for each dataset. Each run selects one polarity, including when the
input files contain scans from both polarities.

## Run the workflow

Run the workflow directly from GitHub using the dataset paths you supply.

```bash
nextflow run wilsontom/nf-lcms -profile local \
  --input '/data/study-a,/data/study-b' --polarity pos \
  -output-dir /data/lcms-results
```

Use `-r` followed by a Git tag or commit SHA to run a specific revision.
From a local checkout, replace `wilsontom/nf-lcms` with `.`.

The workflow reads files directly inside each input directory. Use distinct
directory basenames because they serve as dataset IDs and prefix the output
filenames. Results go to `nf-results` by default. Set `-output-dir` to choose
another directory. The `--output` alias is also supported.

| Parameter | Default | Use |
| --- | --- | --- |
| `--input` | Bundled `testing/test-files` | One or more comma-separated dataset directories. |
| `--polarity` | Required | Use `pos` for positive mode or `neg` for negative mode. |
| `--best_parameters` | Optimise | Reuse an XCMS parameter CSV and skip optimisation. |
| `--sample_info` | Unset | CSV that selects mzML files for processing and assigns XCMS sample groups. |
| `--optimisation_max_files` | `0` | Maximum number of input files per dataset for optimisation. `0` uses all files. |
| `--max_files` | `0` | Maximum number of input files per dataset for processing. `0` uses all eligible files. |
| `--cpus` | `1` | CPU cores per processing task. XCMS uses this count for BiocParallel workers. |

To process a dataset with sample metadata and a previously generated parameter
table, run the following command.

```bash
nextflow run wilsontom/nf-lcms -profile local \
  --input /data/study-a --polarity pos \
  --sample_info /data/samples.csv \
  --best_parameters /data/study-a_positive_best_parameters_all_datasets.csv
```

The sample CSV requires a sample identifier column (`sample`, `sample_name`,
`sample_id`, `file`, `file_name`, or `filename`) and a group column
(`sample_group`, `group`, `class`, or `sample_class`). Identifiers match mzML
basenames with or without the polarity suffix. Each listed sample must match an
input file in each dataset supplied to the run. Processing uses the listed
files, while optimisation uses the input directory and its own file limit.
By default, each stage uses one sample group.

Use a parameter CSV from a previous run or follow the column names in the
[bundled example](testing/best_parameters_all_datasets.csv). The CSV must
contain exactly one matching row for each dataset and requested polarity.
Use the input directory basename in the `dataset` column.

From a local checkout, run `PROFILE=local testing/run_smoke_test.sh` to
process two bundled files with the example parameter table.

### Slurm and Apptainer

Use `-profile hpc` for Slurm or `-profile apptainer` for local execution
with Apptainer. Supply an image containing R and the packages listed above.

```bash
nextflow run wilsontom/nf-lcms -profile hpc \
  --apptainer_image /shared/containers/xcms.sif \
  --input /shared/data/study-a --polarity pos --cpus 4 \
  -output-dir /shared/results/lcms
```

Both profiles accept `--apptainer_cache_dir` and `--apptainer_run_options`.
For Slurm, use a cache directory accessible to compute nodes. The `hpc`
profile also accepts `--slurm_queue`, `--slurm_account`,
`--slurm_cluster_options`, `--slurm_per_cpu_mem true`, and `--jobid` for
the Slurm job name.

For registry images, set `--apptainer_image` to
`docker://ghcr.io/OWNER/IMAGE:TAG` for a Docker or OCI image, or
`oras://ghcr.io/OWNER/IMAGE:TAG` for a SIF published as an OCI artifact.
From a local checkout, `./run_workflow.sh --polarity pos` can select the
execution profile automatically.

## Results

Output filenames begin with `<dataset>_<polarity>_`, where polarity is
`positive` or `negative`. The workflow publishes files directly in the stage
directories below.

| Directory | Output suffix | Contents |
| --- | --- | --- |
| `01-optimisation/` | `best_parameters_all_datasets.csv`, `best_parameters.csv` | Selected XCMS parameters. Reuse the first file with `--best_parameters`. |
| `01-optimisation/` | `peak_detection_results.csv`, `rt_alignment_results.csv`, `peak_grouping_results.csv` | Parameter search results for each optimisation step. |
| `02-processed/` | `process_xcms.R` | Standalone R script with the selected parameters embedded. |
| `02-processed/` | `feature_values_into.csv` | Integrated peak areas by feature and sample. |
| `02-processed/` | `feature_definitions.csv` | Feature definitions, including m/z and retention time. |
| `02-processed/` | `chrom_peaks.csv` | Detected chromatographic peaks. |
| `02-processed/` | `xcms_result.rds` | Complete XCMS result. Load it with `readRDS()` in an R environment with XCMS installed. |

When you supply `--sample_info`, the RDS includes matched sample metadata in
`pData(phenoData(xcms_result))` and the full CSV in
`attr(xcms_result, "sample_info")$data`.

To use the R scripts outside Nextflow, pass `--help` to the
[optimiser](scripts/optimise_xcms_params.R), the
[processing script generator](scripts/write_xcms_processing_script.R), or the
published `process_xcms.R` script.
