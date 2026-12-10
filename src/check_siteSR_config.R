#' @title Check the general configuration settings
#'
#' @description
#' Stops with an informative message if the general configuration settings in
#' `config.yml` are missing, retired, or combined in a way that would produce
#' inconsistent data. This is run when the pipeline is defined (in
#' `_targets.R`), so problems are caught before any target runs.
#'
#' @param cfg list; the general configuration settings, from `config::get()`.
#'
#' @returns `cfg`, invisibly. Stops with an error if a check fails.
#'
#'
check_siteSR_config <- function(cfg) {

  # `update_and_share` was split into `run_QA` and `share_to_Drive`
  if (!is.null(cfg$update_and_share)) {
    stop("`update_and_share` is no longer used in `config.yml`. It was replaced ",
         "by two settings: `run_QA` (run the -d- QA steps locally) and ",
         "`share_to_Drive` (send the outputs of the groups that run to Google ",
         "Drive, admin updates only). See the comments in `config.yml`.",
         call. = FALSE)
  }

  # all on/off settings must be TRUE or FALSE
  switches <- c("compile_locations", "run_pekel", "run_GEE", "run_QA",
                "share_to_Drive")
  is_set <- vapply(switches,
                   function(s) isTRUE(cfg[[s]]) || isFALSE(cfg[[s]]),
                   logical(1))
  if (any(!is_set)) {
    stop("These settings in `config.yml` must be TRUE or FALSE: ",
         paste0("`", switches[!is_set], "`", collapse = ", "),
         call. = FALSE)
  }

  # version labels must be dates
  versions <- c("collated_site_version", "pekel_gee_version", "qa_version")
  is_date <- vapply(versions,
                    function(v) is.character(cfg[[v]]) && length(cfg[[v]]) == 1 &&
                      grepl("^\\d{4}-\\d{2}-\\d{2}$", cfg[[v]]),
                    logical(1))
  if (any(!is_date)) {
    stop("These settings in `config.yml` must be dates formatted YYYY-MM-DD: ",
         paste0("`", versions[!is_date], "`", collapse = ", "),
         ". If `run_QA` is TRUE, `qa_version` is the label of the QA'd files ",
         "you are creating; set it to a new date (e.g. today's date).",
         call. = FALSE)
  }

  # upstream decisions can not be paired with pre-existing downstream data
  if (cfg$compile_locations && !cfg$run_pekel) {
    stop("To re-compile locations, `run_pekel` must be TRUE in `config.yml` ",
         "(new locations must be checked for remote sensing visibility).",
         call. = FALSE)
  }
  if (cfg$compile_locations && !cfg$run_GEE) {
    stop("To re-compile locations, `run_GEE` must be TRUE in `config.yml` ",
         "(the Landsat data must be acquired for the new locations).",
         call. = FALSE)
  }
  if (cfg$run_pekel && !cfg$run_GEE) {
    stop("To re-run the Pekel visibility step, `run_GEE` must be TRUE in ",
         "`config.yml` (the Landsat data must be acquired for the new set of ",
         "visible sites).",
         call. = FALSE)
  }

  # new Landsat data must be QA'd locally, otherwise the published QA'd data
  # (which do not match the new Landsat data) would be downloaded
  if (cfg$run_GEE && !cfg$run_QA) {
    stop("To re-run GEE for siteSR, `run_QA` must be TRUE in `config.yml`, so ",
         "the new Landsat data are QA'd (otherwise the published QA'd data, ",
         "which do not match the new Landsat data, would be downloaded).",
         call. = FALSE)
  }

  # published files must exist for the versions that are downloaded
  # targets that are downloaded from Drive (rather than made) in this
  # configuration: each is listed in a Drive id file labeled with the version
  # of the group that made it
  downloads <- list(
    list(use = !cfg$compile_locations, target = "a_all_site_locations",
         id_file = "a_compile_sites/out/all_site_locations_drive_id",
         setting = "collated_site_version"),
    list(use = !cfg$compile_locations, target = "a_sites_with_NHD_info",
         id_file = "a_compile_sites/out/sites_with_NHD_drive_id",
         setting = "collated_site_version"),
    # the NHD manifest is used by the site-grouping examples (-c-)
    list(use = !cfg$compile_locations && cfg$run_GEE, target = "a_HUC4_manifest",
         id_file = "a_compile_sites/out/HUC4_manifest_drive_id",
         setting = "collated_site_version"),
    list(use = !cfg$run_pekel, target = "b_visible_sites",
         id_file = "b_determine_RS_visibility/out/visible_site_id",
         setting = "pekel_gee_version"),
    # with a new GEE run, the GEE settings come from gee_config.yml
    list(use = !cfg$run_pekel && !cfg$run_GEE, target = "b_yml",
         id_file = "b_determine_RS_visibility/out/gee_yml_id",
         setting = "pekel_gee_version"),
    list(use = !cfg$run_GEE, target = "c_site_crosswalk",
         id_file = "c_siteSR_stack/out/site_crosswalk_drive_id",
         setting = "pekel_gee_version")
  )
  for (d in downloads) {
    if (!d$use) next
    version <- cfg[[d$setting]]
    id_file <- paste0(d$id_file, "_v", version, ".csv")
    target_name <- paste0(d$target, "_v", version, ".rds")
    if (!file.exists(id_file) || !target_name %in% read.csv(id_file)$name) {
      stop("In this configuration, ", d$target, " is downloaded from Drive ",
           "for `", d$setting, "` (", version, "), but ",
           if (file.exists(id_file)) {
             paste0(target_name, " is not listed in ", id_file)
           } else {
             paste0("there is no Drive id file for that version (", id_file, ")")
           },
           ". Check `", d$setting, "` in `config.yml`; these files are saved ",
           "to Drive when the group that makes them is run with ",
           "`share_to_Drive: TRUE`.",
           call. = FALSE)
    }
  }
  if (!cfg$run_GEE && cfg$run_QA) {
    id_file <- paste0("c_siteSR_stack/out/raw_collated_files_drive_ids_v",
                      cfg$pekel_gee_version, ".csv")
    if (!file.exists(id_file)) {
      stop("With `run_GEE: FALSE` and `run_QA: TRUE`, the collated files for ",
           "`pekel_gee_version` (", cfg$pekel_gee_version, ") are downloaded ",
           "from Drive, but there is no Drive id file for that version (",
           id_file, "). Check `pekel_gee_version` in `config.yml`.",
           call. = FALSE)
    }
  }
  if (!cfg$run_QA) {
    id_file <- paste0("d_qa_stack/out/siteSR_Landsat_QA_feather_files_drive_ids_v",
                      cfg$qa_version, ".csv")
    if (!file.exists(id_file)) {
      stop("With `run_QA: FALSE`, the published siteSR files for `qa_version` (",
           cfg$qa_version, ") are downloaded from Drive, but there is no Drive ",
           "id file for that version (", id_file, "). Check `qa_version` in ",
           "`config.yml`.",
           call. = FALSE)
    }
  }

  # with every setting FALSE, the pipeline only downloads published files,
  # which AquaMatchr provides
  if (!any(vapply(switches, function(s) cfg[[s]], logical(1)))) {
    message("All on/off settings in `config.yml` are FALSE: this pipeline ",
            "will only download the published siteSR files for `qa_version` (",
            cfg$qa_version, "). The AquaMatchr package ",
            "(https://github.com/AquaSat/AquaMatchr) provides these files.")
  }

  invisible(cfg)

}
