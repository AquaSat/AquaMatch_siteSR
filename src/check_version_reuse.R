#' @title Check for reuse of published version labels
#'
#' @description
#' Run before `tar_make()` (see `run_targets.Rmd`). For each {targets} group
#' that the general configuration will run, checks whether the version label
#' it writes files under is already published, i.e. appears in the Drive id
#' files saved in this repository (in the file name or in the names of the
#' files listed in it):
#'
#' - `compile_locations`: `collated_site_version`, in the id files in
#'   `a_compile_sites/out/`
#' - `run_pekel` or `run_GEE`: `run_date` in the GEE configuration file, in the
#'   id files in `b_determine_RS_visibility/out/` and `c_siteSR_stack/out/`
#' - `run_QA`: `qa_version`, in the id files in `e_export_files/out/` and
#'   `d_qa_stack/out/` (where id files for v2026-10-29 and earlier were saved)
#'
#' If any label is reused, the labels are listed and, in an interactive
#' session, you are asked whether to continue. The check uses the
#' configuration settings, not which targets are out of date, so it asks even
#' if the targets that would write the files are up to date.
#'
#' @param targets_script file path of the {targets} script, from which the
#' general configuration name (`general_config`) is read. Defaults to
#' "_targets.R".
#' @param gee_config file path of the GEE configuration file. Defaults to
#' "gee_config.yml".
#'
#' @returns TRUE (invisibly) if no published version label is reused or you
#' choose to continue, otherwise FALSE (invisibly).
#'
#'
check_version_reuse <- function(targets_script = "_targets.R",
                                gee_config = "gee_config.yml") {

  # get the general configuration name set in the targets script
  line <- grep("^\\s*general_config\\s*<-", readLines(targets_script),
               value = TRUE)
  if (length(line) != 1) {
    stop("Could not find `general_config` in ", targets_script, call. = FALSE)
  }
  general_config <- sub("^\\s*general_config\\s*<-\\s*[\"']([^\"']+)[\"'].*$",
                        "\\1", line)
  cfg <- config::get(config = general_config)

  # helper: Drive id files in the folders that mention a version label
  id_files_with <- function(folders, label) {
    files <- unlist(lapply(folders, function(folder) {
      list.files(folder, pattern = "_ids?(_v[0-9-]+)?\\.csv$", full.names = TRUE)
    }))
    files[vapply(files, function(f) {
      grepl(label, basename(f), fixed = TRUE) ||
        any(grepl(label, readLines(f, warn = FALSE), fixed = TRUE))
    }, logical(1))]
  }

  reused <- character(0)

  if (isTRUE(cfg$compile_locations)) {
    files <- id_files_with("a_compile_sites/out", cfg$collated_site_version)
    if (length(files) > 0) {
      reused <- c(reused, paste0("collated_site_version ",
                                 cfg$collated_site_version, " (",
                                 paste(files, collapse = ", "), ")"))
    }
  }

  if (isTRUE(cfg$run_pekel) || isTRUE(cfg$run_GEE)) {
    gee_yml <- unlist(yaml::read_yaml(gee_config))
    run_date <- gee_yml[grepl("run_date$", names(gee_yml))][[1]]
    files <- id_files_with(c("b_determine_RS_visibility/out",
                             "c_siteSR_stack/out"), run_date)
    if (length(files) > 0) {
      reused <- c(reused, paste0("GEE run_date ", run_date, " (",
                                 paste(files, collapse = ", "), ")"))
    }
  }

  if (isTRUE(cfg$run_QA)) {
    files <- id_files_with(c("e_export_files/out", "d_qa_stack/out"),
                           cfg$qa_version)
    if (length(files) > 0) {
      reused <- c(reused, paste0("qa_version ", cfg$qa_version, " (",
                                 paste(files, collapse = ", "), ")"))
    }
  }

  if (length(reused) == 0) {
    message("No published version labels are reused in the '", general_config,
            "' configuration.")
    return(invisible(TRUE))
  }

  consequence <- if (isTRUE(cfg$share_to_Drive)) {
    paste("share_to_Drive is TRUE, so the published files on Google Drive",
          "with these labels would be overwritten.")
  } else {
    paste("Your local files would have these published labels but may contain",
          "different data (and would replace any copies you downloaded).")
  }
  message("The '", general_config, "' configuration would write files under ",
          "version labels that are already published:\n",
          paste0("  - ", reused, collapse = "\n"), "\n", consequence, "\n",
          "If this is not intentional, change the version(s) in `config.yml` ",
          "or the GEE configuration file.")

  if (!interactive()) {
    message("Not continuing: this check needs an interactive R session to ",
            "confirm.")
    return(invisible(FALSE))
  }

  answer <- isTRUE(utils::askYesNo("Continue anyway?", default = FALSE))
  invisible(answer)

}
