# Targets list to QA the Landsat stacks at WQP/NWIS site locations

# Source targets functions ------------------------------------------------

tar_source(files = "d_qa_stack/src/")


# Define {targets} workflow -----------------------------------------------

# This group runs completely or downloads existing files based on the general
# configuration setting `run_QA`:
#
# - TRUE: the collated files from the -c- group are QA'd locally, streaming the
#   QA'd data into one QA'd file per mission and DSWE type
#   (`d_qa_stack/qa/`), which are then back-joined to every RS-visible site
#   and sorted into the siteSR .csv files (by HUC2 for Landsat 5, 7, 8), the
#   final siteSR feather files (one per mission and DSWE type), and
#   scene-level metadata exports in `d_qa_stack/export/`. In admin updates
#   (`share_to_Drive`), these are sent to Drive in the -e- group.
# - FALSE: the published siteSR files for `qa_version` are downloaded to
#   `d_qa_stack/export/`.

if (config::get(config = general_config)$run_QA) {

  # target objects in workflow
  d_qa_stack <- list(

    tar_target(
      name = d_check_dir_structure,
      command = {
        # make directories if needed
        directories = c("d_qa_stack/qa/",
                        "d_qa_stack/out/",
                        "d_qa_stack/export/")
        walk(directories, function(dir) {
          if(!dir.exists(dir)){
            dir.create(dir)
          }
        })
      },
      cue = tar_cue("always"),
      deployment = "main",
    ),

    # get the appropriate date for the qa'd files
    tar_target(
      name = d_qa_version_identifier,
      command = siteSR_config$qa_version
    ),

    tar_target(
      name = d_mission_identifiers,
      command = tibble(mission_id = c("LT04", "LT05", "LE07", "LC08", "LC09"),
                       mission_names = c("Landsat 4", "Landsat 5", "Landsat 7", "Landsat 8", "Landsat 9"))
    ),

    # set dswe types
    tar_target(
      name = d_dswe_types,
      command = {
        dswe = NULL
        if (grepl("1", b_yml$DSWE_setting)) {
          dswe = c(dswe, "DSWE1")
        }
        if (grepl("1a", b_yml$DSWE_setting)) {
          dswe = c(dswe, "DSWE1a")
        }
        if (grepl("3", b_yml$DSWE_setting)) {
          dswe = c(dswe, "DSWE3")
        }
        dswe
      }
    ),

    tar_files(
      name = d_metadata_files,
      command = c_collated_siteSR_files %>%
        .[grepl("metadata", .)]
    ),

    # QA each mission and DSWE type like we do with lakeSR, streaming the QA'd
    # data straight into a single QA'd file per mission and DSWE type (keyed to
    # the extraction site)
    tar_target(
      name = d_qa_Landsat_files,
      command = {
        d_check_dir_structure
        qa_and_document_LS(mission_info = d_mission_identifiers,
                           dswe = d_dswe_types,
                           metadata_files = d_metadata_files,
                           collated_files = c_collated_siteSR_files,
                           qa_identifier = d_qa_version_identifier,
                           out_dir = "d_qa_stack/qa/")
      },
      packages = c("arrow", "data.table", "tidyverse", "ggrepel", "viridis", "stringi"),
      pattern = cross(d_mission_identifiers, d_dswe_types),
      deployment = "main" # these are huge, so make sure this runs solo
    ),

    # create a list of HUC2's to map over (all RS-visible sites, since the data
    # are back-joined to every visible site)
    tar_target(
      name = d_unique_huc2,
      command = {
        a_sites_with_NHD_info %>%
          filter(siteSR_id %in% c_site_crosswalk$siteSR_id) %>%
          distinct(huc2 = str_sub(assigned_HUC, 1, 2)) %>%
          pull(huc2)
      }
    ),

    # back-join the QA'd data to every visible site and sort into .csv files:
    # Landsat 4 is small enough for a single file
    tar_target(
      name = d_Landsat4_collated_data,
      command = sort_qa_Landsat_data(qa_files = d_qa_Landsat_files,
                                     qa_identifier = d_qa_version_identifier,
                                     mission_info = d_mission_identifiers %>%
                                       filter(mission_names == "Landsat 4"),
                                     site_info = a_sites_with_NHD_info,
                                     crosswalk = c_site_crosswalk,
                                     dswe = d_dswe_types),
      pattern = map(d_dswe_types),
      packages = c("data.table", "tidyverse", "arrow", "stringi")
    ),

    # Landsat 5, 7, 8 need to be separated by HUC2
    tar_target(
      name = d_collated_Landsat5_by_huc2,
      command = sort_qa_Landsat_data(qa_files = d_qa_Landsat_files,
                                     qa_identifier = d_qa_version_identifier,
                                     mission_info = d_mission_identifiers %>%
                                       filter(mission_names == "Landsat 5"),
                                     site_info = a_sites_with_NHD_info,
                                     crosswalk = c_site_crosswalk,
                                     dswe = d_dswe_types,
                                     HUC2 = d_unique_huc2),
      pattern = cross(d_dswe_types, d_unique_huc2),
      packages = c("data.table", "tidyverse", "arrow", "stringi"),
      deployment = "main" # each worker would load all site info
    ),

    tar_target(
      name = d_collated_Landsat7_by_huc2,
      command = sort_qa_Landsat_data(qa_files = d_qa_Landsat_files,
                                     qa_identifier = d_qa_version_identifier,
                                     mission_info = d_mission_identifiers %>%
                                       filter(mission_names == "Landsat 7"),
                                     site_info = a_sites_with_NHD_info,
                                     crosswalk = c_site_crosswalk,
                                     dswe = d_dswe_types,
                                     HUC2 = d_unique_huc2),
      pattern = cross(d_dswe_types, d_unique_huc2),
      packages = c("data.table", "tidyverse", "arrow", "stringi"),
      deployment = "main" # each worker would load all site info
    ),

    tar_target(
      name = d_collated_Landsat8_by_huc2,
      command = sort_qa_Landsat_data(qa_files = d_qa_Landsat_files,
                                     qa_identifier = d_qa_version_identifier,
                                     mission_info = d_mission_identifiers %>%
                                       filter(mission_names == "Landsat 8"),
                                     site_info = a_sites_with_NHD_info,
                                     crosswalk = c_site_crosswalk,
                                     dswe = d_dswe_types,
                                     HUC2 = d_unique_huc2),
      pattern = cross(d_dswe_types, d_unique_huc2),
      packages = c("data.table", "tidyverse", "arrow", "stringi"),
      deployment = "main" # each worker would load all site info
    ),

    # Landsat 9 is small enough to be a single file.
    tar_target(
      name = d_Landsat9_collated_data,
      command = sort_qa_Landsat_data(qa_files = d_qa_Landsat_files,
                                     qa_identifier = d_qa_version_identifier,
                                     mission_info = d_mission_identifiers %>%
                                       filter(mission_names == "Landsat 9"),
                                     site_info = a_sites_with_NHD_info,
                                     crosswalk = c_site_crosswalk,
                                     dswe = d_dswe_types),
      pattern = map(d_dswe_types),
      packages = c("data.table", "tidyverse", "arrow", "stringi")
    ),

    # the final siteSR feather files: the QA'd data back-joined to every visible
    # site, one file per mission and DSWE type (not split by HUC2)
    tar_target(
      name = d_Landsat_feather_files,
      command = sort_qa_Landsat_data(qa_files = d_qa_Landsat_files,
                                     qa_identifier = d_qa_version_identifier,
                                     mission_info = d_mission_identifiers,
                                     site_info = a_sites_with_NHD_info,
                                     crosswalk = c_site_crosswalk,
                                     dswe = d_dswe_types,
                                     file_type = "feather"),
      pattern = cross(d_mission_identifiers, d_dswe_types),
      packages = c("data.table", "tidyverse", "arrow", "stringi"),
      deployment = "main" # these are huge, so make sure this runs solo
    ),

    # metadata
    tar_target(
      name = d_Landsat_metadata_formatted,
      command = prep_LS_metadata_for_export(file = d_metadata_files,
                                            file_type = "csv",
                                            gee_identifier = b_yml$run_date,
                                            qa_identifier = d_qa_version_identifier,
                                            out_path = "d_qa_stack/export"),
      pattern = map(d_metadata_files),
      packages = c("data.table", "tidyverse", "arrow", "stringi")
    )

  )

} else {

  d_qa_stack <- list(

    tar_target(
      name = d_check_dir_structure,
      command = {
        # make directories if needed
        directories = c("d_qa_stack/export/")
        walk(directories, function(dir) {
          if(!dir.exists(dir)){
            dir.create(dir)
          }
        })
      },
      cue = tar_cue("always"),
      deployment = "main",
    ),

    # get the appropriate date for the qa'd files
    tar_target(
      name = d_qa_version_identifier,
      command = siteSR_config$qa_version
    ),

    # Drive ids of the published siteSR files (saved in the -e- group)
    tar_file_read(
      name = d_save_siteSR_drive_info,
      command = paste0("e_export_files/out/siteSR_qa_files_drive_ids_v",
                       siteSR_config$qa_version,
                       ".csv"),
      read = read_csv(!!.x),
      cue = tar_cue("always")
    ),

    tar_target(
      name = d_retrieve_siteSR_files,
      command = {
        d_check_dir_structure
        retrieve_data(id_df = d_save_siteSR_drive_info,
                      local_folder = "d_qa_stack/export",
                      google_email = siteSR_config$google_email,
                      version_date = d_qa_version_identifier)
      },
      pattern = map(d_save_siteSR_drive_info),
      packages = c("tidyverse", "googledrive")
    ),

    # get a list of the siteSR files
    tar_files(
      name = d_siteSR_files,
      command = {
        d_retrieve_siteSR_files
        # the downloaded files, by name, so that any files made locally for
        # this version are not also listed
        d_save_siteSR_drive_info %>%
          filter(grepl(d_qa_version_identifier, name, fixed = TRUE)) %>%
          pull(name) %>%
          file.path("d_qa_stack/export", .)
      }
    )

  )

}
