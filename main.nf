nextflow.enable.dsl = 2

include { OPTIMISE_LCMS } from './subworkflows/optimise_lcms'
include { PROCESS_LCMS } from './subworkflows/process_lcms'

def normaliseCsvList(value) {
    if (value == null) {
        return []
    }

    if (value instanceof Collection) {
        return value.collect { it.toString().trim() }.findAll { it }
    }

    return value
        .toString()
        .split(',')
        .collect { it.trim() }
        .findAll { it }
}

def normaliseRequestedPolarity(value) {
    if (value == null) {
        error "No polarity supplied. Use --polarity pos or --polarity neg"
    }

    def requested = value.toString().trim().toLowerCase()
    if (!requested) {
        error "No polarity supplied. Use --polarity pos or --polarity neg"
    }

    def mapping = [
        pos: 'positive',
        neg: 'negative'
    ]

    if (!mapping.containsKey(requested)) {
        error "Unsupported polarity '${value}'. Use --polarity pos or --polarity neg"
    }

    mapping[requested]
}

def normaliseInteger(value, name, minimum) {
    def normalised = value?.toString()?.trim()
    if (!(normalised ==~ /[0-9]+/) || !normalised.isInteger() || normalised.toInteger() < minimum) {
        def requirement = minimum == 0 ? 'a non-negative integer' : 'a positive integer'
        error "${name} must be ${requirement}"
    }

    normalised.toInteger()
}

workflow {
    main:
    def inputTargets = normaliseCsvList(params.input)
    def selectedPolarity = normaliseRequestedPolarity(params.polarity)
    def sampleInfoFile = params.sample_info ? file(params.sample_info, checkIfExists: true) : null
    def writeScript = file("${projectDir}/scripts/write_xcms_processing_script.R", checkIfExists: true)
    def requestedCpus = normaliseInteger(params.cpus, '--cpus', 1)
    def maxFiles = normaliseInteger(params.max_files, '--max_files', 0)
    def sourcePaths = inputTargets ?: params.input_pattern

    datasets = Channel.fromPath(sourcePaths, type: 'dir', checkIfExists: true)
        .toList()
        .flatMap { dirs ->
            if (!dirs) {
                error "No input directories found. Set --input or adjust --input_pattern."
            }

            def byName = dirs.groupBy { it.getFileName().toString() }
            def duplicates = byName.findAll { name, paths -> paths.size() > 1 }.keySet()
            if (duplicates) {
                error "Input directory basenames must be unique. Duplicates: ${duplicates.join(', ')}"
            }

            dirs.collect { dir -> tuple(dir.getFileName().toString(), selectedPolarity, dir) }
        }

    def bestParametersFile = params.best_parameters
        ? file(params.best_parameters, checkIfExists: true)
        : null
    log.info "Workflow inputs: input=${sourcePaths}; polarity=${selectedPolarity}; best_parameters=${bestParametersFile ?: 'optimise'}; cpus=${requestedCpus}"

    if (bestParametersFile) {
        best_parameters = datasets.map { dataset, polarity, dir ->
            tuple(dataset, polarity, bestParametersFile)
        }
        optimisation_reports = Channel.empty()
    } else {
        def optimiseScript = file("${projectDir}/scripts/optimise_xcms_params.R", checkIfExists: true)
        def optimisationMaxFiles = normaliseInteger(params.optimisation_max_files, '--optimisation_max_files', 0)
        optimisation = OPTIMISE_LCMS(datasets, optimiseScript, optimisationMaxFiles)
        best_parameters = optimisation.best_parameters
        optimisation_reports = optimisation.reports.flatMap { dataset, polarity, reports ->
            reports.collect { report ->
                def reportType = report.name.replaceFirst("^.*_${polarity}_", '')
                tuple(report, "${dataset}_${polarity}_${reportType}")
            }
        }
    }

    processing = PROCESS_LCMS(datasets, best_parameters, writeScript, maxFiles, sampleInfoFile, requestedCpus)

    publish:
    optimisation = optimisation_reports
    processing_scripts = processing.scripts
    processed = processing.processed
}

output {
    optimisation {
        path { entry -> entry[0] >> "01-optimisation/${entry[1]}" }
    }

    processing_scripts {
        path '02-processed'
    }

    processed {
        path '02-processed'
    }
}
