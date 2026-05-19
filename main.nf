nextflow.enable.dsl = 2

params.input = null
params.input_pattern = '*-mzml'
params.polarity = null
params.max_files = 0
params.sample_info = null

params.output = null

params.lamp_enabled = false
params.lamp_ref_path = ''
params.lamp_add_path = ''
params.lamp_ppm = 5.0
params.lamp_thres_rt = 1.0
params.lamp_thres_corr = 0.5
params.lamp_thres_pval = 0.05
params.lamp_method = 'pearson'
params.lamp_positive = true

def lampIonMode(polarity) {
    if (polarity == 'positive') {
        return 'pos'
    }

    if (polarity == 'negative') {
        return 'neg'
    }

    error "Unsupported polarity for LAMP ion-mode mapping: ${polarity}"
}

def asLogical(value) {
    if (value == null) {
        return false
    }

    if (value instanceof Boolean) {
        return value
    }

    def text = value.toString().trim().toLowerCase()
    text in ['true', '1', 'yes', 'y']
}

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

process OPTIMISE_XCMS {
    label 'xcms_heavy'
    tag "${dataset}:${polarity}"

    input:
    tuple val(dataset), path(dataset_dir), val(polarity), val(max_files)
    path optimise_script

    output:
    tuple val(dataset), path("optimisation_${dataset}/${dataset}/*/best_parameters.csv"), emit: best_params
    path("optimisation_${dataset}"), emit: optimisation_dirs

    script:
    """
    Rscript "${optimise_script}" \
      --outdir="optimisation_${dataset}" \
      --polarities="${polarity}" \
      --max-files=${max_files} \
      --workers=${task.cpus} \
      "${dataset_dir}"
    """
}

process GENERATE_PROCESSING_SCRIPT {
    label 'small_task'
    tag "${dataset}:${polarity}"

    input:
    tuple val(dataset), val(polarity), path(best_csv)
    path write_script

    output:
    tuple val(dataset), val(polarity), path("${dataset}_${polarity}_process_xcms.R"), emit: scripts

    script:
    """
    Rscript "${write_script}" \
      --best="${best_csv}" \
      --output="${dataset}_${polarity}_process_xcms.R"
    """
}

process RUN_XCMS_PROCESSING {
    label 'xcms_heavy'
    tag "${dataset}:${polarity}"

    input:
    tuple val(dataset), val(polarity), path(process_script), path(dataset_dir), val(max_files)

    output:
    tuple val(dataset), val(polarity), path("processed_${dataset}_${polarity}"), emit: processed_dirs

    script:
    """
    Rscript "${process_script}" \
      --outdir="processed_${dataset}_${polarity}" \
      --max-files=${max_files} \
      "${dataset_dir}"
    """
}

process RUN_XCMS_PROCESSING_WITH_SAMPLE_INFO {
    label 'xcms_heavy'
    tag "${dataset}:${polarity}"

    input:
    tuple val(dataset), val(polarity), path(process_script), path(dataset_dir), val(max_files), path(sample_info)

    output:
    tuple val(dataset), val(polarity), path("processed_${dataset}_${polarity}"), emit: processed_dirs

    script:
    """
    Rscript "${process_script}" \
      --outdir="processed_${dataset}_${polarity}" \
      --max-files=${max_files} \
      --sample-info="${sample_info}" \
      "${dataset_dir}"
    """
}

process CONVERT_XCMS_TO_LAMP {
    label 'small_task'
    tag "${dataset}:${polarity}"

    input:
    tuple val(dataset), val(polarity), path(processed_dir)
    path convert_script

    output:
    tuple val(dataset), val(polarity), path("${dataset}_${polarity}_lamp_input.tsv"), emit: lamp_inputs

    script:
    """
    Rscript "${convert_script}" \
      --values="${processed_dir}/feature_values_into.csv" \
      --features="${processed_dir}/feature_definitions.csv" \
      --output="${dataset}_${polarity}_lamp_input.tsv" \
      --sep=tab
    """
}

process RUN_LAMP_ANNOTATION {
    label 'lamp_task'
    tag "${dataset}:${polarity}"

    input:
    tuple val(dataset), val(polarity), path(lamp_input), val(lamp_config)

    output:
    tuple val(dataset), val(polarity), path("lamp_${dataset}_${polarity}.db"), path("lamp_${dataset}_${polarity}_summary.tsv"), path("lamp_${dataset}_${polarity}_matches.tsv"), emit: lamp_results

    script:
    def ionMode = lampIonMode(polarity)
    def positiveFlag = lamp_config.positive ? '--positive' : ''
    def refArg = lamp_config.ref_path ? "--ref-path \"${lamp_config.ref_path}\"" : '--ref-path ""'
    def addArg = lamp_config.add_path ? "--add-path \"${lamp_config.add_path}\"" : '--add-path ""'
    """
    lamp cli \
      --input-data "${lamp_input}" \
      --input-sep "tab" \
      --col-idx "1,2,3,4" \
      ${refArg} \
      --ref-sep "tab" \
      ${addArg} \
      --add-sep "tab" \
      --ion-mode "${ionMode}" \
      --cal-mass \
      --thres-rt "${lamp_config.thres_rt}" \
      --thres-corr "${lamp_config.thres_corr}" \
      --thres-pval "${lamp_config.thres_pval}" \
      --method "${lamp_config.method}" \
      ${positiveFlag} \
      --ppm "${lamp_config.ppm}" \
      --save-db \
      --save-mr \
      --db-out "lamp_${dataset}_${polarity}.db" \
      --sr-out "lamp_${dataset}_${polarity}_summary.tsv" \
      --sr-sep "tab" \
      --mr-out "lamp_${dataset}_${polarity}_matches.tsv" \
      --mr-sep "tab"
    """
}

workflow {
    main:
    def inputTargets = normaliseCsvList(params.input)
    def sampleInfoFile = params.sample_info ? file(params.sample_info, checkIfExists: true) : null
    def selectedPolarity = normaliseRequestedPolarity(params.polarity)
    def maxFiles = params.max_files
    def lampEnabled = asLogical(params.lamp_enabled)
    def lampConfig = [
        ref_path: params.lamp_ref_path,
        add_path: params.lamp_add_path,
        ppm: params.lamp_ppm,
        thres_rt: params.lamp_thres_rt,
        thres_corr: params.lamp_thres_corr,
        thres_pval: params.lamp_thres_pval,
        method: params.lamp_method,
        positive: asLogical(params.lamp_positive)
    ]
    def optimiseScript = file("${projectDir}/scripts/optimise_xcms_params.R", checkIfExists: true)
    def writeScript = file("${projectDir}/scripts/write_xcms_processing_script.R", checkIfExists: true)
    def convertScript = file("${projectDir}/scripts/convert_xcms_to_lamp.R", checkIfExists: true)

    def datasetSource = inputTargets
        ? Channel.fromPath(inputTargets, type: 'dir', checkIfExists: true)
        : Channel.fromPath(params.input_pattern, type: 'dir', checkIfExists: true)

    def inputSummary = inputTargets ? inputTargets.join(', ') : params.input_pattern.toString()
    log.info "Workflow inputs: input=${inputSummary}; polarity=${selectedPolarity}"

    datasetSource
        .ifEmpty { error "No input directories found. Set --input or adjust --input_pattern." }
        .map { dir -> tuple(dir.getFileName().toString(), dir) }
        .set { datasets_ch }

    optimise_inputs = datasets_ch
        .map { dataset, dataset_dir ->
            tuple(dataset, dataset_dir, selectedPolarity, maxFiles)
        }

    optimise_result = OPTIMISE_XCMS(optimise_inputs, optimiseScript)

    optimise_result.best_params
        .flatMap { dataset, best_csvs ->
            def files = best_csvs instanceof Collection ? best_csvs : [best_csvs]
            files.collect { best_csv ->
                tuple(dataset, best_csv.parent.getFileName().toString(), best_csv)
            }
        }
        .set { best_param_rows }

    generated_scripts = GENERATE_PROCESSING_SCRIPT(best_param_rows, writeScript)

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

    lamp_input_result = CONVERT_XCMS_TO_LAMP(processed_result.processed_dirs, convertScript)

    lamp_annotation_result = Channel.empty()
    if (lampEnabled) {
        lamp_annotation_inputs = lamp_input_result.lamp_inputs
            .map { dataset, polarity, lamp_input ->
                tuple(dataset, polarity, lamp_input, lampConfig)
            }
        lamp_annotation_result = RUN_LAMP_ANNOTATION(lamp_annotation_inputs).lamp_results
    }

    publish:
    optimisation = optimise_result.optimisation_dirs
    processing_scripts = generated_scripts.scripts
    processed = processed_result.processed_dirs
    lamp_input = lamp_input_result.lamp_inputs
    lamp_annotation = lamp_annotation_result
}

output {
    optimisation {
        path 'optimisation'
    }

    processing_scripts {
        path 'processing-scripts'
    }

    processed {
        path 'processed'
    }

    lamp_input {
        path 'lamp-input'
    }

    lamp_annotation {
        path 'lamp-annotation'
    }
}
