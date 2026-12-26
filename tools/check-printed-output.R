# Runs every R block in the chapters the way a reader does, and compares what R prints with what the book prints.
#
#   Rscript tools/check-printed-output.R          run it from the top of the repository
#
# Each chapter runs in its own fresh R session, inside a project folder that new_portfolio() makes, so a block
# that needs a table no earlier block of its chapter made, or a folder nobody told the reader to open, fails here.
# Two things a reader makes by hand get stand-ins: the message codes of Chapter 11 and the `pilot` table of Chapter 10.
# Blocks that install or publish are skipped. Needs v2v, tidyverse, effectsize, pwr, and irr.

args <- commandArgs(TRUE)
chapters <- c("02", "06", "09", "10", "11", "12", "13", "dict")
source_of <- function(ch) if (ch == "dict") "appendices/data-dictionary.qmd" else sprintf("chapters/chapter%s.qmd", ch)
skip <- "install_github|install\\.packages|deploy_portfolio"
pattern_only <- "aes\\(x = \\.\\.\\."          # Chapter 12's skeleton, with blanks to fill in
no_match_needed <- "coder_a"                     # Chapter 10's kappa example: its codes are not in the package

blocks_of <- function(file) {
  x <- readLines(file, encoding = "UTF-8", warn = FALSE)
  fence <- grep("^`{3,}", x)
  out <- list(); i <- 1
  while (i < length(fence)) {
    ticks <- sub("^(`+).*", "\\1", x[fence[i]])
    j <- i + 1
    while (j < length(fence) && !grepl(paste0("^", ticks, "`*\\s*$"), x[fence[j]])) j <- j + 1
    a <- fence[i]; b <- fence[j]
    out[[length(out) + 1]] <- list(line = a, tag = sub("^`+", "", x[a]), text = if (b > a + 1) x[(a + 1):(b - 1)] else character(), end = b)
    i <- j + 1
  }
  for (k in seq_along(out)) {   # what the book prints right after a block: a plain block, or a typed table
    out[[k]]$printed <- character()
    if (!is_r(out[[k]]$tag)) next
    rest <- x[-seq_len(out[[k]]$end)]; first <- which(nzchar(trimws(rest)))[1]
    if (is.na(first)) next
    if (k < length(out) && out[[k + 1]]$line == out[[k]]$end + first && out[[k + 1]]$tag == "") out[[k]]$printed <- out[[k + 1]]$text
    if (startsWith(rest[first], "|")) {
      rows <- rest[first:length(rest)]; rows <- rows[cumsum(!startsWith(rows, "|")) == 0]
      out[[k]]$printed <- rows[!grepl("^\\|[ :|-]+$", rows)]; out[[k]]$table <- TRUE
    }
  }
  out
}

is_r <- function(tag) grepl("^(r|\\{+\\s*r([ ,}].*)?)$", tag)   # r, {r}, {r label}, and {{r}}

squash <- function(s) trimws(gsub("\\s+", " ", s))
# One printed line agrees with one line from R. A line cut with an ellipsis has to agree up to its last whole value.
agrees <- function(book, r) {
  b <- squash(book); r <- squash(r)
  if (b == r) return(TRUE)
  if (grepl("viewer_1", b)) return(startsWith(r, "$ sender"))     # account names are replaced for print
  if (!grepl("…$", b)) return(FALSE)
  stem <- sub(",?\\s*\"?[^,]*…$", "", b)
  nchar(stem) > 12 && startsWith(r, stem)
}

compare <- function(printed, actual) {
  actual <- actual[nzchar(trimws(actual))]; bad <- character(); at <- 0; whole <- FALSE
  for (p in printed[nzchar(trimws(printed))]) {   # each line is looked for below the one before it
    hit <- which(vapply(actual, function(a) agrees(p, a), logical(1))); hit <- hit[hit > at][1]
    if (is.na(hit)) { bad <- c(bad, paste("R does not print:", p)); next }
    if (at > 0 && hit > at + 1) bad <- c(bad, paste("the book leaves out:", actual[(at + 1):(hit - 1)]))
    if (hit == 1) whole <- TRUE
    at <- hit
  }
  # A block that starts at R's first line has to go on to R's last. One that starts lower is an excerpt.
  if (whole && at < length(actual)) bad <- c(bad, paste("the book leaves out:", actual[(at + 1):length(actual)]))
  bad
}

run_chapter <- function(ch, book) {
  options(width = 80); pdf(NULL)
  # stand-ins, made without touching the reader's session
  local({
    `%>%` <- magrittr::`%>%`
    set.seed(409)
    s <- v2v::twitch_chat() %>% dplyr::group_by(channel) %>% dplyr::slice_sample(n = 30) %>% dplyr::ungroup()
    readr::write_csv(data.frame(id = s$id, message_target = ifelse(grepl("@", s$message), "directed", "broadcast")),
                     file.path(Sys.getenv("CHECK_PROJECT"), "data/derived/message_target_codes.csv"))
  })
  if (ch == "10") assign("pilot", data.frame(coder_a = rep(0:1, 50), coder_b = rep(c(0, 1, 1, 1), 25)), globalenv())
  bad <- 0; ran <- 0; compared <- 0
  say <- function(b, ...) { cat(sprintf("%s:%d ", source_of(ch), b$line), ..., "\n", sep = ""); bad <<- bad + 1 }
  for (b in blocks_of(file.path(book, source_of(ch)))) {
    if (!is_r(b$tag)) {
      # the one printed block with no code above it: Chapter 11's final look at the table, before the codes are joined
      if (b$tag == "" && any(grepl("^\\$ viewer_band", b$text))) {
        real <- capture.output(dplyr::glimpse(dplyr::select(get("analysis", globalenv()), -message_target)))
        real <- sub("^\\$ id( +)<dbl>", "$ id\\1<int>", real)
        for (m in compare(b$text, real)) say(b, m)
        compared <- compared + 1
      }
      next
    }
    code <- b$text
    if (any(grepl(skip, code)) || any(grepl(pattern_only, code))) next
    actual <- character(); err <- NULL
    for (e in as.list(parse(text = code, encoding = "UTF-8"))) {
      actual <- c(actual, tryCatch(capture.output({
        v <- suppressWarnings(suppressMessages(withVisible(eval(e, globalenv()))))
        if (v$visible) { if (inherits(v$value, "ggplot")) ggplot2::ggplotGrob(v$value) else if (inherits(v$value, "knitr_kable"))
          cat(gsub("<[^>]+>", "", gsub("</t[dh]>\\s*(\n\\s*)?<t[dh][^>]*>", "|", paste(v$value, collapse = "\n"))), sep = "\n") else print(v$value) }
      }), error = function(x) { err <<- conditionMessage(x); character() }))
      if (!is.null(err)) break
    }
    ran <- ran + 1
    if (!is.null(err)) { say(b, "stops with an error: ", substr(gsub("\n", " ", err), 1, 160)); next }
    if (!length(b$printed) || any(grepl(no_match_needed, code))) next
    compared <- compared + 1
    if (isTRUE(b$table)) {
      cells <- function(s) squash(gsub("\\s*\\|\\s*", "|", gsub("^\\||\\|$", "", trimws(s))))
      real <- cells(actual); real <- real[grepl("|", real, fixed = TRUE)]
      for (m in compare(cells(b$printed), real)) say(b, m)
    } else for (m in compare(b$printed, actual)) say(b, m)
  }
  cat(sprintf("%s: %d blocks ran, %d printed results compared, %d problems\n", source_of(ch), ran, compared, bad))
  quit(status = min(bad, 1))
}

if (length(args) == 3 && args[1] == "--chapter") {
  setwd(Sys.getenv("CHECK_PROJECT")); run_chapter(args[2], args[3])
} else {
  book <- normalizePath(".", "/"); me <- file.path(book, "tools/check-printed-output.R")
  # Chapter 14's blocks sit inside a sample report, which the chapter shows and does not run.
  has_r <- sub("^chapter(..)\\.qmd$", "\\1", Filter(function(f) any(is_r(sub("^`{3,}", "", grep("^`{3,}", readLines(file.path("chapters", f), encoding = "UTF-8", warn = FALSE), value = TRUE)))), list.files("chapters", "^chapter..\\.qmd$")))
  left_out <- setdiff(has_r, c(chapters, "14"))
  if (length(left_out)) { cat("FAIL: add to `chapters` at the top of this script:", left_out, "\n"); quit(status = 1) }
  work <- tempfile("printed-output-"); dir.create(work)
  project <- file.path(work, "twitch-portfolio")
  suppressMessages(v2v::new_portfolio(project))
  Sys.setenv(CHECK_PROJECT = normalizePath(project, "/"), R_LIBS = paste(.libPaths(), collapse = .Platform$path.sep))
  status <- vapply(chapters, function(ch) system2(file.path(R.home("bin"), "Rscript"), shQuote(c(me, "--chapter", ch, book))), numeric(1))
  unlink(work, recursive = TRUE)
  if (any(status != 0)) { cat("FAIL: fix the lines above, or the text around them.\n"); quit(status = 1) }
  cat("PASS: every block runs in a fresh session, and every printed result matches.\n")
}
