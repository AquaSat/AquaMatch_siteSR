#' @title Find sites that are far from every HUC8
#' 
#' @description
#' Tests whether each site is more than `max_dist_km` from all of the WBD HUC8
#' polygons. These sites are outside of a feasible area for a site in the WQP or
#' NWIS, usually because the coordinates are wrong as reported (e.g. a missing
#' minus sign on the longitude, or latitude and longitude switched).
#' 
#' A circle with a radius of `max_dist_km` is drawn around each site (in a
#' projection centered on that site, so that the radius is a true distance), and
#' the site is far from every HUC8 if its circle does not touch any polygon.
#' 
#' @param sites a simple feature object of sites that were not assigned a HUC8
#' @param hucs a simple feature object of the national WBD HUC8 polygons
#' @param max_dist_km numeric, distance in kilometers
#' 
#' @returns a logical vector with one value per row of `sites`, TRUE if the site
#' is more than `max_dist_km` from all HUC8 polygons
#' 
#' 
is_far_from_HUC8 <- function(sites, hucs, max_dist_km = 100) {
  if (nrow(sites) == 0) {
    return(logical(0))
  }
  
  # planar intersection, as in add_HUC8_to_sites()
  s2_state <- sf_use_s2()
  on.exit(sf_use_s2(s2_state))
  sf_use_s2(FALSE)
  
  hucs_geom <- st_transform(st_geometry(hucs), "EPSG:4326")
  xy <- st_coordinates(st_transform(st_geometry(sites), "EPSG:4326"))
  
  circles <- map(seq_len(nrow(xy)), \(i) {
    local_crs <- paste0("+proj=aeqd +lat_0=", xy[i, "Y"], " +lon_0=", xy[i, "X"],
                        " +datum=WGS84 +units=m")
    st_sfc(st_point(c(0, 0)), crs = local_crs) %>% 
      st_buffer(max_dist_km * 1000, nQuadSegs = 90) %>% 
      st_transform("EPSG:4326") %>% 
      # split circles that cross the antimeridian (e.g. in the Aleutian Islands)
      st_wrap_dateline(options = c("WRAPDATELINE=YES", "DATELINEOFFSET=10"))
  }) %>% 
    do.call(c, .)
  
  lengths(st_intersects(circles, hucs_geom)) == 0
}
