#' @title Download csv files from specified Drive folder
#'
#' @description
#' function to download csv files from a specific drive folder
#' to the `local_folder`. Each file is checked against its size on Drive (see
#' `download_drive_file()` in src/download_drive_file.R): files already
#' downloaded completely are not downloaded again, incomplete files are
#' re-downloaded, and the function stops if a file can not be downloaded
#' completely. When Drive has more than one file with the same name, the most
#' recent is used, and files that are empty on Drive are skipped with a warning.
#'
#' @param local_folder file path of folder to which the Drive files should be
#' downloaded.
#' @param file_type text string; unique string for filtering files to be
#' downloaded from Drive - current options: "LS457", "LS89", "metadata",
#' "pekel", NULL. Defaults to NULL.
#' @param yml dataframe; name of the target object from the -b- group that
#' stores the GEE run configuration settings as a data frame.
#' @param drive_contents dribble; name of the target object that contains the
#' Drive folder contents of the destination folder specified in the GEE run
#' configuration (from `drive_ls()`, with the `drive_resource` column)
#' @param depends target object; any target that must be run prior to this
#' function. Defaults to NULL.
#'
#' @returns the local file paths of the downloaded .csv files, saved in
#' `local_folder/{run_date}/{file_type}/`. If file_type is set to default, all
#' files from the folder specified in the yml will be downloaded.
#'
#'
download_csvs_from_drive <- function(local_folder,
                                     file_type = NULL,
                                     yml,
                                     drive_contents,
                                     depends = NULL) {

  if (!is.null(file_type)) {
    if (!file_type %in% c("LS457", "LS89", "metadata", "pekel")) {
      warning("The file type argument provided is not recognized.\n
              This may result in unintended downloads.")
    }
  }

  # authorize Google
  drive_auth(email = yml$google_email)
  # make sure they are only .csv files, with their size on Drive
  drive_contents <- drive_csvs(drive_contents)
  # check to see if any further filtering needs to be done per file_type argument
  if (!is.null(file_type)) {
    drive_contents <- drive_contents %>%
      filter(grepl(file_type, name, ignore.case = TRUE))
    # if file type is not metadata, further filtering to remove metadata necessary
    if (file_type != "metadata") {
      drive_contents <- drive_contents %>%
        filter(!grepl("metadata", name))
    }
  }
  drive_contents <- warn_empty(drive_contents)

  directory <- if (is.null(file_type)) {
    file.path(local_folder, yml$run_date)
  } else {
    file.path(local_folder, yml$run_date, file_type)
  }
  dir.create(directory, recursive = TRUE, showWarnings = FALSE)

  # download files (complete local copies are not downloaded again)
  pmap_chr(list(drive_contents$id, drive_contents$name, drive_contents$drive_size),
           \(id, name, size) download_drive_file(id = id, name = name, size = size,
                                                 directory = directory))
}
