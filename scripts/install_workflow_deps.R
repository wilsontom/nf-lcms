#!/usr/bin/env Rscript

usage <- function() {
  cat(
    paste(
      "Usage:",
      "  Rscript scripts/install_workflow_deps.R [--repos=https://cloud.r-project.org]",
      "                                         [--with-lamp]",
      "                                         [--lamp-install-cmd='...']",
      "",
      "Installs the core R dependencies required by this workflow.",
      "The optional LAMP stage is not installed automatically unless a custom",
      "--lamp-install-cmd command is supplied.",
      sep = "\n"
    )
  )
}

parse_args <- function(args) {
  opts <- list(
    repos = "https://cloud.r-project.org",
    with_lamp = FALSE,
    lamp_install_cmd = ""
  )

  for (arg in args) {
    if (identical(arg, "--help") || identical(arg, "-h")) {
      usage()
      quit(save = "no", status = 0L)
    } else if (startsWith(arg, "--repos=")) {
      opts$repos <- sub("^--repos=", "", arg)
    } else if (identical(arg, "--with-lamp")) {
      opts$with_lamp <- TRUE
    } else if (startsWith(arg, "--lamp-install-cmd=")) {
      opts$lamp_install_cmd <- sub("^--lamp-install-cmd=", "", arg)
    } else {
      stop("Unknown argument: ", arg, call. = FALSE)
    }
  }

  opts
}

install_cran_if_missing <- function(package, repos) {
  if (!requireNamespace(package, quietly = TRUE)) {
    install.packages(package, repos = repos)
  }
}

main <- function() {
  opts <- parse_args(commandArgs(trailingOnly = TRUE))

  install_cran_if_missing("BiocManager", opts$repos)
  install_cran_if_missing("renv", opts$repos)

  bioc_pkgs <- c("MSnbase", "xcms", "BiocParallel")
  BiocManager::install(bioc_pkgs, ask = FALSE, update = FALSE)

  if (opts$with_lamp) {
    if (!nzchar(opts$lamp_install_cmd)) {
      stop(
        "LAMP installation was requested but no --lamp-install-cmd was supplied. ",
        "Provide a site-specific installation command or use a separate LAMP image.",
        call. = FALSE
      )
    }

    status <- system(opts$lamp_install_cmd)
    if (!identical(status, 0L)) {
      stop("LAMP installation command failed with exit status ", status, call. = FALSE)
    }
  }

  message("Installed workflow R dependencies: ", paste(bioc_pkgs, collapse = ", "), ", renv")
}

main()
