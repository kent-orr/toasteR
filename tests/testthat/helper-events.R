# A single well-formed event, used wherever a test needs some events but does
# not care what they are. UTC throughout so assertions on the serialized form do
# not depend on the machine's timezone.
one_event <- function() {
  data.frame(
    id    = "a",
    title = "Kickoff",
    start = as.POSIXct("2026-08-05 09:00:00", tz = "UTC"),
    end   = as.POSIXct("2026-08-05 10:00:00", tz = "UTC"),
    stringsAsFactors = FALSE
  )
}
