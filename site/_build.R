#!/usr/bin/env Rscript
# Generate site/reference/ from man/*.Rd.
#
# Run as a Quarto pre-render script (see _quarto.yml), so `quarto render site`
# always documents the .Rd files as they stand. Working directory is site/.
#
# Nothing here needs toasteR installed: the .Rd files are parsed straight from
# man/, so the site can be built from a bare checkout.

pkg_root <- normalizePath("..")
man_dir <- file.path(pkg_root, "man")
out_dir <- "reference"

source("_reference-groups.R")  # reference_groups, check_reference_groups()

stopifnot(dir.exists(man_dir))
unlink(out_dir, recursive = TRUE)
dir.create(out_dir, showWarnings = FALSE)

# Applies to every page in reference/. `body-classes` is what styles.scss keys
# the monospace topic titles off, so it has to be written here rather than in
# the (regenerated) pages themselves.
writeLines(c("body-classes: reference-page", "toc-depth: 2"),
           file.path(out_dir, "_metadata.yml"))

# ---- topics --------------------------------------------------------------

rd_files <- sort(list.files(man_dir, pattern = "\\.Rd$", full.names = TRUE))

rd_tag <- function(rd, tag) {
  keep <- vapply(rd, function(x) identical(attr(x, "Rd_tag"), tag), logical(1))
  vapply(rd[keep], function(x) trimws(paste(unlist(x), collapse = "")), character(1))
}

topics <- lapply(rd_files, function(f) {
  rd <- tools::parse_Rd(f)
  list(
    file    = f,
    name    = sub("\\.Rd$", "", basename(f)),
    aliases = rd_tag(rd, "\\alias"),
    title   = rd_tag(rd, "\\title")[[1]],
    usage   = paste(rd_tag(rd, "\\usage"), collapse = "\n"),
    keywords = rd_tag(rd, "\\keyword")
  )
})
names(topics) <- vapply(topics, `[[`, character(1), "name")

# alias -> topic page, for resolving \link[=alias]{}. unname() on the outer list
# keeps unlist() from prefixing every alias with its topic name.
alias_page <- unlist(unname(lapply(
  topics,
  function(t) stats::setNames(rep(t$name, length(t$aliases)), t$aliases)
)))

# ---- link rewriting ------------------------------------------------------

base_pkgs <- rownames(utils::installed.packages(priority = "base"))

# Which package owns a topic we could not find locally? Used only to build an
# rdrr.io URL, so a miss is a dropped link and not an error.
owner_pkg <- local({
  cache <- new.env(parent = emptyenv())
  function(topic) {
    if (!is.null(cache[[topic]])) return(cache[[topic]])
    paths <- tryCatch(
      as.character(do.call(utils::help, list(topic, help_type = "text", try.all.packages = FALSE))),
      error = function(e) character()
    )
    pkg <- if (length(paths)) basename(dirname(dirname(paths[[1]]))) else NA_character_
    assign(topic, pkg, envir = cache)
    pkg
  }
})

topic_url <- function(pkg, topic) {
  if (pkg %in% base_pkgs) {
    sprintf("https://rdrr.io/r/%s/%s.html", pkg, topic)
  } else {
    sprintf("https://rdrr.io/cran/%s/man/%s.html", pkg, topic)
  }
}

unresolved <- character()

# \link[=topic]{text} and \link{topic} point inside this package when the topic
# is one of ours, and out to rdrr.io when it is not (roxygen writes [=OlsonNames]
# for base topics too).
rewrite_local <- function(topic, text) {
  page <- unname(alias_page[topic])
  if (!is.na(page)) return(sprintf("\\href{%s.html}{%s}", page, text))
  pkg <- owner_pkg(topic)
  if (is.na(pkg)) {
    unresolved <<- c(unresolved, topic)
    return(sprintf("\\code{%s}", text))
  }
  sprintf("\\href{%s}{%s}", topic_url(pkg, topic), text)
}

rewrite_links <- function(txt) {
  # \link[pkg:topic]{text}
  txt <- gsub_fun(txt, "\\\\link\\[([^]:=]+):([^]]+)\\]\\{([^{}]*)\\}", function(m) {
    sprintf("\\href{%s}{%s}", topic_url(m[2], m[3]), m[4])
  })
  # \link[pkg]{topic}
  txt <- gsub_fun(txt, "\\\\link\\[([^]:=]+)\\]\\{([^{}]*)\\}", function(m) {
    sprintf("\\href{%s}{%s}", topic_url(m[2], m[3]), m[3])
  })
  # \link[=topic]{text}
  txt <- gsub_fun(txt, "\\\\link\\[=([^]]+)\\]\\{([^{}]*)\\}", function(m) rewrite_local(m[2], m[3]))
  # \link{topic}
  txt <- gsub_fun(txt, "\\\\link\\{([^{}]*)\\}", function(m) rewrite_local(m[2], m[2]))
  txt
}

# gsub() with a function replacement, so each match can be resolved separately.
# `f` is handed c(whole_match, group1, group2, ...). Replacements never contain
# `\link`, so working left to right always terminates.
gsub_fun <- function(txt, pattern, f) {
  repeat {
    m <- regexec(pattern, txt, perl = TRUE)[[1]]
    if (m[[1]] == -1L) break
    len <- attr(m, "match.length")
    txt <- paste0(
      substr(txt, 1L, m[[1]] - 1L),
      f(substring(txt, m, m + len - 1L)),
      substring(txt, m[[1]] + len[[1]])
    )
  }
  txt
}

# ---- Rd -> qmd -----------------------------------------------------------

# Rd2HTML emits a full page; we want the <main> body, minus the
# "topic {pkg} R Documentation" banner, with headings demoted one level so the
# YAML title is the only h1.
rd_body_html <- function(rd_file) {
  txt <- paste(readLines(rd_file, warn = FALSE), collapse = "\n")
  patched <- tempfile(fileext = ".Rd")
  writeLines(rewrite_links(txt), patched)

  html_file <- tempfile(fileext = ".html")
  tools::Rd2HTML(tools::parse_Rd(patched), html_file, package = "toasteR", stages = "render")
  html <- paste(readLines(html_file, warn = FALSE), collapse = "\n")

  body <- sub("(?s).*?<main>", "", html, perl = TRUE)
  body <- sub("(?s)</main>.*", "", body, perl = TRUE)
  body <- sub("(?s)<table style=\"width: 100%;\">.*?</table>", "", body, perl = TRUE)
  body <- sub("(?s)<h2>.*?</h2>", "", body, perl = TRUE)
  # "[Package toasteR version x.y.z]" — read off whatever copy happens to be
  # installed, so it is worse than no version at all.
  body <- sub("(?s)<hr\\s*/?>\\s*<div style=\"text-align: center;\">.*", "", body, perl = TRUE)

  body <- gsub("<(/?)h3([ >])", "<\\1h2\\2", body)
  body <- gsub("<(/?)h4([ >])", "<\\1h3\\2", body)

  # Rd2HTML anchors each argument name as <code id="value">. Nothing links to
  # those, and an argument called `value` collides with the id Quarto gives the
  # Value section.
  body <- gsub("<code id=\"[^\"]*\"", "<code", body)

  trimws(body)
}

html_to_md <- function(html) {
  infile <- tempfile(fileext = ".html")
  writeLines(html, infile)
  md <- system2(
    "quarto",
    # -smart writes real — and ' characters instead of --- and \', which keeps
    # the generated markdown readable when someone opens it.
    c("pandoc", "-f", "html", "-t", "markdown-simple_tables-multiline_tables-smart",
      "--markdown-headings=atx", "--columns=90", shQuote(infile)),
    stdout = TRUE
  )
  md <- paste(md, collapse = "\n")
  # Rd2HTML labels example/usage blocks `language-R`; lowercase it so Quarto's
  # R highlighting and copy button kick in.
  md <- gsub("^``` +R$", "``` r", md, perl = TRUE)
  md <- gsub("\n``` +R\n", "\n``` r\n", md)
  trimws(md)
}

yaml_str <- function(x) paste0('"', gsub('"', '\\\\"', x), '"')

for (t in topics) {
  heading <- if (length(t$usage) && nzchar(t$usage)) paste0(t$aliases[[1]], "()") else t$aliases[[1]]
  if (t$name == "toasteR-package") heading <- "toasteR"

  body <- html_to_md(rd_body_html(t$file))
  qmd <- c(
    "---",
    paste0("title: ", yaml_str(heading)),
    paste0("subtitle: ", yaml_str(t$title)),
    "---",
    "",
    body,
    ""
  )
  writeLines(qmd, file.path(out_dir, paste0(t$name, ".qmd")))
}

if (length(unresolved)) {
  message("[_build.R] unresolved \\link targets: ", paste(unique(unresolved), collapse = ", "))
}

# ---- reference index -----------------------------------------------------

# Fail the render rather than publish a reference that has quietly fallen
# behind the package. tests/testthat/test-site.R checks the same invariants.
problems <- check_reference_groups(pkg_root)
if (length(problems)) {
  stop("the site is out of step with the package:\n  - ", paste(problems, collapse = "\n  - "),
       call. = FALSE)
}

index <- c(
  "---",
  'title: "Function reference"',
  'subtitle: "Every exported function in toasteR."',
  # Overrides reference/_metadata.yml: this page's title is prose, not a
  # function name.
  'body-classes: "reference-index"',
  "---",
  ""
)
for (g in reference_groups) {
  index <- c(index, paste("##", g$title), "")
  if (!is.null(g$desc)) index <- c(index, g$desc, "")
  index <- c(index, "| | |", "|---|---|")
  for (nm in g$topics) {
    t <- topics[[nm]]
    label <- if (nm == "toasteR-package") "toasteR" else paste0(t$aliases[[1]], "()")
    index <- c(index, sprintf("| [`%s`](%s.html) | %s |", label, nm, t$title))
  }
  index <- c(index, "")
}
writeLines(index, file.path(out_dir, "index.qmd"))

message("[_build.R] wrote ", length(topics), " reference pages")
