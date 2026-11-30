# rShinyApp/app.R: the R Shiny version

[`rShinyApp/app.R`](../rShinyApp/app.R) re-creates the web page as an R Shiny app in one file. It solves the same LP with GLPK (through the **Rglpk** package) instead of HiGHS, and gives the same cheapest costs for all ten sample alloys.

This guide is shorter than the JavaScript ones. It's most useful once you know [alloy-core.md](alloy-core.md): nearly every R function here is a direct port of a JavaScript function, so this guide concentrates on what's *different*.

```r
shiny::runApp("rShinyApp")     # needs shiny, bslib, ggplot2, DT, jsonlite, Rglpk
```

## The overall approach

The file has four sections, separated by `# ====` banners:

| Section | Lines | Contents |
| --- | --- | --- |
| Sample data | [17–171](../rShinyApp/app.R#L17) | `SAMPLE_INVENTORY`, `SAMPLE_ALLOYS`, `SAMPLE_FURNACE`, generated from `sample-data.js` so the two can't drift by hand-copying |
| Solver core | [173–670](../rShinyApp/app.R#L173) | a port of `alloy-core.js` |
| Display helpers | [672–880](../rShinyApp/app.R#L672) | HTML for the makeup card, ggplot charts, self-checks, JSON in and out |
| UI and Server | [882–end](../rShinyApp/app.R#L882) | the Shiny `ui` layout and the `server` function, then `shinyApp(ui, server)` |

### How Shiny differs from the web page

The web page re-runs one function chain on every change: click Solve, read the inputs, solve, render.

Shiny is **reactive**. You declare what each output *depends on*, and Shiny re-runs only what's affected when an input changes:

```mermaid
flowchart LR
  IN[sidebar inputs<br/>input$alloy, input$meltLbs, …] --> SS[setup_scenario<br/>reactive + debounce 300 ms]
  RV[rv: pins, must-use choices] --> SS
  SS --> SC[scenario]
  SC --> RES[result<br/>solve_scenario]
  RES --> SHOWN[shown<br/>result, or the live preview]
  PV[pin slider / gauge click] --> PREV[preview<br/>debounce 150 ms]
  PREV --> SHOWN
  SHOWN --> OUT[output$recipe, output$gauges,<br/>output$kpis …]
  RES --> WHY[output$why, output$contrib, …]
```

- **`input$x`** is an input's current value.
- **`reactive({ … })`** is a cached computation that re-runs only when something it reads changes.
- **`reactiveValues()`** (`rv` here) holds state the server changes itself: pins, must-use choices, the preview in progress.
- **`observeEvent(input$x, { … })`** runs side effects when something happens, such as "Apply pin".
- **`output$x <- render…({ … })`** produces what's displayed.
- **`debounce(r, ms)`** waits until the inputs stop changing, so typing "180000" doesn't trigger six solves.

## Solver core: what's different from JavaScript

**Building the model as data, not text.** GLPK takes a matrix, not LP text. So the port has a small model builder:

```r
lp_new <- function() { m <- new.env(); m$vars <- list(); m$rows <- list(); m }
lp_var <- function(m, name, obj = 0, lb = 0, ub = Inf) { ... }          # add or extend a variable
lp_row <- function(m, name, coefs, dir, rhs) { ... }                    # coefs: named numeric vector
```

- **A row's coefficients** are a named vector such as `c(M = 1, x_ING = -0.995)`, the R equivalent of the JS `[[coef, var], …]` pairs.
- **`new.env()`** makes a mutable object. Ordinary R lists are copied when you modify them inside a function, but an environment is changed in place.
- **`build_lp`** ([line 342](../rShinyApp/app.R#L342)) creates the same rows with the same names as the JS `buildLP`: `mass`, `min_Si`, `tgt_Mg`, `cap_…`, `grpmin_…`, `costcap`, `devcap`, `stb_…`, and the same modes (`cost`, `target`, `stable`, `elastic`).

**Solving** ([`run_lp`, line 413](../rShinyApp/app.R#L413)) turns the named rows into a sparse matrix (`slam::simple_triplet_matrix`: row index, column index, value) and calls:

```r
Rglpk_solve_LP(obj, mat, dir, rhs, bounds = list(lower = ..., upper = ...), max = FALSE)
```

GLPK's results come back as plain vectors, and `run_lp` renames them:

| GLPK field | Renamed to | Meaning |
| --- | --- | --- |
| `solution` | `x` | variable values |
| `solution_dual` | `d` | reduced costs |
| `auxiliary$primal` | `act` | row activities |
| `auxiliary$dual` | `dual` | row duals |
| `status` | `ok` | true when `status == 0`, i.e. optimal |

**Readable LP text** for the Advanced tab is produced separately by `lp_text(m)`.

**Missing values.** JavaScript has `null`/`undefined` and `??`. R uses `NA` and `NULL`, so the port has small helpers:
- `num(v)` gives a number or `NA`.
- `nz(v, default)` replaces `NA`.
- `` `%||%` `` replaces `NULL`.
- `getk(x, k)` reads a name safely; `x[["missing"]]` is an error on a named vector.

**Data frames.** `prepare` stores the items as a data frame (one row per item), plus a matrix `K` (items × elements) holding the same "element lbs per lb charged" figures as `k[e]` in JS. `parse_result` returns the recipe and chemistry as data frames.

**`marginals` uses consistent names.** It maps the binding row name back to the raw item id before shifting a cap or availability limit, so its savings are correct. The JavaScript version has a bug here; see [alloy-core.md](alloy-core.md#11-marginals-what-relaxing-each-limit-would-save).

## Display helpers

- **`recipe_card_html`** builds the grouped charge makeup as an HTML string, mirroring `recipeCard` in `index.html`. It covers the class bar, heel row, group headers, change column, "new" and dropped items, and the pin summary. Group headers call `Shiny.setInputValue('toggle_group', …)` from JavaScript, which shows up in R as `input$toggle_group`. That's how a click inside custom HTML reaches the server.
- **`gauge_plot`** draws the chemistry gauges with ggplot2. Each element is one row, with positions scaled to that element's own range (`gauge_hi`), the same as the web gauges.
- **`contrib_plot`** draws the 100% stacked contribution bars. A white outline on each segment gives the gaps between items.
- **`run_self_checks`** is 18 checks ported from `alloy-tests.js`, using an independent `recompute_chem`.
- **`scenario_to_json` and `scenario_from_json`** read and write the same JSON format as the web page. R named vectors become JSON arrays by default, so compositions are converted to lists first.

## UI and server

The **UI** is a `bslib::page_sidebar`:
- **Sidebar:** the four numbered setup steps.
- **Main area:** cost figures, the makeup card next to the chemistry card, the contribution card, and a `navset_card_tab` with Why this recipe / Inventory data / Advanced.

**Pins work differently from the web page**, because Shiny plots can't be dragged. You click a gauge, or choose an element and move the "Pin at" slider. That starts a **preview**:

```r
preview_raw <- reactive({ pv <- rv$preview; req(pv); ...solve with the pin, marginals off, reused baseline... })
preview <- debounce(preview_raw, 150)
shown <- reactive({ ...the preview's result when one is active and solvable, else the last solvable one, else result()... })
```

The makeup card and gauges render from `shown()`. That's why they update while you move the slider, while the Why tab still shows the committed result. **Apply pin** copies the preview into `rv$pins`, and **Cancel preview** discards it.

**Inventory pre-assignment** opens a `modalDialog` with a select and a lbs box per item. One observer per item writes the choices into `rv$use` / `rv$qty`, and the `overrides()` reactive turns those into the scenario's `overrides` object, so closing and reopening the dialog keeps your choices.

## Testing it without a browser

The server logic can be driven headlessly with `shiny::testServer`. Source the file, then run:

```r
source("rShinyApp/app.R")
testServer(server, {
  session$setInputs(alloy = "6061", mode = "cost", tol = 5, meltLbs = 180000, heelAlloy = "6063", heelLbs = 20000)
  session$elapse(400)                 # let the debounce fire
  print(result()$result$cost)
})
run_self_checks()                     # the 18 solver checks
```
