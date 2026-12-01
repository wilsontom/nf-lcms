#!/usr/bin/env Rscript

suppressPackageStartupMessages({
  library(MSnbase)
  library(xcms)
  library(BiocParallel)
})

usage <- function() {
  cat(
    paste(
      "Usage:",
      "  Rscript scripts/optimise_xcms_params.R [--outdir=xcms-optimisation]",
      "                                        [--polarities=positive,negative]",
      "                                        [--max-files=0]",
      "                                        [--workers=auto]",
      "                                        [input_dir ...]",
      "",
      "If no input directories are supplied, immediate subdirectories containing",
      "mzML or mzML.gz files are analysed.",
      sep = "\n"
    )
  )
}

parse_args <- function(args) {
  opts <- list(
    outdir = "xcms-optimisation",
    polarities = c("positive", "negative"),
    max_files = 0L,
    workers = NA_integer_,
    input_dirs = character()
  )

  for (arg in args) {
    if (identical(arg, "--help") || identical(arg, "-h")) {
      usage()
      quit(save = "no", status = 0L)
    } else if (startsWith(arg, "--outdir=")) {
      opts$outdir <- sub("^--outdir=", "", arg)
    } else if (startsWith(arg, "--polarities=")) {
      opts$polarities <- strsplit(sub("^--polarities=", "", arg), ",", fixed = TRUE)[[1L]]
      opts$polarities <- trimws(opts$polarities)
    } else if (startsWith(arg, "--max-files=")) {
      opts$max_files <- as.integer(sub("^--max-files=", "", arg))
    } else if (startsWith(arg, "--workers=")) {
      worker_value <- sub("^--workers=", "", arg)
      opts$workers <- if (identical(worker_value, "auto")) NA_integer_ else as.integer(worker_value)
    } else if (startsWith(arg, "--")) {
      stop("Unknown option: ", arg, call. = FALSE)
    } else {
      opts$input_dirs <- c(opts$input_dirs, arg)
    }
  }

  valid_polarities <- c("positive", "negative")
  if (!all(opts$polarities %in% valid_polarities)) {
    stop("--polarities must only contain: ", paste(valid_polarities, collapse = ", "), call. = FALSE)
  }

  if (is.na(opts$max_files) || opts$max_files < 0L) {
    stop("--max-files must be a non-negative integer", call. = FALSE)
  }

  if (!is.na(opts$workers) && opts$workers < 1L) {
    stop("--workers must be a positive integer or 'auto'", call. = FALSE)
  }

  opts
}

env_int <- function(name) {
  value <- Sys.getenv(name, unset = "")
  if (!nzchar(value)) {
    return(NA_integer_)
  }
  value <- suppressWarnings(as.integer(value))
  if (is.na(value) || value < 1L) {
    return(NA_integer_)
  }
  value
}

resolve_worker_count <- function(requested = NA_integer_) {
  if (!is.na(requested) && requested > 0L) {
    return(as.integer(requested))
  }

  env_candidates <- c(
    "NXF_TASK_CPUS",
    "SLURM_CPUS_PER_TASK",
    "NSLOTS",
    "OMP_NUM_THREADS"
  )
  env_workers <- vapply(env_candidates, env_int, integer(1))
  env_workers <- env_workers[is.finite(env_workers) & env_workers > 0L]
  if (length(env_workers)) {
    return(as.integer(env_workers[[1L]]))
  }

  detected <- suppressWarnings(parallel::detectCores(logical = FALSE))
  if (!is.finite(detected) || detected < 1L) {
    detected <- 1L
  }
  as.integer(detected)
}

discover_input_dirs <- function(root = ".") {
  dirs <- list.dirs(root, recursive = FALSE, full.names = TRUE)
  keep <- vapply(
    dirs,
    function(d) length(list.files(d, pattern = "\\.mzML(\\.gz)?$", full.names = TRUE, ignore.case = TRUE)) > 0L,
    logical(1)
  )
  sort(dirs[keep])
}

list_mzml_files <- function(input_dir, max_files = 0L) {
  files <- sort(list.files(input_dir, pattern = "\\.mzML(\\.gz)?$", full.names = TRUE, ignore.case = TRUE))
  if (!length(files)) {
    stop("No mzML files found in ", input_dir, call. = FALSE)
  }
  files
}

select_optimisation_files <- function(files, max_files = 0L) {
  selected_files <- files
  message("Using all ", length(selected_files), " input file(s) for parameter optimisation.")

  if (max_files > 0L && length(selected_files) > max_files) {
    selected_files <- head(selected_files, max_files)
    message("Limiting optimisation to the first ", length(selected_files), " input file(s) because --max-files=", max_files, ".")
  }

  selected_files
}

file_stem <- function(path) {
  sub("\\.mzML(\\.gz)?$", "", basename(path), ignore.case = TRUE)
}

polarity_candidate_codes <- function(polarity) {
  switch(
    polarity,
    positive = c(1L),
    negative = c(-1L, 0L),
    stop("Unsupported polarity: ", polarity, call. = FALSE)
  )
}

filter_polarity_scans <- function(ms_data, polarity) {
  candidates <- polarity_candidate_codes(polarity)

  for (candidate in candidates) {
    filtered <- filterPolarity(ms_data, polarity = candidate)
    if (length(filtered)) {
      return(filtered)
    }
  }

  polarity_values <- tryCatch(polarity(ms_data), error = function(...) integer())
  stop(
    "No ", polarity, " MS1 scans found. Observed polarity codes: ",
    paste(sort(unique(polarity_values)), collapse = ", "),
    call. = FALSE
  )
}

try_filter_polarity_scans <- function(ms_data, polarity) {
  candidates <- polarity_candidate_codes(polarity)

  for (candidate in candidates) {
    filtered <- filterPolarity(ms_data, polarity = candidate)
    if (length(filtered)) {
      return(filtered)
    }
  }

  NULL
}

observed_polarity_codes <- function(ms_data) {
  polarity_values <- tryCatch(polarity(ms_data), error = function(...) integer())
  unique_values <- sort(unique(polarity_values))
  unique_values <- unique_values[!is.na(unique_values)]
  if (!length(unique_values)) {
    return("none")
  }
  paste(unique_values, collapse = ", ")
}

split_polarity_files <- function(files, polarity, out_dir) {
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  out_files <- character()
  skipped_files <- character()

  for (i in seq_along(files)) {
    message("  Splitting ", basename(files[[i]]), " -> ", polarity)
    ms_data <- readMSData(files = files[[i]], mode = "onDisk", msLevel. = 1L)
    filtered_ms_data <- try_filter_polarity_scans(ms_data, polarity)

    if (is.null(filtered_ms_data)) {
      skipped_files <- c(
        skipped_files,
        paste0(basename(files[[i]]), " [codes: ", observed_polarity_codes(ms_data), "]")
      )
      next
    }

    out_file <- file.path(
      out_dir,
      paste0(file_stem(files[[i]]), "_", polarity, ".mzML")
    )
    writeMSData(filtered_ms_data, file = out_file)
    out_files[[length(out_files) + 1L]] <- out_file
  }

  if (length(skipped_files)) {
    message(
      "  Skipped ", length(skipped_files), " file(s) without ", polarity,
      " scans: ", paste(skipped_files, collapse = "; ")
    )
  }

  out_files
}

peak_grid <- function() {
  expand.grid(
    ppm = c(10, 20),
    peakwidth_min = c(5, 8),
    peakwidth_max = c(20, 30),
    snthresh = c(6, 10),
    stringsAsFactors = FALSE
  )
}

align_grid <- function() {
  expand.grid(
    binSize = c(0.5, 1.0),
    response = c(1L, 2L),
    gapInit = 0.3,
    gapExtend = 2.4,
    stringsAsFactors = FALSE
  )
}

group_grid <- function() {
  expand.grid(
    bw = c(3, 5, 8),
    minFraction = c(0.5, 0.8),
    binSize = 0.01,
    stringsAsFactors = FALSE
  )
}

make_peak_params <- function(row) {
  list(
    ppm = as.numeric(row[["ppm"]]),
    peakwidth = c(as.numeric(row[["peakwidth_min"]]), as.numeric(row[["peakwidth_max"]])),
    snthresh = as.numeric(row[["snthresh"]]),
    prefilter = c(3L, 1000L),
    mzCenterFun = "wMean",
    integrate = 1L,
    mzdiff = -0.001,
    fitgauss = FALSE,
    noise = 0
  )
}

make_align_params <- function(row) {
  list(
    binSize = as.numeric(row[["binSize"]]),
    response = as.numeric(row[["response"]]),
    gapInit = as.numeric(row[["gapInit"]]),
    gapExtend = as.numeric(row[["gapExtend"]]),
    factorDiag = 2,
    factorGap = 1,
    localAlignment = FALSE
  )
}

make_group_params <- function(row, sample_groups) {
  list(
    sampleGroups = sample_groups,
    bw = as.numeric(row[["bw"]]),
    minFraction = as.numeric(row[["minFraction"]]),
    minSamples = 1L,
    binSize = as.numeric(row[["binSize"]])
  )
}

run_pipeline <- function(files, peak_params, align_params, group_params) {
  xdata <- readMSData(files = files, mode = "onDisk", msLevel. = 1L)
  serial <- SerialParam(progressbar = FALSE)

  xdata <- findChromPeaks(
    xdata,
    param = do.call(CentWaveParam, peak_params),
    BPPARAM = serial
  )
  xdata <- adjustRtime(
    xdata,
    param = do.call(ObiwarpParam, align_params)
  )
  xdata <- groupChromPeaks(
    xdata,
    param = do.call(PeakDensityParam, group_params)
  )

  xdata
}

median_or_na <- function(x) {
  x <- x[is.finite(x)]
  if (!length(x)) {
    return(NA_real_)
  }
  stats::median(x)
}

summarise_run <- function(xdata, min_present = 0.8) {
  feature_definitions <- featureDefinitions(xdata)
  if (!nrow(feature_definitions)) {
    return(list(
      n_features = 0L,
      mean_detection_rate = 0,
      median_detection_rate = 0,
      n_consistent_features = 0L,
      median_rsd = NA_real_,
      median_rt_sd = NA_real_
    ))
  }

  feature_matrix <- featureValues(xdata, value = "into")
  detection_rate <- rowMeans(!is.na(feature_matrix))
  consistent <- detection_rate >= min_present

  rsd_values <- rep(NA_real_, nrow(feature_matrix))
  if (any(consistent)) {
    rsd_values[consistent] <- apply(feature_matrix[consistent, , drop = FALSE], 1, function(intensity) {
      intensity <- intensity[!is.na(intensity)]
      if (length(intensity) < 3L) {
        return(NA_real_)
      }
      mean_intensity <- mean(intensity)
      if (!is.finite(mean_intensity) || mean_intensity <= 0) {
        return(NA_real_)
      }
      stats::sd(intensity) / mean_intensity
    })
  }

  chrom_peaks <- chromPeaks(xdata)
  rt_sd_values <- vapply(
    feature_definitions[["peakidx"]],
    function(idx) {
      idx <- idx[is.finite(idx)]
      if (length(idx) < 2L) {
        return(NA_real_)
      }
      stats::sd(chrom_peaks[idx, "rt"], na.rm = TRUE)
    },
    numeric(1)
  )

  list(
    n_features = nrow(feature_definitions),
    mean_detection_rate = mean(detection_rate),
    median_detection_rate = stats::median(detection_rate),
    n_consistent_features = sum(consistent),
    median_rsd = median_or_na(rsd_values),
    median_rt_sd = median_or_na(rt_sd_values)
  )
}

rank_score <- function(x, larger_is_better = TRUE) {
  scores <- rep(0, length(x))
  ok <- is.finite(x)
  if (!any(ok)) {
    return(scores)
  }

  if (larger_is_better) {
    scores[ok] <- rank(x[ok], ties.method = "average")
  } else {
    scores[ok] <- rank(-x[ok], ties.method = "average")
  }
  scores
}

score_results <- function(results) {
  results$score <- rank_score(results$n_features, larger_is_better = TRUE) +
    rank_score(results$mean_detection_rate, larger_is_better = TRUE) +
    rank_score(results$n_consistent_features, larger_is_better = TRUE) +
    rank_score(results$median_rsd, larger_is_better = FALSE) +
    rank_score(results$median_rt_sd, larger_is_better = FALSE)
  results
}

best_result_index <- function(results) {
  order(
    -results$score,
    -results$n_consistent_features,
    -results$mean_detection_rate,
    results$median_rsd,
    results$median_rt_sd,
    decreasing = FALSE,
    na.last = TRUE
  )[1L]
}

make_output_prefix <- function(dataset_name, polarity) {
  prefix <- paste(dataset_name, polarity, sep = "_")
  prefix <- gsub("[^[:alnum:]_.-]+", "_", prefix)
  prefix <- gsub("_+", "_", prefix)
  prefix <- gsub("^_|_$", "", prefix)

  if (!nzchar(prefix)) {
    stop("Failed to derive a valid output file prefix.", call. = FALSE)
  }

  prefix
}

evaluate_candidate <- function(
  stage_name,
  candidate_id,
  candidate,
  build_params,
  files,
  peak_params,
  align_params,
  sample_groups
) {
  candidate_list <- as.list(candidate[1, , drop = TRUE])

  tryCatch(
    {
      params <- build_params(candidate_list, sample_groups)
        xdata <- run_pipeline(
          files = files,
          peak_params = if (!is.null(peak_params)) peak_params else params$peak,
          align_params = if (!is.null(align_params)) align_params else params$align,
          group_params = params$group
        )
      metrics <- summarise_run(xdata)
      data.frame(
        stage = stage_name,
        candidate_id = candidate_id,
        candidate,
        n_features = metrics$n_features,
        mean_detection_rate = metrics$mean_detection_rate,
        median_detection_rate = metrics$median_detection_rate,
        n_consistent_features = metrics$n_consistent_features,
        median_rsd = metrics$median_rsd,
        median_rt_sd = metrics$median_rt_sd,
        error = NA_character_,
        stringsAsFactors = FALSE
      )
    },
    error = function(err) {
      data.frame(
        stage = stage_name,
        candidate_id = candidate_id,
        candidate,
        n_features = NA_integer_,
        mean_detection_rate = NA_real_,
        median_detection_rate = NA_real_,
        n_consistent_features = NA_integer_,
        median_rsd = NA_real_,
        median_rt_sd = NA_real_,
        error = conditionMessage(err),
        stringsAsFactors = FALSE
      )
    }
  )
}

parallel_candidate_apply <- function(candidate_ids, FUN, workers) {
  workers <- as.integer(max(1L, workers))
  if (workers <= 1L) {
    return(lapply(candidate_ids, FUN))
  }

  if (.Platform$OS.type == "windows") {
    return(lapply(candidate_ids, FUN))
  }

  parallel::mclapply(candidate_ids, FUN, mc.cores = workers)
}

evaluate_stage <- function(
  stage_name,
  candidate_grid,
  build_params,
  files,
  output_file,
  peak_params,
  align_params,
  sample_groups,
  workers
) {
  message("Running stage: ", stage_name)
  n_candidates <- nrow(candidate_grid)
  outer_workers <- min(as.integer(max(1L, workers)), n_candidates)

  message(
    "  Evaluating ", n_candidates, " candidate(s) with ",
    outer_workers, " parallel worker(s)"
  )

  candidate_ids <- seq_len(n_candidates)
  rows <- parallel_candidate_apply(
    candidate_ids,
    function(i) {
      evaluate_candidate(
        stage_name = stage_name,
        candidate_id = i,
        candidate = candidate_grid[i, , drop = FALSE],
        build_params = build_params,
        files = files,
        peak_params = peak_params,
        align_params = align_params,
        sample_groups = sample_groups
      )
    },
    workers = outer_workers
  )

  results <- do.call(rbind, rows)
  results <- score_results(results)
  utils::write.csv(results, file = output_file, row.names = FALSE)

  best_idx <- best_result_index(results)
  if (!length(best_idx) || !is.finite(results$score[[best_idx]]) || !is.na(results$error[[best_idx]])) {
    stop("No successful candidates in stage ", stage_name, call. = FALSE)
  }

  list(results = results, best = results[best_idx, , drop = FALSE])
}

optimise_dataset <- function(files, polarity, outdir, dataset_name, workers) {
  dir.create(outdir, recursive = TRUE, showWarnings = FALSE)
  sample_groups <- rep(1L, length(files))
  output_prefix <- make_output_prefix(dataset_name, polarity)

  default_align <- make_align_params(data.frame(binSize = 0.6, response = 1, gapInit = 0.3, gapExtend = 2.4))
  default_group <- make_group_params(data.frame(bw = 5, minFraction = 0.8, binSize = 0.01), sample_groups)

  peak_stage <- evaluate_stage(
    stage_name = "peak_detection",
    candidate_grid = peak_grid(),
    build_params = function(candidate, sample_groups) {
      list(
        peak = make_peak_params(candidate),
        group = default_group
      )
    },
    files = files,
    output_file = file.path(outdir, paste0(output_prefix, "_peak_detection_results.csv")),
    peak_params = NULL,
    align_params = default_align,
    sample_groups = sample_groups,
    workers = workers
  )
  best_peak <- make_peak_params(peak_stage$best)

  align_stage <- evaluate_stage(
    stage_name = "rt_alignment",
    candidate_grid = align_grid(),
    build_params = function(candidate, sample_groups) {
      list(
        align = make_align_params(candidate),
        group = default_group
      )
    },
    files = files,
    output_file = file.path(outdir, paste0(output_prefix, "_rt_alignment_results.csv")),
    peak_params = best_peak,
    align_params = NULL,
    sample_groups = sample_groups,
    workers = workers
  )
  best_align <- make_align_params(align_stage$best)

  group_stage <- evaluate_stage(
    stage_name = "peak_grouping",
    candidate_grid = group_grid(),
    build_params = function(candidate, sample_groups) {
      list(
        group = make_group_params(candidate, sample_groups)
      )
    },
    files = files,
    output_file = file.path(outdir, paste0(output_prefix, "_peak_grouping_results.csv")),
    peak_params = best_peak,
    align_params = best_align,
    sample_groups = sample_groups,
    workers = workers
  )

  best_group <- group_stage$best
  summary_row <- data.frame(
    polarity = polarity,
    peak_ppm = peak_stage$best$ppm,
    peakwidth_min = peak_stage$best$peakwidth_min,
    peakwidth_max = peak_stage$best$peakwidth_max,
    peak_snthresh = peak_stage$best$snthresh,
    obiwarp_binSize = align_stage$best$binSize,
    obiwarp_response = align_stage$best$response,
    obiwarp_gapInit = align_stage$best$gapInit,
    obiwarp_gapExtend = align_stage$best$gapExtend,
    grouping_bw = best_group$bw,
    grouping_minFraction = best_group$minFraction,
    grouping_binSize = best_group$binSize,
    n_features = best_group$n_features,
    mean_detection_rate = best_group$mean_detection_rate,
    median_detection_rate = best_group$median_detection_rate,
    n_consistent_features = best_group$n_consistent_features,
    median_rsd = best_group$median_rsd,
    median_rt_sd = best_group$median_rt_sd,
    score = best_group$score,
    stringsAsFactors = FALSE
  )

  utils::write.csv(summary_row, file = file.path(outdir, paste0(output_prefix, "_best_parameters.csv")), row.names = FALSE)

  list(
    summary = summary_row,
    peak_results = peak_stage$results,
    align_results = align_stage$results,
    group_results = group_stage$results
  )
}

main <- function() {
  opts <- parse_args(commandArgs(trailingOnly = TRUE))
  opts$workers <- resolve_worker_count(opts$workers)
  message("Using up to ", opts$workers, " worker(s) for parameter optimisation.")

  input_dirs <- opts$input_dirs
  if (!length(input_dirs)) {
    input_dirs <- discover_input_dirs(".")
  }
  if (!length(input_dirs)) {
    stop("No input directories found.", call. = FALSE)
  }

  dir.create(opts$outdir, recursive = TRUE, showWarnings = FALSE)
  temp_root <- file.path(tempdir(), paste0("xcms-pol-", format(Sys.time(), "%Y%m%d%H%M%S")))
  dir.create(temp_root, recursive = TRUE, showWarnings = FALSE)

  on.exit(unlink(temp_root, recursive = TRUE, force = TRUE), add = TRUE)

  combined_summary <- list()

  for (input_dir in input_dirs) {
    dataset_name <- basename(input_dir)
    message("Analysing dataset: ", dataset_name)
    raw_files <- list_mzml_files(input_dir)
    optimisation_files <- select_optimisation_files(raw_files, max_files = opts$max_files)

    for (polarity in opts$polarities) {
      message("Processing polarity: ", polarity)
      polarity_dir <- file.path(temp_root, dataset_name, polarity)
      polarity_files <- split_polarity_files(optimisation_files, polarity, polarity_dir)
      if (!length(polarity_files)) {
        message("No ", polarity, " files available for dataset ", dataset_name, "; skipping.")
        next
      }
      analysis <- optimise_dataset(
        polarity_files,
        polarity,
        opts$outdir,
        dataset_name,
        workers = opts$workers
      )
      combined_summary[[length(combined_summary) + 1L]] <- cbind(
        dataset = dataset_name,
        analysis$summary,
        stringsAsFactors = FALSE
      )
    }
  }

  if (!length(combined_summary)) {
    stop("No datasets contained any of the requested polarity modes.", call. = FALSE)
  }

  combined_summary <- do.call(rbind, combined_summary)
  utils::write.csv(combined_summary, file = file.path(opts$outdir, "best_parameters_all_datasets.csv"), row.names = FALSE)
  print(combined_summary)
}

main()
