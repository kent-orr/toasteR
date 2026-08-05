# A minimal stand-in for a Shiny session: the proxy functions only ever touch
# `ns()` and `sendCustomMessage()`. The `ns()` prefix lets us assert that
# messages are namespaced correctly inside modules.
fake_session <- function() {
  store <- new.env(parent = emptyenv())
  store$sent <- list()

  list(
    ns = function(id) paste0("mod-", id),
    sendCustomMessage = function(type, message) {
      store$sent[[length(store$sent) + 1L]] <- list(type = type, message = message)
      invisible(NULL)
    },
    sent = function() store$sent
  )
}

last_message <- function(session) {
  sent <- session$sent()
  sent[[length(sent)]]
}
