nextflow.enable.dsl = 2

params.input = null
params.input_pattern = "${projectDir}/testing/test-files"
params.best_parameters = "${projectDir}/testing/best_parameters_all_datasets.csv"
params.polarity = null
params.max_files = 0
params.cpus = 1
params.sample_info = null
params.jobid = null

params.output = null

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

def normalisePositiveInteger(value, name) {
    if (value == null) {
        error "${name} must be a positive integer"
    }

    def normalised = value.toString().trim()
    if (!(normalised ==~ /[0-9]+/)) {
        error "${name} must be a positive integer"
    }

    def parsed = normalised as int
    if (parsed < 1) {
        error "${name} must be a positive integer"
    }

    parsed
}

process GENERATE_PROCESSING_SCRIPT {
    label 'small_task'
    tag "${dataset}:${polarity}"
    cpus 1

    input:
    tuple val(dataset), val(polarity), path(best_csv)
    path write_script

    output:
    tuple val(dataset), val(polarity), path("${dataset}_${polarity}_process_xcms.R"), emit: scripts

    script:
    """
    Rscript "${write_script}" \
      --best="${best_csv}" \
      --dataset="${dataset}" \
      --polarity="${polarity}" \
      --output="${dataset}_${polarity}_process_xcms.R"
    """
}

process RUN_XCMS_PROCESSING {
    label 'xcms_heavy'
    tag "${dataset}:${polarity}"
    cpus { params.cpus as int }

    input:
    tuple val(dataset), val(polarity), path(process_script), path(dataset_dir), val(max_files)

    output:
    tuple val(dataset), val(polarity),
        path("${dataset}_${polarity}_feature_values_into.csv"),
        path("${dataset}_${polarity}_feature_definitions.csv"),
        path("${dataset}_${polarity}_chrom_peaks.csv"),
        path("${dataset}_${polarity}_xcms_result.rds"),
        emit: processed_files

    script:
    """
    Rscript "${process_script}" \
      --outdir="processed_${dataset}_${polarity}" \
      --max-files=${max_files} \
      --cpus=${task.cpus} \
      "${dataset_dir}"

    mv "processed_${dataset}_${polarity}/feature_values_into.csv" "${dataset}_${polarity}_feature_values_into.csv"
    mv "processed_${dataset}_${polarity}/feature_definitions.csv" "${dataset}_${polarity}_feature_definitions.csv"
    mv "processed_${dataset}_${polarity}/chrom_peaks.csv" "${dataset}_${polarity}_chrom_peaks.csv"
    mv "processed_${dataset}_${polarity}/xcms_result.rds" "${dataset}_${polarity}_xcms_result.rds"
    """
}

process RUN_XCMS_PROCESSING_WITH_SAMPLE_INFO {
    label 'xcms_heavy'
    tag "${dataset}:${polarity}"
    cpus { params.cpus as int }

    input:
    tuple val(dataset), val(polarity), path(process_script), path(dataset_dir), val(max_files), path(sample_info)

    output:
    tuple val(dataset), val(polarity),
        path("${dataset}_${polarity}_feature_values_into.csv"),
        path("${dataset}_${polarity}_feature_definitions.csv"),
        path("${dataset}_${polarity}_chrom_peaks.csv"),
        path("${dataset}_${polarity}_xcms_result.rds"),
        emit: processed_files

    script:
    """
    Rscript "${process_script}" \
      --outdir="processed_${dataset}_${polarity}" \
      --max-files=${max_files} \
      --sample-info="${sample_info}" \
      --cpus=${task.cpus} \
      "${dataset_dir}"

    mv "processed_${dataset}_${polarity}/feature_values_into.csv" "${dataset}_${polarity}_feature_values_into.csv"
    mv "processed_${dataset}_${polarity}/feature_definitions.csv" "${dataset}_${polarity}_feature_definitions.csv"
    mv "processed_${dataset}_${polarity}/chrom_peaks.csv" "${dataset}_${polarity}_chrom_peaks.csv"
    mv "processed_${dataset}_${polarity}/xcms_result.rds" "${dataset}_${polarity}_xcms_result.rds"
    """
}

workflow {
    main:
    def inputTargets = normaliseCsvList(params.input)
    def bestParametersFile = params.best_parameters
        ? file(params.best_parameters, checkIfExists: true)
        : null
    def sampleInfoFile = params.sample_info ? file(params.sample_info, checkIfExists: true) : null
    def selectedPolarity = normaliseRequestedPolarity(params.polarity)
    def maxFiles = params.max_files
    def requestedCpus = normalisePositiveInteger(params.cpus, '--cpus')
    def writeScript = file("${projectDir}/scripts/write_xcms_processing_script.R", checkIfExists: true)

    if (bestParametersFile == null) {
        error "No best parameter table supplied. Use --best_parameters /path/to/best_parameters_all_datasets.csv"
    }

    def datasetSource = inputTargets
        ? Channel.fromPath(inputTargets, type: 'dir', checkIfExists: true)
        : Channel.fromPath(params.input_pattern, type: 'dir', checkIfExists: true)

    def inputSummary = inputTargets ? inputTargets.join(', ') : params.input_pattern.toString()
    log.info "Workflow inputs: input=${inputSummary}; polarity=${selectedPolarity}; best_parameters=${bestParametersFile}; cpus=${requestedCpus}"

    datasetSource
        .ifEmpty { error "No input directories found. Set --input or adjust --input_pattern." }
        .map { dir -> tuple(dir.getFileName().toString(), dir) }
        .set { datasets_ch }

    processing_script_inputs = datasets_ch
        .map { dataset, dataset_dir ->
            tuple(dataset, selectedPolarity, bestParametersFile)
        }

    generated_scripts = GENERATE_PROCESSING_SCRIPT(processing_script_inputs, writeScript)

    generated_scripts.scripts
        .join(datasets_ch, by: 0)
        .map { dataset, polarity, process_script, dataset_dir ->
            tuple(dataset, polarity, process_script, dataset_dir, maxFiles)
        }
        .set { processing_inputs }

    if (sampleInfoFile) {
        processing_inputs
            .map { dataset, polarity, process_script, dataset_dir, process_max_files ->
                tuple(dataset, polarity, process_script, dataset_dir, process_max_files, sampleInfoFile)
            }
            .set { processing_inputs_with_sample_info }

        processed_result = RUN_XCMS_PROCESSING_WITH_SAMPLE_INFO(processing_inputs_with_sample_info)
    } else {
        processed_result = RUN_XCMS_PROCESSING(processing_inputs)
    }

    publish:
    processing_scripts = generated_scripts.scripts
    processed = processed_result.processed_files
}

output {
    processing_scripts {
        path '.'
    }

    processed {
        path '.'
    }
}
