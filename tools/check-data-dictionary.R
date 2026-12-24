# The v2v package owns the data dictionary. This checks appendices/data-dictionary.qmd against the
# tables the installed package loads: column names and order, R class, counts of missing and distinct
# values, factor levels, and the limits the page gives for numbers, dates, and text length. It does not
# check the prose around the tables, except for the row count where the page says "It has N rows".
#
#   Rscript tools/check-data-dictionary.R
#
# Prints one line per difference and exits 1 when there is any.

suppressMessages(library(v2v))
page <- readLines("appendices/data-dictionary.qmd", encoding = "UTF-8", warn = FALSE)
found <- character()
differs <- function(...) found <<- c(found, paste0(...))
number <- function(x) as.numeric(gsub(",", "", x))

for (table in c("twitch_chat_sample", "twitch_streams_sample", "twitch_channels_sample", "twitch_viewers_sample")) {
  data <- getExportedValue("v2v", table)
  start <- grep(paste0("^## `", table, "`"), page)
  if (length(start) != 1) { differs(table, ": no section on the page"); next }
  end <- c(grep("^## ", page), length(page) + 1)
  rows <- page[start:(min(end[end > start]) - 1)]
  count <- regmatches(rows, regexec("It has ([0-9,]+) rows", rows))
  count <- unlist(lapply(count, `[`, 2))
  count <- count[!is.na(count)]
  if (length(count) && number(count[1]) != nrow(data)) differs(table, ": ", nrow(data), " rows, page says ", count[1])
  rows <- strsplit(grep("^\\| `", rows, value = TRUE), " *\\| *")
  named <- gsub("`", "", vapply(rows, `[`, "", 2))
  if (!identical(named, names(data))) {
    differs(table, ": the page lists ", toString(named), "; the package has ", toString(names(data)))
  }
  for (row in rows[named %in% names(data)]) {
    column <- gsub("`", "", row[2])
    x <- data[[column]]
    says <- row[4]
    at <- paste0(table, "$", column, ": ")
    if (row[3] != class(x)[1]) differs(at, "class ", class(x)[1], ", page says ", row[3])
    missing <- regmatches(says, regexec("([0-9,]+) are `NA`", says))[[1]][2]
    missing <- if (is.na(missing)) 0 else number(missing)
    if (missing != sum(is.na(x))) differs(at, sum(is.na(x)), " missing, page says ", missing)
    distinct <- regmatches(says, regexec("([0-9,]+) distinct", says))[[1]][2]
    if (!is.na(distinct) && number(distinct) != length(unique(x[!is.na(x)]))) {
      differs(at, length(unique(x[!is.na(x)])), " distinct, page says ", distinct)
    }
    shortest <- regmatches(says, regexec("^([0-9,]+) to [0-9,]+ chars", says))[[1]][2]
    if (!is.na(shortest) && number(shortest) != min(nchar(x), na.rm = TRUE)) {
      differs(at, "shortest is ", min(nchar(x), na.rm = TRUE), ", page says ", shortest)
    }
    if (is.factor(x)) {
      n <- regmatches(says, regexec("^([0-9]+) levels", says))[[1]][2]
      named_levels <- gsub("`", "", regmatches(sub(";.*", "", says), gregexpr("`[^`]+`", sub(";.*", "", says)))[[1]])
      if (if (is.na(n)) !identical(named_levels, levels(x)) else number(n) != nlevels(x)) {
        differs(at, "levels ", toString(levels(x)), "; page says ", says)
      }
    }
    if (inherits(x, "POSIXct")) {
      runs <- paste0(paste(format(range(x), "%Y-%m-%d %H:%M", tz = "UTC"), collapse = " to "), " UTC")
      if (says != runs) differs(at, "runs ", runs, ", page says ", says)
    }
    longest <- regmatches(says, regexec("(?:to|up to) ([0-9,]+) chars", says, perl = TRUE))[[1]][2]
    if (!is.na(longest) && number(longest) != max(nchar(x), na.rm = TRUE)) {
      differs(at, "longest is ", max(nchar(x), na.rm = TRUE), ", page says ", longest)
    }
    if (is.numeric(x) && grepl(" to ", says)) {
      limits <- regmatches(says, regexec("^([0-9,]+) to ([0-9,]+)$", says))[[1]][2:3]
      if (anyNA(limits) || any(number(limits) != range(x, na.rm = TRUE))) {
        differs(at, "runs ", paste(format(range(x, na.rm = TRUE), big.mark = ",", scientific = FALSE), collapse = " to "),
                ", page says ", says)
      }
    }
  }
}

if (length(found)) { cat(found, sep = "\n"); quit(status = 1) }
cat("The data dictionary matches v2v", as.character(packageVersion("v2v")), "\n")
