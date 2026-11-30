# How this project works: start here

These guides explain the Alloy Maker Simulator's code for someone learning JavaScript web development. Each guide takes one file, explains the overall approach first, then walks through the code block by block. Code excerpts are copied from the files; links like [alloy-core.js:19](../alloy-core.js#L19) jump to the line. Line numbers will drift as the code changes, so search for the function name if a link lands in the wrong place.

## What the app does

A casthouse melts aluminum in a furnace. To make a specific alloy (say AA 6061), it loads the furnace with a *charge*: a mix of primary ingot, hardeners (concentrated additions such as 50% silicon), its own scrap, and purchased scrap. Each material has a price and a chemistry. The question the app answers is:

> Which mix of materials is **cheapest** while still giving a melt whose chemistry is inside the alloy's limits?

That is a *linear programming* (LP) problem. The app writes the problem down as text, hands it to a solver called **HiGHS**, and turns the answer into tables and charts. It also explains the answer: which limits drive the cost, where each element comes from, and what changes if you force ("pin") an element to a particular value.

Everything runs in the browser. There is no server: the solver ships with the page as WebAssembly.

## The files and how they connect

| File | What it is | Guide |
| --- | --- | --- |
| [`index.html`](../index.html) | The page: its layout (HTML) and all the code that reads inputs, calls the solver and draws results | [index-html.md](index-html.md) |
| [`styles.css`](../styles.css) | How the page looks: colours, layout, responsive rules | [styles-css.md](styles-css.md) |
| [`alloy-core.js`](../alloy-core.js) | The "brain": builds the LP, runs HiGHS, interprets the answer, diagnoses failures | [alloy-core.md](alloy-core.md) |
| (the maths) | How the LP model is developed, step by step: variables, linearised chemistry, targets, pins, duals, infeasibility | [lp-model.md](lp-model.md) |
| [`sample-data.js`](../sample-data.js) | The synthetic inventory (50 items), 10 alloys and the furnace | [sample-data.md](sample-data.md) |
| [`alloy-tests.js`](../alloy-tests.js), [`test/run-tests.js`](../test/run-tests.js), [`package.json`](../package.json) | The automated tests and how to run them | [tests.md](tests.md) |
| `highs.js`, `highs.wasm` | The HiGHS solver compiled to WebAssembly (third-party, MIT licence). You use it; you don't edit it | below |
| [`rShinyApp/app.R`](../rShinyApp/app.R) | A separate R Shiny version of the same app | [r-shiny-app.md](r-shiny-app.md) |

```mermaid
flowchart LR
  subgraph Browser page
    HTML[index.html<br/>layout + page script]
    CSS[styles.css]
    CORE[alloy-core.js<br/>AlloyCore]
    DATA[sample-data.js<br/>AlloySample]
    TESTS[alloy-tests.js<br/>AlloyTests]
    HIGHS[highs.js + highs.wasm<br/>Module]
  end
  HTML -- styled by --> CSS
  HTML -- reads inventory, alloys --> DATA
  HTML -- solveScenario --> CORE
  CORE -- LP text --> HIGHS
  HIGHS -- solution --> CORE
  HTML -- Run tests button --> TESTS
  TESTS --> CORE
  subgraph Node.js, npm test
    RUN[test/run-tests.js]
  end
  RUN --> TESTS
  RUN --> CORE
  RUN --> DATA
```

The page loads the scripts in this order ([index.html:101-104](../index.html#L101-L104)):

1. `highs.js` defines a global function `Module`. Calling it downloads `highs.wasm` and returns the solver object.
2. `alloy-core.js` defines the global `AlloyCore`.
3. `sample-data.js` defines the global `AlloySample`.
4. `alloy-tests.js` defines the global `AlloyTests`.
5. The page's own inline script runs last. All four globals exist by then, so it can use them.

## Suggested reading order

1. **This page:** the two primers below.
2. [sample-data.md](sample-data.md): the shape of the data. It's the easiest file, and everything else consumes it.
3. [lp-model.md](lp-model.md): how the optimisation model is built, with worked examples. Read it before or alongside the next one.
4. [alloy-core.md](alloy-core.md): the LP and the solver in code. It's the most important file.
5. [index-html.md](index-html.md): how the page turns inputs into a scenario and results into HTML.
6. [styles-css.md](styles-css.md): how it looks and adapts to screen size.
7. [tests.md](tests.md): how correctness is checked.

## Primer 1: JavaScript you'll meet in this code

The code uses modern JavaScript (ES2020+) heavily and compactly. Here's each feature once, with an example from this project.

**`const` and `let`.** `const x = 1` declares a name that can't be reassigned. `let` declares one that can. The old `var` is never used here.

**Arrow functions.** `const num = v => v * 2` is a short way to write `function num(v) { return v * 2; }`. With one expression after `=>`, its value is returned automatically. With braces, `v => { ... }`, you write `return` yourself.

**Template literals.** Backtick strings can embed values: `` `Item ${it.id}` `` produces `"Item PRI-1020"`. The page builds most of its HTML this way.

**Objects and arrays.** `{ id: 'F1', maxLbs: 200000 }` is an object; `['Si', 'Fe']` is an array. `obj.key` and `obj['key']` both read a property. Use the bracket form when the key is in a variable: `limits[e]`.

**Destructuring.** `const { tr, v } = drag;` pulls `drag.tr` and `drag.v` into two variables. `for (const [id, o] of Object.entries(x))` loops over an object's key–value pairs.

**Spread (`...`).** `{ ...sc, chemPins: {} }` copies every property of `sc` into a new object, then overrides `chemPins`. `[...base, [-1, 'M']]` copies an array and appends to it. This is how the code makes modified copies without changing the original.

**Optional chaining (`?.`) and nullish coalescing (`??`).**
- `it.comp?.[e]` reads `it.comp[e]`, but gives `undefined` instead of crashing when `it.comp` is missing.
- `a ?? b` means "`a`, unless `a` is `null` or `undefined`, then `b`". It differs from `a || b`, which also replaces `0` and `''`. That matters here, because 0 lbs is a real value.

**Array methods.** These replace most loops:
- `xs.map(f)` makes a new array with `f` applied to each item.
- `xs.filter(f)` keeps the items where `f` returns true.
- `xs.reduce((sum, x) => sum + x.lbs, 0)` folds an array into one value (here, a total).
- `xs.find(f)` returns the first match; `xs.some(f)` asks whether anything matches.
- `xs.sort((a, b) => b.lbs - a.lbs)` sorts in place: a negative result puts `a` first.

**`Object.fromEntries` / `Object.entries`.** These convert between objects and arrays of `[key, value]` pairs. `Object.fromEntries(items.map(i => [i.id, i]))` builds a lookup table keyed by id.

**`Set`.** A collection of unique values with fast `has()`, used for "is this row binding?" checks.

**Regular expressions.** `/^min_(.+)$/` matches strings like `min_Si`. The `(.+)` part captures `Si`. `row.match(re)` returns the captures, or `null`.

**The IIFE module pattern.** `alloy-core.js`, `sample-data.js` and `alloy-tests.js` are wrapped as `(function (root) { ... })(globalThis)`. That defines a function and calls it immediately, so the file's variables stay private. At the end, each file publishes one object, in one of two ways:
- In Node.js: `module.exports = api`, so `require('./alloy-core.js')` works.
- In a browser: `root.AlloyCore = api`, which becomes a global variable.

This "works in both" trick is why the same files run in the page and in `npm test`.

**The DOM.** `document.getElementById('alloy')` finds an element by its `id`. The page shortens this to `$('alloy')`. Setting `el.innerHTML = '<b>hi</b>'` replaces an element's contents with new HTML; `el.textContent = 'hi'` sets plain text.

**Events.** `el.addEventListener('click', fn)` runs `fn` when the element is clicked. *Event delegation* means listening on a parent and checking `ev.target` to see what was actually clicked. The page uses it because its result HTML is rebuilt on every solve, which would throw away listeners attached to the old elements.

**Promises and `async`/`await`.** Loading the solver takes time, so `Module(...)` returns a *Promise*: a value that arrives later.
- `await` pauses an `async` function until the value arrives.
- `.then(fn)` runs `fn` when it arrives.

## Primer 2: linear programming in five minutes

An LP has three parts:

1. **Decision variables:** numbers the solver chooses. Here, `x_PRI_1020` = lbs of P1020 ingot to charge, one per inventory item, plus `M` = total lbs of molten metal.
2. **An objective:** one linear formula to minimize. Here, total cost = Σ (price × lbs).
3. **Constraints:** linear inequalities the answer must satisfy, such as "Si must be at most 0.80% of the melt".

"Linear" means variables are only multiplied by constants and added; never multiplied by each other. "Si% ≤ 0.80" is really (Si lbs) / M ≤ 0.0080, a ratio, which isn't linear. The trick used everywhere in this code is to multiply both sides by M:

```
Si lbs ≤ 0.0080 × M     →     Si lbs − 0.0080 × M ≤ 0
```

Now it's linear.

**A tiny example.** Make 100 lbs of metal with at most 0.5% Fe from two materials:
- ingot: $1.30/lb, 0.1% Fe
- scrap: $0.80/lb, 0.9% Fe

```
minimize   1.30·ingot + 0.80·scrap
subject to ingot + scrap = 100                    (mass)
           0.001·ingot + 0.009·scrap ≤ 0.005·100  (Fe ≤ 0.5%)
```

The solver answers ingot = 50, scrap = 50, cost $105. Scrap is cheaper, so the solver uses as much as the Fe limit allows. The Fe limit is **binding**: the answer is pressed right against it. Relaxing a binding limit saves money; relaxing a non-binding one saves nothing.

The solver also reports:
- **Duals (shadow prices):** for each constraint, how much the objective would change if the constraint's limit moved by one unit. Nonzero means binding.
- **Reduced costs:** for each unused item, how much cheaper it would need to be before the solver would start using it.
- **Infeasible:** returned when no answer satisfies every constraint.

All of these show up in the app's "Why this recipe" tab and its infeasibility report.

## `highs.js` and `highs.wasm`

These are [highs-js](https://github.com/lovasoa/highs-js) 1.15.2, copied from the `highs` npm package. `highs.wasm` is the HiGHS C++ solver compiled to WebAssembly, a fast binary format browsers can run. `highs.js` is the generated loader. You use them like this ([index.html:120-122](../index.html#L120-L122)):

```js
highs = await Module({ locateFile: f => new URL(f, document.baseURI).href });
const result = highs.solve(lpText, { presolve: 'on' });
```

`locateFile` tells the loader where to find `highs.wasm` next to the page. The browser loads the `.wasm` file with `fetch`, and `fetch` doesn't work for `file://` URLs. That's why the page must be served over HTTP (`npm run serve`) rather than opened from disk.

## Known issues found while writing these guides

These are described in the relevant guides and were left unfixed:

- **Item-cap and availability savings show $0.** In "Why this recipe", the marginal re-solve stores its adjustment under a sanitized row name but looks it up under the raw item id, so those limits are never actually relaxed. See [alloy-core.md → marginals](alloy-core.md#11-marginals-what-relaxing-each-limit-would-save).
- **Dead code.** `elasticDiagnose` checks for a slack variable named `sF` that `buildLP` never creates.
- **Typo.** The page heading reads "ALloy Maker Simulator" ([index.html:15](../index.html#L15)).
