# index.html: the page and its script

[`index.html`](../index.html) has two jobs:

1. **Structure (HTML).** The sidebar inputs, the empty containers results get drawn into, the tabs, and the inventory drawer.
2. **Behaviour (JavaScript).** One inline `<script>` at the bottom reads the inputs, builds a scenario, calls `AlloyCore.solveScenario`, and writes the results into the page as HTML.

The page does no maths itself; that all lives in [alloy-core.js](alloy-core.md). It's the "view and controller": inputs in, pictures out.

## The overall approach

**Render by rebuilding.** After every solve, the page regenerates the whole results area as one HTML string, built with template literals, and assigns it to `innerHTML`. There's no framework (no React or Vue). This keeps the code short, and the cost is small because a re-render happens at most a few times per second.

Rebuilding the HTML destroys any event listeners attached to the old elements. So the page uses **event delegation**: it listens once on the stable parent `#out`, and checks what was clicked (`ev.target.closest('.gtog')`).

**One flow for every change.** Almost every input ends up clicking the Solve button in code (`$('solve').click()`), so there is exactly one path from "something changed" to "results drawn":

```mermaid
flowchart LR
  I[any input change] --> S[Solve button click]
  S --> C[currentScenario<br/>read every input]
  C --> J[fillJson<br/>Advanced tab]
  C --> V[solve]
  V --> R[AlloyCore.solveScenario]
  R --> D[render<br/>KPIs, makeup, gauges,<br/>contribution, why]
  R --> M[showMix<br/>sidebar mix status]
```

Dragging a chemistry dot is the one exception: it runs a lighter *preview* solve while you drag, and the full solve when you let go.

---

## Part 1: the HTML structure

### `<head>`

Source: [lines 3–11](../index.html#L3-L11)

```html
<meta name="viewport" content="width=device-width, initial-scale=1">
<link href="https://fonts.googleapis.com/css2?family=IBM+Plex+Sans:wght@400;500;600;700&display=swap" rel="stylesheet">
<link rel="stylesheet" href="styles.css?v=0.5.0">
<script>new MutationObserver(()=>{ ...label .stack cells... }).observe(document,{childList:true,subtree:true})</script>
```

- **`viewport`** makes phones render the page at their real width instead of zooming out a desktop layout.
- **The font link** loads IBM Plex Sans from Google Fonts. If it fails to load, the CSS falls back to the system font.
- **`?v=0.5.0`** is a *cache buster*. Browsers cache files by URL, so changing the version makes them fetch the new `styles.css`. It must be bumped together with the script tags and `VERSION` in `alloy-core.js`.
- **The `MutationObserver` one-liner** supports the phone layout. On narrow screens, tables with class `stack` turn each row into a vertical card (see [styles-css.md](styles-css.md#responsive-tables-the-stack-pattern)), and each cell needs its column name as a label. The observer runs whenever the page's HTML changes. For every `.stack` cell without a label, it finds the matching header text and stores it as `data-l="Cost"`, which the CSS then displays. It works automatically, even for tables created later by `innerHTML`.

### The layout

Source: [lines 13–96](../index.html#L13-L96)

```
.band                     page-width container
├── header.top            title and subtitle
├── .app                  two-column grid: sidebar | results
│   ├── aside.side        setup sidebar (sticky on wide screens)
│   │   ├── .solvebar     Solve button and status text
│   │   ├── section.step  1 Target: alloy, objective, cost tolerance
│   │   ├── section.step  2 Furnace and heel: melt weight, heel alloy and lbs, heel chemistry
│   │   ├── section.step  3 Melt mix limits: table filled by script
│   │   └── section.step  4 Inventory: summary, "Pre-assign items…" button, conflict badge
│   └── main.results
│       ├── #out          everything the solver produces is drawn here
│       ├── .tabs         Why this recipe | Inventory data | Advanced
│       └── three tabpanel sections; only one is visible at a time
└── dialog#invDrawer      the slide-in inventory pre-assignment panel
```

Points worth learning:

- **Empty containers.** Elements like `<select id="alloy"></select>`, `<tbody id="mixRows"></tbody>` and `<div id="out"></div>` are empty in the HTML. The script fills them from the data, so adding an alloy to `sample-data.js` adds it to the dropdown with no HTML change.
- **The Objective dropdown** lists "Cheapest only" first, so it's selected when the page loads ([lines 25–29](../index.html#L25-L29)). "Cheapest, then closest to target" is the second option. **Cost tolerance** defaults to 5%.
- **Accessibility attributes:**
  - `aria-label` names regions for screen readers.
  - `role="status"` makes the status text announce itself.
  - `role="tab"`, `aria-selected` and `aria-controls` describe the tab widget.
  - `aria-live="polite"` announces conflict messages.
- **`hidden`** on an element hides it. The script toggles `el.hidden = true/false`.
- **`<details><summary>`** is a built-in collapsible section (heel chemistry) and needs no script.
- **`<dialog>`** is a built-in modal. `dialog.showModal()` opens it with a dimmed backdrop and Esc-to-close.

### Loading the scripts

Source: [lines 98–105](../index.html#L98-L105)

```html
<script>addEventListener('error', e => { ... 'Page error: ' + e.message + ' (try a hard reload)' ... });</script>
<script src="highs.js?v=0.5.0"></script>
<script src="alloy-core.js?v=0.5.0"></script>
<script src="sample-data.js?v=0.5.0"></script>
<script src="alloy-tests.js?v=0.5.0"></script>
<script> { ...the page script... } </script>
```

- **The first script installs a global error handler.** If anything crashes during start-up, the status line shows the error instead of staying stuck on "Loading HiGHS…" forever. That's exactly what happened once when a browser served a stale cached `alloy-core.js`.
- **Scripts at the bottom of `<body>` run in order, after the HTML above them exists.** By the time the page script runs, `Module`, `AlloyCore`, `AlloySample` and `AlloyTests` are all defined.

---

## Part 2: the page script, block by block

The whole script sits inside `{ ... }` ([line 106](../index.html#L106)), a *block*. Variables declared with `const` and `let` inside it are invisible outside, so they can't clash with the globals from the other scripts.

### Helpers and state

Source: [lines 107–118](../index.html#L107-L118)

```js
const $ = id => document.getElementById(id);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const lbs = v => Math.round(v).toLocaleString('en-US');      // 180000 → "180,000"
const usd = v => '$' + Math.round(v).toLocaleString('en-US'); // → "$132,240"
const wt = v => v === null || v === undefined ? '—' : (+v).toFixed(3);  // 0.62 → "0.620"
let highs = null, scenario = null, last = null;
const S = AlloySample, Core = AlloyCore;
```

- **`$`** is a shortcut name, not jQuery.
- **`esc`** matters. Any text inserted into HTML (item names, error messages, pasted JSON) must have `<`, `>`, `&` and quotes escaped. Otherwise a name like `<b>` would become markup, or worse, a `<script>`. The replacement function looks each character up in a small object. Every template below wraps text in `esc(...)`.
- **State:**
  - `highs` holds the solver once it loads.
  - `scenario` is the last scenario solved.
  - `last` holds the last `{ out, sc }`, which the drag code reuses.
- **First UI fill:** the alloy dropdown is built from `S.alloys`, and 6061 is selected.

### Loading the solver

Source: [lines 120–128](../index.html#L120-L128)

```js
async function initHighs() {
  highs = await Module({ locateFile: f => new URL(f, document.baseURI).href });
}
function safeSolve(sc, opts) {
  try { return Core.solveScenario(highs, sc, opts); }
  catch (e) { return initHighs().then(() => Core.solveScenario(highs, sc, opts)); }
}
```

`Module` (from `highs.js`) downloads `highs.wasm`, and `locateFile` turns its bare file name into a full URL next to the page. `safeSolve` covers a rare problem: after an internal exception, HiGHS can be left in a broken state. So on any error, it reloads the solver once and tries again. It may return either a result or a Promise; `solve` uses `await`, which handles both.

### `gauge(c, bindingRows, was)`: one chemistry gauge

Source: [lines 130–142](../index.html#L130-L142)

This returns the HTML for one element's row: name, track, value.

```js
const hi = Math.max(c.max ?? 0, c.target ?? 0, c.pct, c.min ?? 0) * 1.25 || 1;
const pos = v => Math.max(0, Math.min(100, v / hi * 100));
```

- **The scale.** Each gauge has its own scale, running from 0 to 25% beyond its largest value. `pos` converts a wt% to a left position in %, clamped to 0–100.
- **`.rng`** is the spec band, from min to max.
- **`.tgt`** is the target tick.
- **`.was`** is a hollow marker at the unpinned value. It's drawn only when something is pinned, this element isn't, and it moved.
- **`.dot`** is a real `<button>`, so keyboard users can focus it and press the arrow keys.
- **Classes `bind` and `pin`** colour the dot red (at a limit) or ring it blue (pinned).
- **Stored values.** `data-el`, `data-hi` and `data-v` keep the element, scale and value on the track, where the drag code reads them back through `tr.dataset`.

### Charge makeup card

Source: [lines 144–205](../index.html#L144-L205)

```js
const GROUPS = [['primary', 'Primary'], ['hardener', 'Hardeners'], ['internal_scrap', 'Internal scrap'], ['purchased_scrap', 'Purchased scrap']];
let collapsed = new Set();
try { collapsed = new Set(JSON.parse(localStorage.getItem('alloy.collapsed') || '[]')); } catch {}
```

- **`GROUPS`** fixes the display order of the melt classes.
- **`collapsed`** is the set of groups the user has folded. It's saved in `localStorage`, the browser's small per-site key-value store, so it survives a reload. The `try/catch` matters, because storage can be blocked, for example in private windows, and the page must still work.

Small formatters:

```js
const sgn = (v, f) => { const t = f(Math.abs(v)); return (/[1-9]/.test(t) ? (v > 0 ? '+' : '−') : '') + t; };
const delta = d => Math.abs(d) < 0.5 ? '<span class="tag">—</span>' : `<span class="chg">${d > 0 ? '▲' : '▼'} ${sgn(d, lbs)}</span>`;
```

- **`sgn`** formats a signed number, but adds no sign when the formatted text has no nonzero digit. That avoids showing "−$0".
- **`delta`** draws ▲/▼ arrows, so direction isn't shown by colour alone.

`recipeCard(out, sc, note)` builds the card in stages:

1. **Pin changes.** `chg` becomes a lookup of pin changes by item id, or `null` when nothing is pinned. That decides whether the "Change vs unpinned" column exists.
2. **Limit text.** `limTxt(key)` writes " · limit ≤ 30%" for a group with a melt mix limit, with "at limit" when that limit is binding.
3. **Grouping.** For each group it computes lbs, cost, recovered metal, lbs change, and `gone`: items the pin removed.
4. **Class bar.** Each group is an `<i>` element with `flex: <lbs>`, so the widths come out proportional to lbs.
5. **Item rows.** Each shows name, tags ("must use", "new", "all available used"), a small share bar, numbers, and the change. `goneRow` draws struck-through rows for dropped items.
6. **Group header rows.** Each has a `<button class="gtog">` to collapse it, and the group's totals.
7. **Extra rows.** A heel row on top, an "All scrap" footer under purchased scrap, and a total row (`<tfoot>`).
8. **Pin summary.** The `.pinsum` box: "Pins: +$1,162 (+0.88%) vs unpinned. Biggest changes: …", using `topMovers`, which sorts the changes by the size of their cost effect.

Collapsing uses delegation on `#out`:

```js
$('out').addEventListener('click', ev => {
  const b = ev.target.closest('.gtog'); if (!b) return;
  ...toggle the set, save it, flip aria-expanded, hide or show that group's rows...
});
```

`closest('.gtog')` walks up from the clicked element. That way a click on the caret or swatch inside the button still counts as a click on the button.

### Element contribution chart

Source: [lines 207–249](../index.html#L207-L249)

This draws a 100% stacked bar per element using only `<div>`s and CSS flexbox; no chart library is involved.

```js
const parts = c.contrib.filter(x => x.lbs > 1e-9).map(x => ({ ...x, cls: ..., share: total ? x.lbs / total * 100 : 0 }))
  .filter(x => x.share >= 0.05)
  .sort((a, b) => (order[a.cls] - order[b.cls]) || (b.lbs - a.lbs));
```

1. **Shares.** For each element, every source's lbs (from `chem[].contrib`) is turned into a share of that element's total.
2. **Trace filter.** Shares under 0.05% are dropped, so a sliver doesn't add an empty gap.
3. **Sorting.** Sources are sorted by class order, then by size. `a || b` in a comparator means "sort by `a`, and break ties with `b`".

Each bar is `<div class="cbar">` holding one `<i>` per source, with `style="--f:42.5;--c:var(--s-primary)"`. Those are *CSS custom properties* set inline: the CSS uses `flex: var(--f)` for the height share and `background: var(--c)` for the colour. A `role="img"` with an `aria-label` describes each bar in words, and a `<details>` table gives the same numbers as text.

**Tooltip.** `contribTip` builds a floating `.ctip` box listing every source for the hovered bar, and positions it with `getBoundingClientRect()` (an element's position on screen). It also adds a class to fade the other bars. Four delegated listeners cover the mouse (`pointerover` / `pointerout`) and the keyboard (`focusin` / `focusout`, since bars have `tabindex="0"`).

### `render(out, sc)`: draw a result

Source: [lines 251–307](../index.html#L251-L307)

It handles three situations:

- **`invalid`:** a red box listing the validation errors, and the LP models panel is cleared.
- **`infeasible`:** a "No in-spec charge exists" box with the diagnosis:
  - pins or must-use items as the cause
  - melt mix conflicts
  - the off-spec relaxation list
  - the inventory relaxation list
- **`optimal`:** the full results:
  - the **KPI strip**: cost, $/lb of melt, melt lbs, charged lbs, must-use premium, solve time
  - the **makeup card** (`recipeCard`) and the **chemistry card**: legend, pin bar with cost change in $, % and $/lb, pin warnings, and one `gauge()` per element
  - the **contribution card**
  - the **Why this recipe** tab: binding constraints and savings first, unused inventory and "enters below" prices second

  In every case, `showModels(out)` fills the Advanced tab's **LP models** panel (see below).

`last = { out, sc }` is saved, so the drag code can reuse the baseline without re-solving.

### Setup sidebar wiring

Source: [lines 309–378](../index.html#L309-L378)

**Furnace and heel.**
- The furnace sentence, the heel alloy dropdown (including "Empty furnace"), and the melt weight with min/max limits come from `S.furnaces[0]`.
- `fillHeelChem()` fills the nine heel chemistry boxes from the chosen heel alloy, using `Core.heelChemFromAlloy`.
- Choosing "Empty furnace" sets the heel weight to 0.

**Inventory rows.** One `<tr>` per item is written into the drawer's table. Each has a Use `<select>` (Optimizer decides / Must use, at least / Must use, exactly / Exclude) and a lbs `<input>`.

```js
function readMandates() {
  ...for each .use select: enable the lbs box only for min/lock, style the row, build the override...
  $('invSum').textContent = `Inventory: ${S.inventory.length} items, ...`;
  return ov;          // e.g. { 'SCR-UBC': { lockLbs: 20000 }, 'SCR-MIX6': { exclude: true } }
}
```

`CSS.escape(id)` makes an id safe to use inside a CSS selector. Picking "must use" with an empty lbs box fills in 5,000 as a starting value.

**Melt mix limits.** The three table rows are generated from `Core.CLASS_GROUPS`. `readMix()` turns the inputs into `{ primary: { min, max }, ... }`, treating a blank max as 100.

**`showMix(out)`** runs after every solve. It:
1. clears the old highlights
2. writes each group's "Now" share
3. lists each conflict sentence with an "in inventory" link
4. adds the red `conf` class to the limit's row and input, and to each blamed inventory row, with a "Conflicts with …" tag
5. updates the red "N items in conflict" badge

### `currentScenario()`: read every input

Source: [lines 380–390](../index.html#L380-L390)

```js
const sc = S.scenario($('alloy').value);              // fresh copy of the sample scenario
sc.furnace.heelAlloy = $('heelAlloy').value || null;
sc.furnace.heelLbs = Math.max(0, +$('heelLbs').value || 0);
sc.furnace.meltLbs = $('meltLbs').value === '' ? null : +$('meltLbs').value;   // blank = free
sc.furnace.heelComp = Object.fromEntries(S.elements.map(e => [e, Math.max(0, +$('hc_' + e).value || 0)]));
sc.overrides = readMandates();
sc.chemPins = { ...chemPins };
sc.classLimits = readMix();
```

This is where the page's state becomes the plain object `alloy-core.js` expects. Input values are always strings, so `+value` converts them to numbers, and `|| 0` turns an empty box (`NaN`) into 0. The melt weight is the exception: there, blank deliberately means "let the optimizer choose".

### Drag-to-pin with live preview

Source: [lines 391–464](../index.html#L391-L464)

**State.**
- `chemPins` holds the pins, e.g. `{ Mg: 1.1 }`.
- `drag` holds the drag in progress, or `null`.
- `keyTimer` debounces keyboard changes.

**`setDot(tr, v)`** moves a dot to a value and updates its number, clamped to the gauge's scale.

**Pointer events** use one API for mouse, touch and pen:

1. **`pointerdown` on a track** starts a drag:
   - It drops a dashed `.ghost` marker where the dot started.
   - It calls `setPointerCapture`, so the drag keeps working even if the pointer leaves the track.
   - It records the reusable baseline from `last` and a snapshot of the scenario.
2. **`pointermove`** converts the pointer's x-position on the track into a wt% value:

   ```js
   drag.v = setDot(drag.tr, (ev.clientX - r.left) / r.width * +drag.tr.dataset.hi);
   ```

   Then it schedules a preview, at most every 150 ms:

   ```js
   const wait = 150 - (performance.now() - drag.t);
   clearTimeout(drag.timer);
   if (wait <= 0) preview(); else drag.timer = setTimeout(preview, wait);
   ```

   This is called *throttling*. Solving on every mouse event, possibly 100 times a second, would make the page stutter.
3. **`preview()`** solves with the dragged value, with marginals off and the baseline reused, so it's fast. On success, it redraws only `#recipeCard` and moves the other gauges' dots. Redrawing the whole `#out` would destroy the track being dragged. If the value is unreachable, it keeps showing the last value that worked, with a note: "No in-spec charge with Fe at 0.009; showing Fe at 0.263."
4. **`pointerup`** saves the pin, rounded to 0.001, and runs the full solve.
5. **`pointercancel`**, e.g. when the browser takes over the touch for scrolling, runs a full solve *without* saving the pin, so an unreleased preview never sticks.

**Keyboard.** With a dot focused, the arrow keys move it 0.01 wt% (0.1 with Shift). Solving waits until keys have stopped for 450 ms, so holding a key doesn't solve on every repeat. Afterwards, focus is put back on the redrawn dot.

**Unpin / Clear pins** are delegated clicks on `#out`.

### `solve(sc)` and friends

Source: [lines 465–478](../index.html#L465-L478)

```js
async function solve(sc) {
  $('status').textContent = 'Solving…';
  const out = await safeSolve(sc, { mode: $('mode').value, costTolPct: +$('tol').value || 0 });
  render(out, sc); showMix(out);
  $('status').textContent = out.status === 'optimal' ? `Optimal · ${sc.alloy.code}` : ...;
}
```

This reads the Objective and Cost tolerance controls directly, so changing them only re-solves; it doesn't re-read the whole scenario.

- **`fillJson()`** writes the scenario into the Advanced tab's textarea, using `JSON.stringify(obj, null, 1)` to indent by one space.
- **`runTests()`** runs `AlloyTests.runTests` in the page and draws the pass/fail table.

### Static tables, tabs, drawer, buttons, start-up

Source: [lines 480–528](../index.html#L480-L528)

- **Inventory data tab:** one table with every item's chemistry, built once.
- **`copy(text, msgEl)`:** uses `navigator.clipboard.writeText`, which is asynchronous and can be refused, so failure shows a message instead of breaking.
- **LP models panel (`showModels`):** lists every model the solver ran for the current result, from `out.models`. Each gets a collapsible `<details>` block with its title, a note on what it minimises and which rows are new, a "Copy this model" button, and the LP text:
  - **Cheapest only:** 1 model.
  - **Cheapest, then closest to target:** 2 models. The second has the `dP`/`dM` objective, the `tgt_` rows and the `costcap` row.
  - **Any pin:** adds "closest to the unpinned charge".
  - **Infeasible:** shows the cost model plus the elastic diagnosis models.

  The Copy buttons carry `data-copy-lp="<index>"` and are handled by one delegated click listener, because the blocks are rebuilt on every solve.
- **Tabs:**
  - `selectTab` sets `aria-selected`, gives only the active tab `tabIndex = 0` (so Tab jumps straight into the panel), and un-hides only its panel.
  - The left and right arrow keys move between tabs. `(i + d + tabs.length) % tabs.length` wraps around at the ends.
- **Drawer:**
  - "Pre-assign items…" opens the dialog with `showModal()` and scrolls to the first conflicting row.
  - Clicking the dim backdrop closes it, because the click lands on the `<dialog>` element itself.
  - The search box hides rows whose text doesn't contain the query.
- **Buttons:**
  - **Solve** reads the inputs, refreshes the JSON, and solves.
  - Changing the **alloy** clears pins.
  - **Solve pasted scenario** uses `JSON.parse` inside `try/catch`, so invalid JSON shows its error message.
- **Start-up**, at the very end:

  ```js
  scenario = currentScenario(); fillJson();
  initHighs().then(() => {
    ['solve', 'runTests', 'solveJson'].forEach(id => $(id).disabled = false);
    solve(scenario); runTests();
  }).catch(e => { $('status').textContent = 'HiGHS failed to load: ' + e.message; });
  ```

  The buttons start disabled in the HTML and are only enabled once the solver exists. Then the first solve and the test run happen.

## Things to try

- **Find the bars.** Open the browser's developer tools (F12), go to the Elements panel, and find `#out .cbar` to see the inline `--f` / `--c` properties.
- **Solve from the Console.** `AlloyCore`, `AlloySample` and `Module` are globals. The page's own `highs` variable is not, because it lives inside the script block. Load your own solver and run the same solve the page does:

  ```js
  const h = await Module({ locateFile: f => new URL(f, document.baseURI).href });
  const out = AlloyCore.solveScenario(h, AlloySample.scenario('6061'), { mode: 'cost' });
  out.result.cost
  ```
- **Watch a preview.** Put a breakpoint inside `preview()` (Sources panel) and drag a dot to watch each throttled solve.
