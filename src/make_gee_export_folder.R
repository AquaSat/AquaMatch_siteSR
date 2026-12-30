#' @title Make the Google Drive folder for GEE exports before tasks are sent
#' 
#' @description
#' Earth Engine Drive exports take a folder *name* (not a path). If a folder with
#' that name exists at any level of the user's Drive, the files are written to it
#' (to the most recently modified one, if there are several). If there is none,
#' a new folder is made at the root of My Drive. When the first tasks of a run
#' finish at the same time, each one can make its own folder, which leaves
#' several folders with the same name. This function makes the folder once, in
#' the project's parent folder, so that it exists before any task is sent.
#' 
#' If the folder is already in the parent folder, it is used as is. If there is a
#' folder with the same name at the root of My Drive, the function stops, because
#' Earth Engine could write to that one instead. Errors from Google Drive stop the function: they are not treated as a
#' missing folder, since that would make a duplicate.
#' 
#' @param folder_name string; name of the GEE export folder (e.g., 
#' "siteSR_v2026-11-10"). Must match the folder name used in the Python script.
#' 
#' @param parent_folder string; Drive path of the folder the export folder
#' should live in. Must start with "~/" and end with "/".
#' 
#' @param google_email A string containing the gmail address to use for
#' Google Drive authentication. This must be the account that runs the GEE tasks.
#' 
#' @returns `folder_name`. This is the same every time, so {targets} does not
#' re-send the GEE tasks that depend on this folder when the folder is checked
#' again.
#' 
make_gee_export_folder <- function(folder_name, parent_folder, google_email) {
  
  drive_auth(google_email)
  
  parent <- drive_get(parent_folder)
  if (nrow(parent) != 1) {
    stop("Expected one folder at ", parent_folder, " on Drive, found ", 
         nrow(parent), ".")
  }
  
  in_parent <- drive_ls(parent, type = "folder") %>% 
    dplyr::filter(name == folder_name)
  at_root <- drive_ls("~/", type = "folder") %>% 
    dplyr::filter(name == folder_name)
  
  if (nrow(in_parent) > 1) {
    stop("There are ", nrow(in_parent), " folders named '", folder_name, "' in ",
         parent_folder, ". Merge them on Drive before running GEE.")
  }
  
  if (nrow(at_root) > 0) {
    stop("There is a folder named '", folder_name, "' at the root of My Drive, ",
         "and Earth Engine could write to it instead of the one in ", 
         parent_folder, ". Move or remove it before running GEE.")
  }
  
  if (nrow(in_parent) == 0) {
    drive_mkdir(name = folder_name, path = parent)
  }
  
  folder_name
}
