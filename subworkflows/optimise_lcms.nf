process OPTIMISE_XCMS {
    label 'xcms_optimisation'
    tag "${dataset}:${polarity}"

    input:
    tuple val(dataset), val(polarity), path(dataset_dir)
    path optimise_script
    val max_files

    output:
    tuple val(dataset), val(polarity), path('best_parameters_all_datasets.csv'), emit: best_parameters
    tuple val(dataset), val(polarity), path('*.csv', arity: '1..*'), emit: reports

    script:
    """
    Rscript "${optimise_script}" \
      --outdir="." \
      --polarities="${polarity}" \
      --max-files=${max_files} \
      --workers=${task.cpus} \
      "${dataset_dir}"
    """
}

workflow OPTIMISE_LCMS {
    take:
    datasets
    optimise_script
    max_files

    main:
    optimisation = OPTIMISE_XCMS(datasets, optimise_script, max_files)

    emit:
    best_parameters = optimisation.best_parameters
    reports = optimisation.reports
}
