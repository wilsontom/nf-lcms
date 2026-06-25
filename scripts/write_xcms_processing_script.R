#!/usr/bin/env Rscript

usage <- function() {
  cat(
    paste(
      "Usage:",
      "  Rscript scripts/write_xcms_processing_script.R --best=path/to/best_parameters.csv",
      "                                                [--dataset=dataset_name --polarity=pos|neg]",
      "                                                [--output=process_xcms.R]",
      "                                                [--row=1]",
      "",
      "Reads a best-parameters CSV and writes a standalone XCMS processing script",
      "with those parameters embedded. When --dataset and --polarity are supplied,",
      "the matching row is selected from best_parameters_all_datasets.csv.",
      sep = "\n"
    )
  )
}

parse_args <- function(args) {
  opts <- list(
    best = NULL,
    dataset = NULL,
    polarity = NULL,
    output = "process_xcms.R",
    row = 1L
  )

  for (arg in args) {
    if (identical(arg, "--help") || identical(arg, "-h")) {
      usage()
      quit(save = "no", status = 0L)
    } else if (startsWith(arg, "--best=")) {
      opts$best <- sub("^--best=", "", arg)
    } else if (startsWith(arg, "--dataset=")) {
      opts$dataset <- sub("^--dataset=", "", arg)
    } else if (startsWith(arg, "--polarity=")) {
      opts$polarity <- sub("^--polarity=", "", arg)
    } else if (startsWith(arg, "--output=")) {
      opts$output <- sub("^--output=", "", arg)
    } else if (startsWith(arg, "--row=")) {
      opts$row <- as.integer(sub("^--row=", "", arg))
    } else {
      stop("Unknown argument: ", arg, call. = FALSE)
    }
  }

  if (is.null(opts$best) || !nzchar(opts$best)) {
    stop("--best is required", call. = FALSE)
  }
  if (is.na(opts$row) || opts$row < 1L) {
    stop("--row must be a positive integer", call. = FALSE)
  }
  if (xor(is.null(opts$dataset), is.null(opts$polarity))) {
    stop("--dataset and --polarity must be supplied together", call. = FALSE)
  }

  opts
}

normalise_polarity <- function(value) {
  requested <- tolower(trimws(as.character(value)))
  mapping <- c(
    pos = "positive",
    positive = "positive",
    neg = "negative",
    negative = "negative"
  )
  mapped <- unname(mapping[[requested]])
  if (is.null(mapped) || !nzchar(mapped)) {
    stop("Unsupported polarity: ", value, call. = FALSE)
  }
  mapped
}

load_best_parameters <- function(path, row_index, dataset = NULL, polarity = NULL) {
  params <- utils::read.csv(path, stringsAsFactors = FALSE, check.names = FALSE)
  if (!nrow(params)) {
    stop("No rows found in ", path, call. = FALSE)
  }

  if (!is.null(dataset) && !is.null(polarity)) {
    require_columns(params, c("dataset", "polarity"), path)

    normalised_dataset <- trimws(as.character(params$dataset))
    normalised_polarity <- vapply(params$polarity, normalise_polarity, character(1))
    target_dataset <- trimws(as.character(dataset))
    target_polarity <- normalise_polarity(polarity)
    matches <- which(normalised_dataset == target_dataset & normalised_polarity == target_polarity)

    if (!length(matches)) {
      stop(
        "No matching row found in ", path,
        " for dataset=", sQuote(target_dataset),
        " and polarity=", sQuote(target_polarity),
        call. = FALSE
      )
    }
    if (length(matches) > 1L) {
      stop(
        "Multiple matching rows found in ", path,
        " for dataset=", sQuote(target_dataset),
        " and polarity=", sQuote(target_polarity),
        call. = FALSE
      )
    }

    return(params[matches[[1L]], , drop = FALSE])
  }

  if (row_index > nrow(params)) {
    stop("--row=", row_index, " is out of range for ", path, call. = FALSE)
  }
  params[row_index, , drop = FALSE]
}

require_columns <- function(params, cols, path) {
  missing_cols <- setdiff(cols, colnames(params))
  if (length(missing_cols)) {
    stop(
      "Missing required columns in ", path, ": ",
      paste(missing_cols, collapse = ", "),
      call. = FALSE
    )
  }
}

quote_string <- function(x) {
  dQuote(as.character(x), q = FALSE)
}

build_script_text <- function(params, source_csv) {
  polarity <- as.character(params$polarity[[1L]])
  peak_ppm <- as.numeric(params$peak_ppm[[1L]])
  peakwidth_min <- as.numeric(params$peakwidth_min[[1L]])
  peakwidth_max <- as.numeric(params$peakwidth_max[[1L]])
  peak_snthresh <- as.numeric(params$peak_snthresh[[1L]])
  obiwarp_binSize <- as.numeric(params$obiwarp_binSize[[1L]])
  obiwarp_response <- as.numeric(params$obiwarp_response[[1L]])
  obiwarp_gapInit <- as.numeric(params$obiwarp_gapInit[[1L]])
  obiwarp_gapExtend <- as.numeric(params$obiwarp_gapExtend[[1L]])
  grouping_bw <- as.numeric(params$grouping_bw[[1L]])
  grouping_minFraction <- as.numeric(params$grouping_minFraction[[1L]])
  grouping_binSize <- as.numeric(params$grouping_binSize[[1L]])

  lines <- c(
    "#!/usr/bin/env Rscript",
    "",
    sprintf("# Generated from %s", normalizePath(source_csv, winslash = "/", mustWork = FALSE)),
    "",
    "suppressPackageStartupMessages({",
    "  library(MSnbase)",
    "  library(xcms)",
    "  library(BiocParallel)",
    "})",
    "",
    sprintf("TARGET_POLARITY <- %s", quote_string(polarity)),
    sprintf("PEAK_PPM <- %s", format(peak_ppm, scientific = FALSE, trim = TRUE)),
    sprintf("PEAKWIDTH <- c(%s, %s)", format(peakwidth_min, scientific = FALSE, trim = TRUE), format(peakwidth_max, scientific = FALSE, trim = TRUE)),
    sprintf("PEAK_SNTHRESH <- %s", format(peak_snthresh, scientific = FALSE, trim = TRUE)),
    sprintf("OBIWARP_BINSIZE <- %s", format(obiwarp_binSize, scientific = FALSE, trim = TRUE)),
    sprintf("OBIWARP_RESPONSE <- %s", format(obiwarp_response, scientific = FALSE, trim = TRUE)),
    sprintf("OBIWARP_GAPINIT <- %s", format(obiwarp_gapInit, scientific = FALSE, trim = TRUE)),
    sprintf("OBIWARP_GAPEXTEND <- %s", format(obiwarp_gapExtend, scientific = FALSE, trim = TRUE)),
    sprintf("GROUPING_BW <- %s", format(grouping_bw, scientific = FALSE, trim = TRUE)),
    sprintf("GROUPING_MINFRACTION <- %s", format(grouping_minFraction, scientific = FALSE, trim = TRUE)),
    sprintf("GROUPING_BINSIZE <- %s", format(grouping_binSize, scientific = FALSE, trim = TRUE)),
    "",
    "usage <- function() {",
    "  cat(",
    "    paste(",
    "      \"Usage:\",",
    "      \"  Rscript process_xcms.R [--outdir=xcms-processed] [--max-files=0] [--cpus=1] [--sample-info=sample_info.csv] input_dir\",",
    "      \"\",",
    "      \"Processes mzML or mzML.gz files using embedded XCMS parameters.\",",
    "      \"If --sample-info is supplied, the CSV must contain a sample identifier column\",",
    "      \"(for example sample, sample_name, sample_id, file, file_name, or filename)\",",
    "      \"and a grouping column (for example sample_group, group, class, or sample_class).\",",
    "      sep = \"\\n\"",
    "    )",
    "  )",
    "}",
    "",
    "parse_args <- function(args) {",
    "  opts <- list(",
    "    outdir = \"xcms-processed\",",
    "    max_files = 0L,",
    "    cpus = 1L,",
    "    sample_info = NULL,",
    "    input_dir = NULL",
    "  )",
    "",
    "  for (arg in args) {",
    "    if (identical(arg, \"--help\") || identical(arg, \"-h\")) {",
    "      usage()",
    "      quit(save = \"no\", status = 0L)",
    "    } else if (startsWith(arg, \"--outdir=\")) {",
    "      opts$outdir <- sub(\"^--outdir=\", \"\", arg)",
    "    } else if (startsWith(arg, \"--max-files=\")) {",
    "      opts$max_files <- as.integer(sub(\"^--max-files=\", \"\", arg))",
    "    } else if (startsWith(arg, \"--cpus=\")) {",
    "      opts$cpus <- as.integer(sub(\"^--cpus=\", \"\", arg))",
    "    } else if (startsWith(arg, \"--sample-info=\")) {",
    "      opts$sample_info <- sub(\"^--sample-info=\", \"\", arg)",
    "    } else if (startsWith(arg, \"--\")) {",
    "      stop(\"Unknown option: \", arg, call. = FALSE)",
    "    } else {",
    "      opts$input_dir <- arg",
    "    }",
    "  }",
    "",
    "  if (is.null(opts$input_dir) || !nzchar(opts$input_dir)) {",
    "    stop(\"input_dir is required\", call. = FALSE)",
    "  }",
    "  if (is.na(opts$max_files) || opts$max_files < 0L) {",
    "    stop(\"--max-files must be a non-negative integer\", call. = FALSE)",
    "  }",
    "  if (is.na(opts$cpus) || opts$cpus < 1L) {",
    "    stop(\"--cpus must be a positive integer\", call. = FALSE)",
    "  }",
    "",
    "  opts",
    "}",
    "",
    "file_stem <- function(path) {",
    "  sub(\"\\\\.mzML(\\\\.gz)?$\", \"\", basename(path), ignore.case = TRUE)",
    "}",
    "",
    "remove_polarity_suffix <- function(sample_ids, polarity) {",
    "  suffix <- paste0(\"_\", polarity)",
    "  keep <- endsWith(tolower(sample_ids), tolower(suffix))",
    "  trimmed <- sample_ids",
    "  trimmed[keep] <- substr(trimmed[keep], 1L, nchar(trimmed[keep]) - nchar(suffix))",
    "  trimmed",
    "}",
    "",
    "list_mzml_files <- function(input_dir, max_files = 0L) {",
    "  files <- sort(list.files(input_dir, pattern = \"\\\\.mzML(\\\\.gz)?$\", full.names = TRUE, ignore.case = TRUE))",
    "  if (!length(files)) {",
    "    stop(\"No mzML files found in \", input_dir, call. = FALSE)",
    "  }",
    "  if (max_files > 0L) {",
    "    files <- head(files, max_files)",
    "  }",
    "  files",
    "}",
    "",
    "polarity_candidate_codes <- function(polarity) {",
    "  switch(",
    "    polarity,",
    "    positive = c(1L),",
    "    negative = c(-1L, 0L),",
    "    stop(\"Unsupported polarity: \", polarity, call. = FALSE)",
    "  )",
    "}",
    "",
    "try_filter_polarity_scans <- function(ms_data, polarity) {",
    "  candidates <- polarity_candidate_codes(polarity)",
    "  for (candidate in candidates) {",
    "    filtered <- filterPolarity(ms_data, polarity = candidate)",
    "    if (length(filtered)) {",
    "      return(filtered)",
    "    }",
    "  }",
    "  NULL",
    "}",
    "",
    "observed_polarity_codes <- function(ms_data) {",
    "  polarity_values <- tryCatch(polarity(ms_data), error = function(...) integer())",
    "  unique_values <- sort(unique(polarity_values))",
    "  unique_values <- unique_values[!is.na(unique_values)]",
    "  if (!length(unique_values)) {",
    "    return(\"none\")",
    "  }",
    "  paste(unique_values, collapse = \", \")",
    "}",
    "",
    "serialise_list_columns <- function(df) {",
    "  is_list_col <- vapply(df, is.list, logical(1))",
    "  if (!any(is_list_col)) {",
    "    return(df)",
    "  }",
    "",
    "  for (nm in names(df)[is_list_col]) {",
    "    df[[nm]] <- vapply(",
    "      df[[nm]],",
    "      function(x) paste(x, collapse = \";\"),",
    "      character(1)",
    "    )",
    "  }",
    "",
    "  df",
    "}",
    "",
    "find_column_name <- function(df, candidates, description) {",
    "  df_names <- names(df)",
    "  lower_names <- tolower(df_names)",
    "  for (candidate in tolower(candidates)) {",
    "    idx <- match(candidate, lower_names)",
    "    if (!is.na(idx)) {",
    "      return(df_names[[idx]])",
    "    }",
    "  }",
    "  stop(",
    "    \"sample_info.csv must contain a \", description,",
    "    \" column. Looked for: \", paste(candidates, collapse = \", \"),",
    "    call. = FALSE",
    "  )",
    "}",
    "",
    "read_sample_info <- function(sample_info) {",
    "  if (!file.exists(sample_info)) {",
    "    stop(\"sample_info.csv not found: \", sample_info, call. = FALSE)",
    "  }",
    "",
    "  sample_info_df <- utils::read.csv(sample_info, stringsAsFactors = FALSE, check.names = FALSE)",
    "  if (!nrow(sample_info_df)) {",
    "    stop(\"No rows found in sample_info.csv: \", sample_info, call. = FALSE)",
    "  }",
    "  if (any(!nzchar(colnames(sample_info_df)))) {",
    "    stop(\"sample_info.csv contains empty column names\", call. = FALSE)",
    "  }",
    "",
    "  sample_col <- find_column_name(",
    "    sample_info_df,",
    "    c(\"sample\", \"sample_name\", \"sample_id\", \"file\", \"file_name\", \"filename\"),",
    "    \"sample identifier\"",
    "  )",
    "  group_col <- find_column_name(",
    "    sample_info_df,",
    "    c(\"sample_group\", \"group\", \"class\", \"sample_class\"),",
    "    \"sample grouping\"",
    "  )",
    "",
    "  sample_ids <- trimws(file_stem(sample_info_df[[sample_col]]))",
    "  if (anyNA(sample_ids) || any(!nzchar(sample_ids))) {",
    "    stop(\"sample_info.csv contains empty sample identifiers in column \", sample_col, call. = FALSE)",
    "  }",
    "  if (anyDuplicated(sample_ids)) {",
    "    duplicates <- unique(sample_ids[duplicated(sample_ids)])",
    "    stop(",
    "      \"Duplicate sample identifiers in sample_info.csv: \",",
    "      paste(duplicates, collapse = \", \"),",
    "      call. = FALSE",
    "    )",
    "  }",
    "",
    "  group_values <- trimws(as.character(sample_info_df[[group_col]]))",
    "  if (anyNA(group_values) || any(!nzchar(group_values))) {",
    "    stop(\"sample_info.csv contains empty grouping values in column \", group_col, call. = FALSE)",
    "  }",
    "",
    "  list(",
    "    sample_ids = sample_ids,",
    "    group_values = group_values,",
    "    sample_col = sample_col,",
    "    group_col = group_col,",
    "    data = sample_info_df",
    "  )",
    "}",
    "",
    "match_files_to_sample_info <- function(files, sample_ids, polarity) {",
    "  file_ids <- file_stem(files)",
    "  matches <- match(file_ids, sample_ids)",
    "  missing <- is.na(matches)",
    "  if (any(missing)) {",
    "    base_ids <- remove_polarity_suffix(file_ids, polarity)",
    "    matches[missing] <- match(base_ids[missing], sample_ids)",
    "  }",
    "  matches",
    "}",
    "",
    "filter_files_by_sample_info <- function(files, sample_info, polarity) {",
    "  if (is.null(sample_info) || !nzchar(sample_info)) {",
    "    return(files)",
    "  }",
    "",
    "  info <- read_sample_info(sample_info)",
    "  matches <- match_files_to_sample_info(files, info$sample_ids, polarity)",
    "  keep <- !is.na(matches)",
    "  if (!any(keep)) {",
    "    stop(",
    "      \"None of the input mzML files matched sample_info.csv sample identifiers: \",",
    "      paste(info$sample_ids, collapse = \", \"),",
    "      call. = FALSE",
    "    )",
    "  }",
    "",
    "  matched_sample_ids <- info$sample_ids[unique(matches[keep])]",
    "  missing_sample_ids <- setdiff(info$sample_ids, matched_sample_ids)",
    "  if (length(missing_sample_ids)) {",
    "    stop(",
    "      \"Input directory is missing mzML files listed in sample_info.csv: \",",
    "      paste(missing_sample_ids, collapse = \", \"),",
    "      call. = FALSE",
    "    )",
    "  }",
    "",
    "  selected_files <- files[keep]",
    "  if (length(selected_files) < length(files)) {",
    "    message(",
    "      \"Selected \", length(selected_files), \" of \", length(files),",
    "      \" input file(s) listed in sample_info.csv.\"",
    "    )",
    "  }",
    "",
    "  selected_files",
    "}",
    "",
    "load_sample_groups <- function(sample_info, polarity_files, polarity) {",
    "  if (is.null(sample_info) || !nzchar(sample_info)) {",
    "    return(rep(1L, length(polarity_files)))",
    "  }",
    "",
    "  info <- read_sample_info(sample_info)",
    "  matches <- match_files_to_sample_info(polarity_files, info$sample_ids, polarity)",
    "",
    "  if (anyNA(matches)) {",
    "    missing_samples <- unique(remove_polarity_suffix(file_stem(polarity_files)[is.na(matches)], polarity))",
    "    stop(",
    "      \"sample_info.csv is missing rows for: \",",
    "      paste(missing_samples, collapse = \", \"),",
    "      call. = FALSE",
    "    )",
    "  }",
    "",
    "  matched_groups <- info$group_values[matches]",
    "  as.integer(factor(matched_groups, levels = unique(matched_groups)))",
    "}",
    "",
    "make_unique_column_names <- function(names) {",
    "  names <- trimws(as.character(names))",
    "  names[!nzchar(names)] <- \"sample_info_column\"",
    "  make.unique(names, sep = \"_\")",
    "}",
    "",
    "load_sample_metadata <- function(sample_info, polarity_files, polarity) {",
    "  if (is.null(sample_info) || !nzchar(sample_info)) {",
    "    return(NULL)",
    "  }",
    "",
    "  info <- read_sample_info(sample_info)",
    "  matches <- match_files_to_sample_info(polarity_files, info$sample_ids, polarity)",
    "",
    "  if (anyNA(matches)) {",
    "    missing_samples <- unique(remove_polarity_suffix(file_stem(polarity_files)[is.na(matches)], polarity))",
    "    stop(",
    "      \"sample_info.csv is missing rows for: \",",
    "      paste(missing_samples, collapse = \", \"),",
    "      call. = FALSE",
    "    )",
    "  }",
    "",
    "  metadata <- data.frame(",
    "    xcms_sample_id = info$sample_ids[matches],",
    "    xcms_sample_group = info$group_values[matches],",
    "    xcms_sample_group_id = as.integer(factor(info$group_values[matches], levels = unique(info$group_values[matches]))),",
    "    xcms_input_file = basename(polarity_files),",
    "    stringsAsFactors = FALSE,",
    "    check.names = FALSE",
    "  )",
    "  metadata <- cbind(metadata, info$data[matches, , drop = FALSE])",
    "  colnames(metadata) <- make_unique_column_names(colnames(metadata))",
    "  rownames(metadata) <- basename(polarity_files)",
    "  attr(metadata, \"sample_info\") <- info$data",
    "  attr(metadata, \"sample_info_sample_col\") <- info$sample_col",
    "  attr(metadata, \"sample_info_group_col\") <- info$group_col",
    "  metadata",
    "}",
    "",
    "deduplicate_metadata_column_names <- function(metadata_cols, existing_cols) {",
    "  updated_cols <- metadata_cols",
    "  conflicts <- updated_cols %in% existing_cols",
    "  updated_cols[conflicts] <- paste0(\"sample_info_\", updated_cols[conflicts])",
    "",
    "  for (i in seq_along(updated_cols)) {",
    "    while (updated_cols[[i]] %in% c(existing_cols, updated_cols[seq_len(i - 1L)])) {",
    "      updated_cols[[i]] <- paste0(updated_cols[[i]], \"_1\")",
    "    }",
    "  }",
    "",
    "  updated_cols",
    "}",
    "",
    "attach_sample_metadata <- function(xdata, sample_metadata) {",
    "  if (is.null(sample_metadata)) {",
    "    return(xdata)",
    "  }",
    "",
    "  existing <- pData(phenoData(xdata))",
    "  if (nrow(existing) != nrow(sample_metadata)) {",
    "    stop(",
    "      \"Internal error: sample metadata row count does not match xcms sample count\",",
    "      call. = FALSE",
    "    )",
    "  }",
    "",
    "  metadata_to_attach <- sample_metadata",
    "  colnames(metadata_to_attach) <- deduplicate_metadata_column_names(",
    "    colnames(metadata_to_attach),",
    "    colnames(existing)",
    "  )",
    "",
    "  pData(phenoData(xdata)) <- cbind(existing, metadata_to_attach)",
    "  attr(xdata, \"sample_info\") <- list(",
    "    data = attr(sample_metadata, \"sample_info\", exact = TRUE),",
    "    matched_data = sample_metadata,",
    "    sample_col = attr(sample_metadata, \"sample_info_sample_col\", exact = TRUE),",
    "    group_col = attr(sample_metadata, \"sample_info_group_col\", exact = TRUE)",
    "  )",
    "  xdata",
    "}",
    "",
    "split_polarity_files <- function(files, polarity, out_dir) {",
    "  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)",
    "  out_files <- character()",
    "  skipped_files <- character()",
    "",
    "  for (i in seq_along(files)) {",
    "    message(\"  Splitting \", basename(files[[i]]), \" -> \", polarity)",
    "    ms_data <- readMSData(files = files[[i]], mode = \"onDisk\", msLevel. = 1L)",
    "    filtered_ms_data <- try_filter_polarity_scans(ms_data, polarity)",
    "",
    "    if (is.null(filtered_ms_data)) {",
    "      skipped_files <- c(",
    "        skipped_files,",
    "        paste0(basename(files[[i]]), \" [codes: \", observed_polarity_codes(ms_data), \"]\")",
    "      )",
    "      next",
    "    }",
    "",
    "    out_file <- file.path(out_dir, paste0(file_stem(files[[i]]), \"_\", polarity, \".mzML\"))",
    "    writeMSData(filtered_ms_data, file = out_file)",
    "    out_files[[length(out_files) + 1L]] <- out_file",
    "  }",
    "",
    "  if (length(skipped_files)) {",
    "    message(",
    "      \"  Skipped \", length(skipped_files), \" file(s) without \", polarity,",
    "      \" scans: \", paste(skipped_files, collapse = \"; \")",
    "    )",
    "  }",
    "",
    "  out_files",
    "}",
    "",
    "make_parallel_param <- function(cpus) {",
    "  cpus <- as.integer(max(1L, cpus))",
    "  if (cpus <= 1L) {",
    "    return(SerialParam(progressbar = FALSE))",
    "  }",
    "",
    "  if (.Platform$OS.type == \"windows\") {",
    "    return(SnowParam(workers = cpus, type = \"SOCK\", progressbar = FALSE))",
    "  }",
    "",
    "  MulticoreParam(workers = cpus, progressbar = FALSE)",
    "}",
    "",
    "process_dataset <- function(input_dir, outdir, max_files = 0L, sample_info = NULL, cpus = 1L) {",
    "  raw_files <- list_mzml_files(input_dir, max_files = 0L)",
    "  raw_files <- filter_files_by_sample_info(raw_files, sample_info, TARGET_POLARITY)",
    "  if (max_files > 0L) {",
    "    raw_files <- head(raw_files, max_files)",
    "  }",
    "  temp_root <- file.path(tempdir(), paste0(\"xcms-process-\", format(Sys.time(), \"%Y%m%d%H%M%S\")))",
    "  dir.create(temp_root, recursive = TRUE, showWarnings = FALSE)",
    "  on.exit(unlink(temp_root, recursive = TRUE, force = TRUE), add = TRUE)",
    "",
    "  polarity_files <- split_polarity_files(raw_files, TARGET_POLARITY, temp_root)",
    "  if (!length(polarity_files)) {",
    "    stop(",
    "      \"No files contained \", TARGET_POLARITY,",
    "      \" scans. Input files had other polarity codes.\",",
    "      call. = FALSE",
    "    )",
    "  }",
    "",
    "  dir.create(outdir, recursive = TRUE, showWarnings = FALSE)",
    "  sample_groups <- load_sample_groups(sample_info, polarity_files, TARGET_POLARITY)",
    "  sample_metadata <- load_sample_metadata(sample_info, polarity_files, TARGET_POLARITY)",
    "  xcms_parallel <- make_parallel_param(cpus)",
    "  register(xcms_parallel, default = TRUE)",
    "  message(\"Using \", cpus, \" CPU core(s) for XCMS processing.\")",
    "",
    "  xdata <- readMSData(files = polarity_files, mode = \"onDisk\", msLevel. = 1L)",
    "  xdata <- findChromPeaks(",
    "    xdata,",
    "    param = CentWaveParam(",
    "      ppm = PEAK_PPM,",
    "      peakwidth = PEAKWIDTH,",
    "      snthresh = PEAK_SNTHRESH,",
    "      prefilter = c(3L, 1000L),",
    "      mzCenterFun = \"wMean\",",
    "      integrate = 1L,",
    "      mzdiff = -0.001,",
    "      fitgauss = FALSE,",
    "      noise = 0",
    "    ),",
    "    BPPARAM = xcms_parallel",
    "  )",
    "",
    "  if (length(polarity_files) > 1L) {",
    "    xdata <- adjustRtime(",
    "      xdata,",
    "      param = ObiwarpParam(",
    "        binSize = OBIWARP_BINSIZE,",
    "        response = OBIWARP_RESPONSE,",
    "        gapInit = OBIWARP_GAPINIT,",
    "        gapExtend = OBIWARP_GAPEXTEND,",
    "        factorDiag = 2,",
    "        factorGap = 1,",
    "        localAlignment = FALSE",
    "      )",
    "    )",
    "  } else {",
    "    message(\"Only one file present; skipping retention-time alignment.\")",
    "  }",
    "",
    "  xdata <- groupChromPeaks(",
    "    xdata,",
    "    param = PeakDensityParam(",
    "      sampleGroups = sample_groups,",
    "      bw = GROUPING_BW,",
    "      minFraction = GROUPING_MINFRACTION,",
    "      minSamples = 1L,",
    "      binSize = GROUPING_BINSIZE",
    "    )",
    "  )",
    "",
    "  xdata <- attach_sample_metadata(xdata, sample_metadata)",
    "  utils::write.csv(featureValues(xdata, value = \"into\"), file = file.path(outdir, \"feature_values_into.csv\"))",
    "  utils::write.csv(serialise_list_columns(featureDefinitions(xdata)), file = file.path(outdir, \"feature_definitions.csv\"), row.names = FALSE)",
    "  utils::write.csv(chromPeaks(xdata), file = file.path(outdir, \"chrom_peaks.csv\"))",
    "  saveRDS(xdata, file = file.path(outdir, \"xcms_result.rds\"))",
    "",
    "  message(\"Wrote outputs to \", normalizePath(outdir, winslash = \"/\", mustWork = FALSE))",
    "}",
    "",
    "main <- function() {",
    "  opts <- parse_args(commandArgs(trailingOnly = TRUE))",
    "  process_dataset(opts$input_dir, opts$outdir, max_files = opts$max_files, sample_info = opts$sample_info, cpus = opts$cpus)",
    "}",
    "",
    "main()"
  )

  paste(lines, collapse = "\n")
}

main <- function() {
  opts <- parse_args(commandArgs(trailingOnly = TRUE))
  params <- load_best_parameters(
    opts$best,
    opts$row,
    dataset = opts$dataset,
    polarity = opts$polarity
  )

  required_cols <- c(
    "polarity",
    "peak_ppm",
    "peakwidth_min",
    "peakwidth_max",
    "peak_snthresh",
    "obiwarp_binSize",
    "obiwarp_response",
    "obiwarp_gapInit",
    "obiwarp_gapExtend",
    "grouping_bw",
    "grouping_minFraction",
    "grouping_binSize"
  )
  require_columns(params, required_cols, opts$best)

  script_text <- build_script_text(params, opts$best)
  writeLines(script_text, con = opts$output)
  message("Wrote processing script to ", normalizePath(opts$output, winslash = "/", mustWork = FALSE))
}

main()
