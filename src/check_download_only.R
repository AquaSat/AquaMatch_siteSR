#' @title Check for a download-only configuration
#'
#' @description
#' Run before `tar_make()` (see `run_targets.Rmd`). If every on/off setting in
#' the general configuration is FALSE, the pipeline only downloads the
#' published siteSR files for `qa_version` (and the site lists and visible
#' sites it was made from). The AquaMatchr package provides the published 
#' siteSR files, so in that case this explains the alternative and, in an 
#' interactive session, asks whether to continue.
#'
#' @param targets_script file path of the {targets} script, from which the
#' general configuration name (`general_config`) is read. Defaults to
#' "_targets.R".
#'
#' @returns TRUE (invisibly) if any on/off setting is TRUE or you choose to
#' continue, otherwise FALSE (invisibly).
#'
#'
check_download_only <- function(targets_script = "_targets.R") {

  # get the general configuration name set in the targets script
  line <- grep("^\\s*general_config\\s*<-", readLines(targets_script),
               value = TRUE)
  if (length(line) != 1) {
    stop("Could not find `general_config` in ", targets_script, call. = FALSE)
  }
  general_config <- sub("^\\s*general_config\\s*<-\\s*[\"']([^\"']+)[\"'].*$",
                        "\\1", line)
  cfg <- config::get(config = general_config)

  switches <- c("compile_locations", "run_pekel", "run_GEE", "run_QA",
                "share_to_Drive")
  if (any(vapply(switches, function(s) isTRUE(cfg[[s]]), logical(1)))) {
    return(invisible(TRUE))
  }

  message("All on/off settings in the '", general_config, "' configuration ",
          "are FALSE, so this pipeline would only download the published ",
          "siteSR files (qa_version ", cfg$qa_version, ") from Google Drive; ",
          "no part of the workflow would be re-run. The AquaMatchr package ",
          "(https://github.com/AquaSat/AquaMatchr) provides the published ",
          "siteSR files, and is the easier route if you do not need to re-run ",
          "any part of this workflow.")

  if (!interactive()) {
    message("Not continuing: this check needs an interactive R session to ",
            "confirm.")
    return(invisible(FALSE))
  }

  answer <- isTRUE(utils::askYesNo("Continue with this pipeline anyway?",
                                   default = FALSE))
  invisible(answer)

}
