# Targets list to assess site remote sensing visibility

# Source targets functions ------------------------------------------------

tar_source(files = "b_determine_RS_visibility/src/")

# Define {targets} workflow -----------------------------------------------

if (config::get(config = general_config)$run_pekel) {
  
  # Set up python virtual environment ---------------------------------------
  
  tar_source("python/pySetup.R")
  
  # Point to the GEE configuration file -------------------------------------
  
  yaml_file <- "gee_config.yml"
  
  
  # target objects in workflow
  b_determine_RS_visibility <- list(
    
    # general configuration ---------------------------------------------------
    
    # make directories if needed
    tar_target(
      name = b_check_dir_structure,
      command = {
        directories = c("b_determine_RS_visibility/mid/",
                        "b_determine_RS_visibility/down/",
                        "b_determine_RS_visibility/run/",
                        "b_determine_RS_visibility/out/")
        walk(directories, function(dir) {
          if(!dir.exists(dir)){
            dir.create(dir)
          }
        })
      },
      cue = tar_cue("always")
    ),
    
    # read and track the config file
    tar_file_read(
      name = b_config_file,
      command = yaml_file,
      read = read_yaml(!!.x),
      packages = "yaml",
      cue = tar_cue("always")
    ),
    
    # load, format, save yml as a csv, depends on config_file target
    tar_target(
      name = b_yml,
      command = {
        b_check_dir_structure
        format_yaml(yaml = b_config_file,
                    out_folder = "b_determine_RS_visibility/run/")
      }
    ),
    
    # locations and pathrows --------------------------------------------------
    
    # load, format, save locations, depends on a_save_all_site_locs target
    tar_target(
      name = b_pekel_locs,
      command = {
        grab_locs(yaml = b_yml,
                  type = "pekel",
                  out_folder = "b_determine_RS_visibility/run/",
                  file = a_save_all_site_locs_local)
      },
    ),
    
    # get WRS pathrow
    tar_target(
      name = b_WRS_pathrows,
      command = get_WRS_pathrows(detection_method = "site",
                                 yaml = b_yml,
                                 locs = b_pekel_locs,
                                 out_folder = "b_determine_RS_visibility/out/"),
      packages = c("readr", "sf"),
    ),
    
    # check to see that all sites and buffers are completely contained by each pathrow
    # and assign wrs path-rows for all sites based on configuration buffer.
    tar_target(
      name = b_add_WRS_to_site,
      command = {
        check_for_containment(WRS_pathrow = b_WRS_pathrows,
                              locations = b_pekel_locs,
                              yaml = b_yml)
      },
      pattern = map(b_WRS_pathrows),
      # crew workers time out on this, so run in the main process
      deployment = "main"
    ),
    
    # after pattern ran, make sure there is only one instance of each site, for
    # pekel, we don't need to run every contained site in every WRS pathrow, just need
    # to use WRS pathrows as a map.
    tar_target(
      name = b_sites_for_pekel,
      command = {
        one_PR_per_site <- b_add_WRS_to_site %>%
          slice(1, .by = "id")
        write_csv(one_PR_per_site, "b_determine_RS_visibility/run/locs_with_WRS_for_pekel.csv")
        one_PR_per_site
      },
      deployment = "main"
    ),
    
    
    # assess visibility of sites ----------------------------------------------
    
    # track pekel script for changes
    tar_file(
      name = b_pekel_script,
      command = "b_determine_RS_visibility/py/run_pekel_per_pathrow.py"
    ),
    
    # make the Drive folder for the exports before any tasks are sent: EE makes the
    # folder if it does not exist, and tasks that finish at the same time can each
    # make one, so there would be several folders with the same name
    tar_target(
      name = b_make_pekel_folder,
      command = {
        check_drive_parent_folder
        make_gee_export_folder(folder_name = paste0("pekel_v", b_yml$run_date),
                               parent_folder = siteSR_config$drive_project_folder,
                               google_email = b_yml$google_email)
      },
      packages = c("tidyverse", "googledrive"),
      deployment = "main"
    ),
    
    # Run pekel pull - this is broken up by 5k sites in the script, so it takes
    # a bit of time.
    tar_target(
      name = b_run_pekel,
      command = {
        b_sites_for_pekel
        b_pekel_script
        b_make_pekel_folder
        run_pekel_per_pathrow(WRS_pathrow = b_WRS_pathrows)
      },
      pattern = b_WRS_pathrows,
      packages = "reticulate",
      deployment = "main"
    ),
    
    # wait for all earth engine tasks to be completed
    tar_target(
      name = b_pekel_tasks_complete,
      command = {
        b_run_pekel
        source_python("b_determine_RS_visibility/py/wait_for_completion.py")
      },
      packages = "reticulate",
      deployment = "main"
    ),
    
    # download Pekel files
    
    tar_target(
      name = b_pekel_contents,
      command = {
        # make sure that pekel tasks complete
        b_pekel_tasks_complete
        # authorize Google
        drive_auth(email = b_yml$google_email)
        # create the folder path as proj_folder and run_date
        drive_folder = paste0(siteSR_config$drive_project_folder, "pekel_v", b_yml$run_date)
        # get a list of files in the project file
        # (keep the full dribble: the file sizes are used to check the downloads)
        drive_ls(path = drive_folder)
      },
      packages = "googledrive",
      deployment = "main"
    ),
    
    tar_target(
      name = b_pekel_download,
      command = download_csvs_from_drive(local_folder = "b_determine_RS_visibility/down/",
                                         file_type = "pekel",
                                         yml = b_yml,
                                         drive_contents = b_pekel_contents),
      packages = c("tidyverse", "googledrive")
    ),
    
    # collate Pekel files
    tar_target(
      name = b_pekel_collated,
      command = {
        b_pekel_download
        files <- list.files(file.path("b_determine_RS_visibility/down/",
                                      b_yml$run_date,
                                      "pekel"),
                            full.names = TRUE)
        test <- map(files, read_csv) %>%
          bind_rows() %>%
          select(id, occurrence_med, occurrence_max, occurrence_min) %>%
          # add wrs info for proper join with site info
          left_join(., b_sites_for_pekel) %>%
          # add site info (on id/lat/lon/wrs)
          left_join(., b_add_WRS_to_site)
      }
    ),
    
    # filter for visible sites, here visible if Pekel max occurrence within buffer
    # of site is > 80%
    tar_target(
      name = b_visible_sites,
      command = {
        visible_sites <- b_pekel_collated %>%
          filter(occurrence_max >= 80) %>%
          distinct()
        visible_sites
      }
    )
    
  )
  
  
  # Admin updates only: save the GEE configuration and visible sites to Drive 
  
  # (the Drive id files are saved in this repository, and are used to retrieve
  # these targets when `run_pekel` is FALSE)
  if (config::get(config = general_config)$share_to_Drive) {
    
    b_determine_RS_visibility <- c(b_determine_RS_visibility, list(
      
      # export this target
      tar_target(
        name = b_export_yml,
        command = {
          export_single_target(target = b_yml,
                               drive_path = check_targets_drive,
                               google_email = b_yml$google_email,
                               date_stamp = b_yml$run_date)
        },
        packages = c("tidyverse", "googledrive"),
        deployment = "main"
      ),

      tar_target(
        name = b_yml_Drive_id,
        command = {
          get_file_ids(google_email = b_yml$google_email,
                       drive_folder = check_targets_drive,
                       file_path = paste0("b_determine_RS_visibility/out/gee_yml_id_v", b_yml$run_date, ".csv"),
                       depend = b_export_yml,
                       filter_by = paste0("b_yml_v", b_yml$run_date))
        },
        packages = c("tidyverse", "googledrive")
      ),

      # export this target
      tar_target(
        name = b_export_visible_sites,
        command = {
          export_single_target(target = b_visible_sites,
                               drive_path = check_targets_drive,
                               google_email = b_yml$google_email,
                               date_stamp = b_yml$run_date)
        },
        packages = c("tidyverse", "googledrive"),
        deployment = "main"
      ),

      tar_target(
        name = b_visible_site_Drive_id,
        command = {
          get_file_ids(google_email = b_yml$google_email,
                       drive_folder = check_targets_drive,
                       file_path = paste0("b_determine_RS_visibility/out/visible_site_id_v", b_yml$run_date, ".csv"),
                       depend = b_export_visible_sites,
                       filter_by = paste0("b_visible_sites_v", b_yml$run_date))
        },
        packages = c("tidyverse", "googledrive")
      )
      
    ))
    
  }
  
} else {
  
  # the published visible sites (`pekel_gee_version`) are used
  b_determine_RS_visibility <- list(
    
    # load visible sites
    tar_file_read(
      name = b_visible_site_Drive_id,
      command = paste0("b_determine_RS_visibility/out/visible_site_id_v",
                       siteSR_config$pekel_gee_version,
                       ".csv"),
      read = read_csv(!!.x),
      cue = tar_cue("always")
    ),
    
    tar_target(
      name = b_visible_sites,
      command = retrieve_target(target = "b_visible_sites",
                                id_df = b_visible_site_Drive_id,
                                local_folder = "b_determine_RS_visibility/out/",
                                google_email = siteSR_config$google_email,
                                date_stamp = paste0("v", siteSR_config$pekel_gee_version),
                                file_type = "rds"),
      packages = c("tidyverse", "googledrive")
    )
    
  )
  
  if (config::get(config = general_config)$run_GEE) {
    
    # New GEE run for the published visible sites: the GEE settings (including
    # `run_date`) come from the local GEE configuration file, and the formatted
    # settings are written to `b_determine_RS_visibility/run/yml.csv`, which the
    # Python scripts of the -c- group read.
    
    yaml_file <- "gee_config.yml"
    
    b_determine_RS_visibility <- c(b_determine_RS_visibility, list(
      
      # make directories if needed
      tar_target(
        name = b_check_dir_structure,
        command = {
          directories = c("b_determine_RS_visibility/run/",
                          "b_determine_RS_visibility/out/")
          walk(directories, function(dir) {
            if(!dir.exists(dir)){
              dir.create(dir)
            }
          })
        },
        cue = tar_cue("always")
      ),
      
      # read and track the config file
      tar_file_read(
        name = b_config_file,
        command = yaml_file,
        read = read_yaml(!!.x),
        packages = "yaml",
        cue = tar_cue("always")
      ),
      
      # load, format, save yml as a csv, depends on config_file target
      tar_target(
        name = b_yml,
        command = {
          b_check_dir_structure
          format_yaml(yaml = b_config_file,
                      out_folder = "b_determine_RS_visibility/run/")
        }
      )
      
    ))
    
    # Admin updates only: save the GEE settings and the visible sites under the
    # new `run_date`, so that they can be retrieved when `run_GEE` is FALSE and
    # `pekel_gee_version` is this run's date
    if (config::get(config = general_config)$share_to_Drive) {
      
      b_determine_RS_visibility <- c(b_determine_RS_visibility, list(
        
        tar_target(
          name = b_export_yml,
          command = {
            export_single_target(target = b_yml,
                                 drive_path = check_targets_drive,
                                 google_email = b_yml$google_email,
                                 date_stamp = b_yml$run_date)
          },
          packages = c("tidyverse", "googledrive"),
          deployment = "main"
        ),
        
        tar_target(
          name = b_yml_Drive_id,
          command = {
            get_file_ids(google_email = b_yml$google_email,
                         drive_folder = check_targets_drive,
                         file_path = paste0("b_determine_RS_visibility/out/gee_yml_id_v", b_yml$run_date, ".csv"),
                         depend = b_export_yml,
                         filter_by = paste0("b_yml_v", b_yml$run_date))
          },
          packages = c("tidyverse", "googledrive")
        ),
        
        tar_target(
          name = b_export_visible_sites,
          command = {
            export_single_target(target = b_visible_sites,
                                 drive_path = check_targets_drive,
                                 google_email = b_yml$google_email,
                                 date_stamp = b_yml$run_date)
          },
          packages = c("tidyverse", "googledrive"),
          deployment = "main"
        ),
        
        # (`b_visible_site_Drive_id` reads the id file of the published visible
        # sites in this configuration, so this target has its own name)
        tar_target(
          name = b_visible_site_Drive_id_update,
          command = {
            get_file_ids(google_email = b_yml$google_email,
                         drive_folder = check_targets_drive,
                         file_path = paste0("b_determine_RS_visibility/out/visible_site_id_v", b_yml$run_date, ".csv"),
                         depend = b_export_visible_sites,
                         filter_by = paste0("b_visible_sites_v", b_yml$run_date))
          },
          packages = c("tidyverse", "googledrive")
        )
        
      ))
      
    }
    
  } else {
    
    # no new GEE run: the published GEE settings for `pekel_gee_version`
    b_determine_RS_visibility <- c(b_determine_RS_visibility, list(
      
      # load yml for visibility pull
      tar_file_read(
        name = b_yml_Drive_id,
        command = paste0("b_determine_RS_visibility/out/gee_yml_id_v",
                       siteSR_config$pekel_gee_version,
                       ".csv"),
        read = read_csv(!!.x)
      ),
      
      tar_target(
        name = b_yml,
        command = retrieve_target(target = "b_yml",
                                  id_df = b_yml_Drive_id,
                                  local_folder = "b_determine_RS_visibility/out/",
                                  google_email = siteSR_config$google_email,
                                  date_stamp = paste0("v", siteSR_config$pekel_gee_version),
                                  file_type = "rds"),
        packages = c("tidyverse", "googledrive")
      )
      
    ))
    
  }
  
}
