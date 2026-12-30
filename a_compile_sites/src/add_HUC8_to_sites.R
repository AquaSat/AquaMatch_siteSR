#' @title Add HUC8/HUC4 information to AquaMatch sites
#' 
#' @description
#' This function uses the location of a site to determine the HUC8 it
#' falls within and assigns that text to the `assigned_HUC` column native
#' to the WQP/NIWS site information. 
#' 
#' @param sites a simple feature object of WQP/NWIS sites 
#' @param hucs a simple feature object of the national WBD HUC8 polygons
#' @param version character string of the site collation version, used as the
#' name of the folder the failed sites are saved in
#' @param max_dist_km numeric, sites without a HUC8 that are more than this
#' distance (in kilometers) from every HUC8 are outside of a feasible area, see
#' is_far_from_HUC8()
#' 
#' @returns a simple feature object with `assigned_HUC` and `far_from_HUC8` 
#' (TRUE/FALSE) populated. Silently saves
#' a file of sites that can not not be resolved to 
#' `a_compile_sites/out/failed_HUC/[version]/XXX_YYY_sites_unable_to_assign_HUC08.csv` where 
#' XXX is the information source (NWIS, WQP) and YYY is the harmonized site type.
#' 
#' 
add_HUC8_to_sites <- function(sites, hucs, version, max_dist_km = 100) {
  # joining the full site table against the national WBD polygons in one go
  # uses several GB per branch and crashes the crew workers when branches run
  # in parallel. Instead, intersect only the point geometries and attach the
  # result back to the site table.
  hucs_slim <- hucs %>% 
    select(assigned_HUC = huc8) %>% 
    st_transform("EPSG:4326")
  
  site_pts <- sites %>% 
    select(siteSR_id) %>% 
    st_transform("EPSG:4326")
  
  # the WBD polygons are in a geographic CRS; planar intersection avoids slow
  # and memory-heavy s2 operations (and s2 validity errors) on the national data
  s2_state <- sf_use_s2()
  on.exit(sf_use_s2(s2_state))
  sf_use_s2(FALSE)
  
  # sites on a boundary can match more than one HUC8; keep the first so that
  # the number of rows matches the input. This is done in a single call, since
  # repeated st_intersects() calls against the national polygons accumulate
  # native memory.
  hit <- st_intersects(site_pts, hucs_slim) %>% 
    map_int(\(i) if (length(i) == 0) NA_integer_ else i[[1]])
  assigned_HUC <- hucs_slim$assigned_HUC[hit]
  
  HUC08_assigned <- sites %>% 
    mutate(assigned_HUC = assigned_HUC,
           far_from_HUC8 = FALSE)
  
  # only sites without a HUC8 can be far from all of them
  no_HUC <- which(is.na(assigned_HUC))
  HUC08_assigned$far_from_HUC8[no_HUC] <- is_far_from_HUC8(sites = site_pts[no_HUC, ],
                                                         hucs = hucs_slim,
                                                         max_dist_km = max_dist_km)
  
  # make a list of the sites that couldn't be assigned (sites are grouped by
  # source and site type upstream, so each is unique within a branch)
  failed_to_assign <- HUC08_assigned %>% 
    filter(is.na(assigned_HUC))
  if (nrow(failed_to_assign) > 0) {
    # save to file
    failed_dir <- file.path("a_compile_sites/out/failed_HUC", version)
    dir.create(failed_dir, recursive = TRUE, showWarnings = FALSE)
    write_csv(failed_to_assign, paste0(failed_dir, "/", 
                                       unique(sites$source),
                                       "_",
                                       str_replace_all(unique(sites$harmonized_site_type), "[^A-Za-z0-9]+", "_"),
                                       "_sites_unable_to_assign_HUC08.csv"))
  }
  # return assigned file
  HUC08_assigned
}
