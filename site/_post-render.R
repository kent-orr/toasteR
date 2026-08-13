#!/usr/bin/env Rscript
# GitHub Pages runs Jekyll over the published directory unless told not to, and
# Jekyll drops paths beginning with `_`. Quarto only writes this file itself
# when publishing through `quarto publish gh-pages`, so write it here.
file.create(file.path("..", "docs", ".nojekyll"))
