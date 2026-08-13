# toasteR documentation site

A [Quarto](https://quarto.org) website. Source lives here; the rendered site is
written to `../docs/`, which is what GitHub Pages serves.

## Building

```sh
quarto render site        # from the package root
quarto preview site       # live reload while writing
```

Quarto needs no R packages for this — the reference pages are parsed straight
out of `../man/*.Rd`, so the site builds from a bare checkout without toasteR
installed. The only requirement is the `quarto` CLI.

## Layout

| | |
|---|---|
| `index.qmd` | landing page |
| `articles/` | hand-written guides |
| `reference/` | **generated** — do not edit, `_build.R` overwrites it |
| `_build.R` | pre-render hook: `man/*.Rd` → `reference/*.qmd` |
| `_reference-groups.R` | how the reference is grouped, and the drift checks |
| `_post-render.R` | writes `docs/.nojekyll` |
| `styles.scss` | shared by the light and dark themes |

Files beginning with `_` are ignored by Quarto's renderer, which is why the
build scripts can sit alongside the content.

## Adding a function to the docs

1. Document it with roxygen and run `devtools::document()`.
2. Add its topic to a group in `_reference-groups.R`.
3. Add it to the matching `sidebar:` section in `_quarto.yml`.

Skip step 2 or 3 and the render fails with the topic named — the same check
runs in `tests/testthat/test-site.R`, so `devtools::test()` catches it too.

## Publishing

`docs/` is committed, and the repository is configured to serve GitHub Pages
from **branch `main`, folder `/docs`**. So publishing is: render, commit, push.

To move to CI instead, delete `docs/` from the repository, set Pages to build
from GitHub Actions, and use
[`quarto-actions/publish`](https://github.com/quarto-dev/quarto-actions) with
`target: gh-pages`.
