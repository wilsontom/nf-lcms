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
    cpus { requested_cpus }

    input:
    tuple val(dataset), val(polarity), path(process_script), path(dataset_dir), val(max_files)
    val requested_cpus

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
    cpus { requested_cpus }

    input:
    tuple val(dataset), val(polarity), path(process_script), path(dataset_dir), val(max_files), path(sample_info)
    val requested_cpus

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

workflow PROCESS_LCMS {
    take:
    datasets
    best_parameters
    write_script
    max_files
    sample_info
    requested_cpus

    main:
    generated = GENERATE_PROCESSING_SCRIPT(best_parameters, write_script)

    processing_inputs = generated.scripts
        .join(datasets, by: [0, 1], failOnDuplicate: true, failOnMismatch: true)
        .map { dataset, polarity, process_script, dataset_dir ->
            tuple(dataset, polarity, process_script, dataset_dir, max_files)
        }

    if (sample_info) {
        with_sample_info = processing_inputs.map { dataset, polarity, process_script, dataset_dir, limit ->
            tuple(dataset, polarity, process_script, dataset_dir, limit, sample_info)
        }
        results = RUN_XCMS_PROCESSING_WITH_SAMPLE_INFO(with_sample_info, requested_cpus)
    } else {
        results = RUN_XCMS_PROCESSING(processing_inputs, requested_cpus)
    }

    emit:
    scripts = generated.scripts
    processed = results.processed_files
}
