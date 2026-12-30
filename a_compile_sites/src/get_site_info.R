#' @title Retrieve and clean site metadata for all WQP and NWIS sites in the US
#' and territories
#' 
#' @description
#' Function to retrieve site metadata from the WQP/NWIS using FIPS state codes 
#' and the functions dataRetrieval::whatWQPsites() and dataRetrieval::whatNWISsites().
#' Metadata are filtered to those for surface water sites only.
#' 
#' @param fips_state_code_desc state code description provided at 
#' "https://www.waterqualitydata.us/Codes/statecode?countrycode=US", previously
#' filtered in an existing {target} to map over
#' @param site_source either "WQP" or "NWIS" - indicating which {dataRetrieval} 
#' function to use
#' @param max_tries number of times to try the request before stopping
#' @param retry_wait seconds to wait before trying again, multiplied by the number
#' of failed tries
#' 
#' @returns 
#' Returns a data frame containing site metadata associated with WQP or NWIS
#' surface water sites, or NULL for the "Unspecified" code description, which is
#' not a place that can be requested. For any state or territory, a request that
#' fails (an error, or no response) is tried again, and the function stops with an
#' error if it still fails, so that a server outage cannot silently drop a state
#' from the site list.
#' 
#' @note FIPS code value will only work for US states, for that reason, we use the
#' code descriptions in this function in order to grab for territories, too. This
#'  code is adapted from 'get_site_info()' used in the AquaMatch Harmonize pipeline.
#' 
#' 
get_site_info <- function(fips_state_code_desc, site_source, 
                          max_tries = 4, retry_wait = 30){
  
  if (!site_source %in% c("WQP", "NWIS")) {
    stop("Site source unrecognized. site_source argument must be either 'WQP' or 'NWIS'.")
  }
  
  # "Unspecified" is in the list of code descriptions, but is not a place
  if (fips_state_code_desc == "Unspecified") return(NULL)
  
  # {dataRetrieval} does not recognize the description of the Northern Mariana
  # Islands (the request fails), but does recognize its codes
  state_code <- fips_state_code_desc
  if (fips_state_code_desc == "Northern Mariana Islands") {
    state_code <- if (site_source == "WQP") "US:69" else "MP"
  }
  
  # Choose the request function and make a list of the surface water location
  # types specific to the site source argument
  if (site_source == "WQP") {
    request_sites <- whatWQPsites
    filter_param <- sym("MonitoringLocationTypeName")
    filter_list <- c("Stream: Ditch", "Stream", "Stream: Canal", "Stream: Tidal stream",
                     "River/Stream", "River/Stream Intermittent", "River/Stream Perennial",
                     "River/Stream Ephemeral",
                     "Riverine Impoundment",       
                     "Estuary", 
                     "Lake, Reservoir, Impoundment", "Lake", 
                     "Great Lake", "Reservoir",
                     "Other-Surface Water", "Floodwater Urban",
                     "Pond-Stormwater", "Pond",
                     "Canal Transport", "Canal Drainage", "Canal Irrigation",
                     "Channelized Stream")
    
  } else {
    request_sites <- whatNWISsites
    filter_param <- sym("site_tp_cd")
    # full list of NWIS site types: https://maps.waterdata.usgs.gov/mapper/help/sitetype.html
    filter_list <- c("ES", "LK", "ST", "ST-CA", "ST-DCH")
  }
  
  # Request the sites, and try again if it fails. {dataRetrieval} returns NULL,
  # not an error, when there is no connection or no usable response, so NULL is a
  # failure too. A successful request with no sites is a data frame with 0 rows.
  metadata <- NULL
  
  for (i in seq_len(max_tries)) {
    failure <- "no response"
    metadata <- tryCatch(
      request_sites(statecode = state_code),
      error = function(e) {
        failure <<- conditionMessage(e)
        NULL
      })
    if (!is.null(metadata)) break
    if (i < max_tries) {
      message(site_source, " site request for ", fips_state_code_desc, 
              " failed (try ", i, " of ", max_tries, "): ", failure)
      Sys.sleep(retry_wait * i)
    }
  }
  
  if (is.null(metadata)) {
    stop("The ", site_source, " site request for ", fips_state_code_desc, 
         " failed ", max_tries, " times, so its sites would be missing from the ",
         "site list. Last error: ", failure, 
         ". Check that the service is available and run the pipeline again.")
  }
  
  metadata %>%
    # filter for site types that include surface water
    filter(!!filter_param %in%
             filter_list) %>% 
    # make sure all columns are character for later collation
    mutate(across(everything(),
                  ~ as.character(.))) %>% 
    # add source column
    mutate(source = site_source)
  
}
