# Targets list to gather Landsat stack at WQP site locations

# Source targets functions ------------------------------------------------

tar_source(files = "c_siteSR_stack/src/")


# Define {targets} workflow -----------------------------------------------

if (config::get(config = general_config)$run_GEE) {
  
  # Set up python virtual environment ---------------------------------------
  tar_source("python/pySetup.R")
  
  # target objects in workflow
  c_siteSR_stack <- list(
    
    # general configuration ---------------------------------------------------
    
    # make directories if needed
    tar_target(
      name = c_check_dir_structure,
      command = {
        directories = c("c_siteSR_stack/mid/",
                        "c_siteSR_stack/down/",
                        "c_siteSR_stack/run/",
                        "c_siteSR_stack/out/")
        walk(directories, function(dir) {
          if(!dir.exists(dir)){
            dir.create(dir)
          }
        })
      },
      cue = tar_cue("always")
    ),
    
    # reduce redundant EE compute: group RS-visible sites that are attributed to 
    # the same waterbody/flowline (or site type) and whose buffers overlap by
    # >= `overlap_threshold` (config.yml, 75% by default) for every pair of sites 
    # in the group, see cluster_sites_for_GEE().
    # This is a crosswalk of every visible site to the site that is sent to EE.
    tar_target(
      name = c_site_crosswalk,
      command = cluster_sites_for_GEE(sites = b_visible_sites,
                                      site_info = a_sites_with_NHD_info,
                                      buffer = b_yml$site_buffer,
                                      # `overlap_threshold` in config.yml is a 
                                      # percent, default to 75
                                      min_overlap = if (is.null(siteSR_config$overlap_threshold)) {
                                        0.75
                                      } else {
                                        siteSR_config$overlap_threshold / 100
                                      }),
      packages = c("tidyverse", "sf", "RANN")
    ),
    
    # spatial data for the site-grouping examples in the lakeSR bookdown. The 
    # NHD geometries are read from the NHD Best Resolution geopackages, so this
    # target must complete before they are removed (`a_remove_NHD_gpkg` depends 
    # on it).
    tar_target(
      name = c_crosswalk_examples,
      command = make_crosswalk_examples(crosswalk = c_site_crosswalk,
                                        site_info = a_sites_with_NHD_info,
                                        HUC4_manifest = a_HUC4_manifest,
                                        buffer = as.numeric(b_yml$site_buffer)),
      packages = c("tidyverse", "sf", "RANN", "tigris")
    ),
    
    # the sites that are sent to EE: one site per group, with the same columns 
    # as b_visible_sites
    tar_target(
      name = c_extraction_sites,
      command = b_visible_sites %>% 
        filter(id %in% c_site_crosswalk$extraction_siteSR_id)
    ),
    
    # save the sites to be sent to EE to this directory
    tar_target(
      name = c_store_visible_sites_for_GEE,
      command = write_csv(c_extraction_sites, "c_siteSR_stack/run/visible_locs_with_WRS.csv")
    ),
    
    # make siteSR pull ----------------------------------------------
    
    # get WRS pathrow
    tar_target(
      name = c_WRS_pathrows,
      command = get_WRS_pathrows(detection_method = "site", 
                                 yaml = b_yml, 
                                 locs = c_extraction_sites,
                                 out_folder = "c_siteSR_stack/out/"),
      packages = c("readr", "sf"),
    ),
    
    # check to see that all sites and buffers are completely contained by each pathrow
    # and assign wrs path-rows for all sites based on configuration buffer.
    tar_target(
      name = c_siteSR_locs_filtered,
      command = check_if_fully_within_pr(WRS_pathrow = c_WRS_pathrows, 
                                         locations = c_extraction_sites, 
                                         yml = b_yml),
      pattern = map(c_WRS_pathrows),
      packages = c("tidyverse", "sf", "arrow")
    ),
    
    tar_file(
      name = c_siteSR_script,
      command = "c_siteSR_stack/py/run_siteSR_per_pathrow.py"
    ), 
    
    # make the Drive folder for the exports before any tasks are sent: EE makes the
    # folder if it does not exist, and tasks that finish at the same time can each
    # make one, so there would be several folders with the same name
    tar_target(
      name = c_make_siteSR_folder,
      command = {
        check_drive_parent_folder
        make_gee_export_folder(folder_name = paste0(b_yml$proj_folder, "_v", b_yml$run_date),
                               parent_folder = siteSR_config$drive_project_folder,
                               google_email = b_yml$google_email)
      },
      packages = c("tidyverse", "googledrive"),
      deployment = "main"
    ),
    
    # Run EE siteSR pull
    tar_target(
      name = c_run_siteSR,
      command = {
        b_yml
        c_siteSR_script
        c_siteSR_locs_filtered
        c_make_siteSR_folder
        run_siteSR_per_pathrow(WRS_pathrow = c_WRS_pathrows)
      },
      pattern = c_WRS_pathrows,
      packages = "reticulate",
      deployment = "main"
    ),
    
    # wait for all earth engine tasks to be completed
    tar_target(
      name = c_siteSR_tasks_complete,
      command = {
        c_run_siteSR
        source_python("c_siteSR_stack/py/siteSR_wait_for_completion.py")
      },
      packages = "reticulate",
      deployment = "main"
    ),
    
    # since we can't easily track if tasks have failed, and we send a lot of tasks
    # in this process, let's check for any failed tasks and add them to 
    # c_siteSR_stack/out/GEE_failed_tasks_vRUN_DATE.txt
    
    tar_file(
      name = c_failed_tasks_script,
      command = "c_siteSR_stack/py/check_for_failed_tasks.py"
    ), 
    
    tar_target(
      name = c_check_for_failed_tasks,
      command = {
        c_siteSR_tasks_complete
        source_python(c_failed_tasks_script)
      },
      packages = "reticulate",
      deployment = "main",
      error = "continue" # sometimes this will error out if you've completed a lot 
      # tasks in your ee-project
    ),
    
    
    # download/collate siteSR stacks ------------------------------------------
    
    # list the GEE export files on Drive
    tar_target(
      name = c_siteSR_contents_initial,
      command = {
        # make sure that siteSR tasks complete
        c_siteSR_tasks_complete
        # authorize Google
        drive_auth(email = b_yml$google_email)
        # create the folder path as proj_folder and run_date
        drive_folder <- paste0(siteSR_config$drive_project_folder, b_yml$proj_folder, "_v", b_yml$run_date)
        # get a list of files in the project file
        # (keep the full dribble: the file sizes are used to check the downloads)
        drive_ls(path = drive_folder)
      },
      packages = c("tidyverse", "googledrive")
    ),
    
    # EE tasks that fail (or are not sent) leave no file on Drive and no error 
    # here, so check that every path-row that was sent to EE has metadata and 
    # site files (every chunk of sites) for both mission groups. The missing files
    # are saved to 
    # c_siteSR_stack/out/missing_pathrows_vRUN_DATE.csv
    tar_target(
      name = c_pathrow_completeness,
      command = check_pathrow_completeness(drive_contents = c_siteSR_contents_initial,
                                           locations = c_siteSR_locs_filtered,
                                           yml = b_yml,
                                           out_file = paste0("c_siteSR_stack/out/missing_pathrows_v",
                                                             b_yml$run_date, ".csv")),
      packages = c("tidyverse", "googledrive")
    ),
    
    # re-send the tasks for any path-rows that are missing, wait for them to 
    # finish (does nothing if the pull is complete)
    tar_target(
      name = c_rerun_missing_pathrows,
      command = {
        b_yml
        c_siteSR_script
        c_siteSR_locs_filtered
        rerun_missing_pathrows(missing = c_pathrow_completeness,
                               yml = b_yml)
      },
      packages = c("tidyverse", "reticulate", "googledrive"),
      deployment = "main"
    ),
    
    # list the files again after the re-run and stop if any path-rows are still
    # missing, so incomplete data are not collated
    tar_target(
      name = c_siteSR_contents,
      command = {
        c_rerun_missing_pathrows
        drive_auth(email = b_yml$google_email)
        drive_folder <- paste0(siteSR_config$drive_project_folder, b_yml$proj_folder, "_v", b_yml$run_date)
        contents <- drive_ls(path = drive_folder)
        still_missing <- check_pathrow_completeness(drive_contents = contents,
                                                    locations = c_siteSR_locs_filtered,
                                                    yml = b_yml,
                                                    out_file = paste0("c_siteSR_stack/out/missing_pathrows_v",
                                                                      b_yml$run_date, ".csv"))
        if (nrow(still_missing) > 0) {
          stop("Path-rows are still missing from Drive after the re-run (see ",
               "c_siteSR_stack/out/missing_pathrows_v", b_yml$run_date, ".csv). ",
               "Check the failed EE tasks (c_siteSR_stack/out/GEE_task_errors_v", 
               b_yml$run_date, ".csv) and re-run this target.")
        }
        contents
      },
      packages = c("tidyverse", "googledrive")
    ),
    
    # set mission groups
    tar_target(
      name = c_mission_groups,
      command = c("LS457", "LS89"),
      deployment = "main"
    ),
    
    # set dswe types
    tar_target(
      name = c_dswe_types,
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
      },
      deployment = "main"
    ),

    # make target of first two digits of the WRS path - the site data are too
    # large to collate without further subset (especially LS5 and LS7). These
    # are taken from the names of the exported files, so every prefix has files
    tar_target(
      name = c_WRS_prefix,
      command = c_siteSR_contents %>%
        filter(grepl("\\.csv$", name), !grepl("metadata", name)) %>%
        pull(name) %>%
        str_extract("(?<=_)\\d{6}(?=_)") %>%
        str_sub(1, 2) %>%
        unique() %>%
        sort(),
      deployment = "main"
    ),

    # The raw files are downloaded one at a time, their rows are added to the
    # collated files, and each raw file is deleted once read, so the raw files
    # (~139 GB for v2026-12-22) are never all on disk at once. Re-running these
    # targets downloads the raw files again, unless complete copies are in the
    # folders used by earlier versions of this workflow
    # (c_siteSR_stack/down/{run_date}/{LS457, LS89, metadata}/), which are read
    # in place and kept. See c_siteSR_stack/src/collate_csvs_from_drive.R.

    # metadata files, one collated file per mission group
    tar_target(
      name = c_make_collated_metadata,
      command = collate_metadata_from_drive(drive_contents = c_siteSR_contents,
                                            mission_group = c_mission_groups,
                                            yml = b_yml,
                                            depends = c_check_dir_structure),
      packages = c("data.table", "tidyverse", "arrow", "googledrive"),
      pattern = map(c_mission_groups)
    ),

    # site files, one collated file per mission, WRS path prefix, and DSWE
    # variant (all DSWE variants are collated from one read of each file)
    tar_target(
      name = c_make_collated_point_files,
      command = collate_sites_from_drive(drive_contents = c_siteSR_contents,
                                         mission_group = c_mission_groups,
                                         WRS_prefix = c_WRS_prefix,
                                         dswe = c_dswe_types,
                                         yml = b_yml,
                                         depends = c_check_dir_structure),
      packages = c("data.table", "tidyverse", "arrow", "googledrive"),
      pattern = cross(c_mission_groups, c_WRS_prefix)
    ),

    # list of the collated files (sent to Drive in admin updates)
    tar_files(
      name = c_collated_siteSR_files,
      command = c(c_make_collated_metadata, c_make_collated_point_files)
    )

  )

  # Admin updates only: send the crosswalk, crosswalk examples, and collated
  # files to Drive ------------------------------------------------------------
  
  # (the Drive id files are saved in this repository, and are used to retrieve
  # these files when `run_GEE` is FALSE, and by the lakeSR bookdown for the
  # crosswalk examples)
  if (config::get(config = general_config)$share_to_Drive) {
    
    c_siteSR_stack <- c(c_siteSR_stack, list(
      
      # save the crosswalk to Drive so that it can be retrieved when run_GEE is FALSE
      tar_target(
        name = c_export_site_crosswalk,
        command = {
          export_single_target(target = c_site_crosswalk,
                               drive_path = check_targets_drive,
                               google_email = b_yml$google_email,
                               date_stamp = b_yml$run_date)
        },
        packages = c("tidyverse", "googledrive"),
        deployment = "main"
      ),

      tar_target(
        name = c_site_crosswalk_Drive_id,
        command = {
          get_file_ids(google_email = b_yml$google_email,
                       drive_folder = check_targets_drive,
                       file_path = paste0("c_siteSR_stack/out/site_crosswalk_drive_id_v", b_yml$run_date, ".csv"),
                       depend = c_export_site_crosswalk,
                       filter_by = paste0("c_site_crosswalk_v", b_yml$run_date))
        },
        packages = c("tidyverse", "googledrive")
      ),

      # export the examples for use in the lakeSR bookdown
      tar_target(
        name = c_export_crosswalk_examples,
        command = {
          export_single_target(target = c_crosswalk_examples,
                               drive_path = check_targets_drive,
                               google_email = b_yml$google_email,
                               date_stamp = b_yml$run_date)
        },
        packages = c("tidyverse", "googledrive"),
        deployment = "main"
      ),

      tar_target(
        name = c_crosswalk_examples_Drive_id,
        command = {
          get_file_ids(google_email = b_yml$google_email,
                       drive_folder = check_targets_drive,
                       file_path = paste0("c_siteSR_stack/out/crosswalk_examples_drive_id_v", b_yml$run_date, ".csv"),
                       depend = c_export_crosswalk_examples,
                       filter_by = paste0("c_crosswalk_examples_v", b_yml$run_date))
        },
        packages = c("tidyverse", "googledrive")
      ),

      tar_target(
        name = c_check_Drive_collated_folder,
        command =  {
          check_drive_parent_folder
          tryCatch({
            drive_auth(b_yml$google_email)
            parent_folder <- siteSR_config$drive_project_folder
            version_path <- paste0(parent_folder,
                                   paste0("collated_raw_v", b_yml$run_date, "/"))
            # check for path
            drive_ls(path = version_path)
          }, error = function(e) {
            # if there is an error, check both the 'collated_raw' folder and the 'version'
            # folder
            drive_mkdir(path = parent_folder, name = paste0("collated_raw_v", b_yml$run_date))
          })
          version_path
        },
        packages = "googledrive",
        cue = tar_cue("always")
      ),

      tar_target(
        name = c_send_collated_files_to_drive,
        command = export_single_file(file_path = c_collated_siteSR_files,
                                     drive_path = c_check_Drive_collated_folder,
                                     google_email = b_yml$google_email),
        packages = c("tidyverse", "googledrive"),
        pattern = c_collated_siteSR_files
      ),

      tar_target(
        name = c_save_collated_Drive_info,
        command = {
          drive_ids <- c_send_collated_files_to_drive %>%
            select(name, id)
          write_csv(drive_ids,
                    paste0("c_siteSR_stack/out/raw_collated_files_drive_ids_v",
                           b_yml$run_date,
                           ".csv"))
          drive_ids
        },
        packages = c("tidyverse", "googledrive")
      )
      
    ))
    
  }

} else {
  
  c_siteSR_stack <- list(
    
    # make directories if needed
    tar_target(
      name = c_check_dir_structure,
      command = {
        directories = c("c_siteSR_stack/mid/")
        walk(directories, function(dir) {
          if(!dir.exists(dir)){
            dir.create(dir)
          }
        })
      },
      cue = tar_cue("always")
    ),
    
    # retrieve the crosswalk of every RS-visible siteSR_id to the site that was
    # sent to EE from the previous run (stored on Drive)
    tar_file_read(
      name = c_site_crosswalk_Drive_id,
      command = paste0("c_siteSR_stack/out/site_crosswalk_drive_id_v",
                       siteSR_config$pekel_gee_version,
                       ".csv"),
      read = read_csv(!!.x),
      cue = tar_cue("always")
    ),
    
    tar_target(
      name = c_site_crosswalk,
      command = retrieve_target(target = "c_site_crosswalk",
                                id_df = c_site_crosswalk_Drive_id,
                                local_folder = "c_siteSR_stack/out/",
                                google_email = siteSR_config$google_email,
                                date_stamp = paste0("v", siteSR_config$pekel_gee_version),
                                file_type = "rds"),
      packages = c("tidyverse", "googledrive")
    ),
    
    # the previously-collated siteSR files were acquired for the extraction sites
    tar_target(
      name = c_extraction_sites,
      command = b_visible_sites %>% 
        filter(id %in% c_site_crosswalk$extraction_siteSR_id)
    )

  )

  # if running the QA steps locally, grab the Drive info, download the collated
  # files, and store the list of files as a target. Otherwise, the -d- group
  # downloads the published siteSR files.
  if (config::get(config = general_config)$run_QA) {

    c_siteSR_stack <- c(c_siteSR_stack, list(

      tar_file_read(
        name = c_save_collated_Drive_info,
        command = paste0("c_siteSR_stack/out/raw_collated_files_drive_ids_v",
                         siteSR_config$pekel_gee_version,
                         ".csv"),
        read = read_csv(!!.x),
        cue = tar_cue("always")
      ),

      tar_target(
        name = c_download_siteSR_files,
        command = {
          c_check_dir_structure
          retrieve_data(id_df = c_save_collated_Drive_info,
                        local_folder = file.path("c_siteSR_stack/mid",
                                                 siteSR_config$pekel_gee_version),
                        google_email = siteSR_config$google_email,
                        version_date = siteSR_config$pekel_gee_version)
        },
        packages = c("tidyverse", "googledrive"),
        pattern = map(c_save_collated_Drive_info)
      ),

      tar_files(
        name = c_collated_siteSR_files,
        command = {
          c_download_siteSR_files
          # the downloaded files, by name, so that any collated files made
          # locally for this version are not also listed
          c_save_collated_Drive_info %>%
            filter(grepl(siteSR_config$pekel_gee_version, name, fixed = TRUE)) %>%
            pull(name) %>%
            file.path("c_siteSR_stack/mid", siteSR_config$pekel_gee_version, .)
        }
      )

    ))

  }

}

