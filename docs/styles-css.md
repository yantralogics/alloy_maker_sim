# styles.css: how the page looks

[`styles.css`](../styles.css) holds every visual rule for the page. It's written densely: many rules sit on one line, and short selectors keep it small. This guide explains the techniques, then walks through the file in order.

## The overall approach

- **Design tokens.** Colours are defined once as *CSS custom properties* (`--ink`, `--blue`, …) and used everywhere through `var(--ink)`. To change the blue, change one line.
- **Light and dark from one set of tokens.** Each token holds both values via `light-dark(lightValue, darkValue)`, and the browser picks one based on the user's system theme.
- **Layout with CSS Grid and Flexbox.** No CSS framework is used.
- **Mobile first.** The base rules give a single column. `@media (min-width: …)` blocks add columns on wider screens, and one `@media (max-width: 600px)` block adjusts phones.
- **Visual intent comments.** The comment at the top ([lines 2–6](../styles.css#L2-L6)) records the design idea: a casthouse charge sheet, prussian blue for spec structure, carmine for limits that are hit. Its LAYOUT line predates the current sidebar layout, which is described at [line 72](../styles.css#L72).

## CSS concepts used here

**Selectors.**
- `.card` matches `class="card"`.
- `#out` matches `id="out"`.
- `.gauge .dot` matches a `.dot` anywhere inside a `.gauge`.
- `.gauge.pin` matches one element with both classes.
- `tr[hidden]` matches by attribute; `.tabs button[aria-selected=true]` matches by attribute value.
- `:not(...)`, `:first-child` and `::before` are pseudo-classes and pseudo-elements.

**Custom properties.** `--name: value;` defines one, and `var(--name)` uses it. They inherit like normal properties, and they can be set inline from JavaScript. The contribution chart relies on this: each bar segment gets `style="--f:42.5;--c:var(--s-primary)"`, and the CSS uses `flex: var(--f)` and `background: var(--c)`.

**The box model.** `* { box-sizing: border-box }` makes `width` include padding and border, which makes sizing predictable. `min-width: 0` on everything stops flex and grid children from refusing to shrink below their content width, a common cause of horizontal scrolling.

**Flexbox** (`display: flex`) lays children out in a row (or column, with `flex-direction`). `flex: 1 1 150px` means "start at 150px, grow and shrink to fill". `flex-wrap: wrap` lets items move to the next line.

**Grid** (`display: grid`) lays children out in rows and columns. `grid-template-columns: minmax(320px,360px) minmax(0,1fr)` means a 320–360px sidebar, with the rest of the width for results.

**`clamp(min, preferred, max)`.** For example, `font-size: clamp(30px, 4vw, 44px)` scales with the window width (`vw` = 1% of the viewport width) but never goes below 30px or above 44px.

**Positioning.** `position: relative` on a parent and `position: absolute` on a child places the child at coordinates inside the parent. This is how gauge markers sit on their track at `left: 37%`. `position: sticky` keeps the sidebar in view while the results scroll.

## Walkthrough

### Tokens and base

Source: [lines 7–25](../styles.css#L7-L25)

```css
:root{color-scheme:light dark;
--bg:light-dark(#ffffff,#0f1217);--ink:light-dark(#10131a,#e7e9ee);--mute:light-dark(#5b6270,#9aa2b1);
--rule:light-dark(#e3e5ea,#252a33);--panel:light-dark(#f4f6f9,#161a21);
--blue:light-dark(#0b4f8a,#6aa8e6);--band:light-dark(#d6e4f2,#1d3550);--red:light-dark(#c1121f,#ff6b6b);--ok:light-dark(#1d7a46,#5fd08f)}
:root[data-theme=light]{color-scheme:light}:root[data-theme=dark]{color-scheme:dark}
```

`:root` is the `<html>` element. `color-scheme: light dark` tells the browser the page supports both themes, and that also styles scrollbars and form controls. The `[data-theme=…]` rules let a host force one theme by stamping an attribute on `<html>`.

| Token | Used for |
| --- | --- |
| `--bg`, `--ink` | page background, main text |
| `--mute` | secondary text |
| `--rule` | thin lines and borders |
| `--panel` | shaded panels (sidebar, gauge tracks) |
| `--blue` | buttons, targets, pins |
| `--band` | the spec range band, pills |
| `--red` | limits that are hit, errors, conflicts |
| `--ok` | passing tests |

Then the base element rules:
- **`body`** sets the font, with `font-variant-numeric: tabular-nums` so digits have equal width and numbers line up in columns.
- **`.band`** is the centred page container, with `max-width: 1560px`.
- **Inputs and buttons** are at least 44px tall, a comfortable touch target. `button.ghost` is the outlined secondary style.
- **`:focus-visible`** draws a clear outline for keyboard users only. A mouse click doesn't show it.

### KPI strip

Source: [lines 26–27](../styles.css#L26-L27)

```css
.kpis{display:flex;flex-wrap:wrap;gap:1px;background:var(--rule);...;overflow:hidden}
.kpi{flex:1 1 150px;background:var(--bg);padding:14px 16px}
```

This is a neat trick for drawing thin dividing lines without borders. The container's background is the line colour, the boxes are page-coloured, and the 1px `gap` between them lets the container show through as lines.

### Chemistry gauges

Source: [lines 28–45](../styles.css#L28-L45)

```css
.gauge{display:grid;grid-template-columns:3.2em minmax(0,1fr) 8.5em;...}
.track{position:relative;height:22px;background:var(--panel);border-radius:4px}
.track .rng{position:absolute;top:3px;bottom:3px;background:var(--band)}
.track .tgt{position:absolute;top:0;bottom:0;width:2px;background:var(--blue)}
.track .dot{position:absolute;top:50%;width:16px;height:16px;margin:-8px 0 0 -8px;...}
.track .dot::after{content:"";position:absolute;inset:-14px}
```

- **Each `.gauge` row** is a three-column grid: element name, track, value.
- **The track** is the positioning parent. The band, target tick and dot are absolutely positioned inside it; the script sets their `left` (and the band's `width`) in %.
- **Centring the dot:** `margin: -8px 0 0 -8px` pulls the 16px dot back by half its size, so its centre (not its corner) sits on the value.
- **`::after` with `inset: -14px`** is an invisible larger hit area around the dot, so it's easy to grab on a touch screen.
- **`touch-action: none`** on the track stops the browser scrolling the page while you drag horizontally.
- **State styles:** `.gauge.bind .dot` turns red (at a limit), and `.gauge.pin .dot` becomes a blue ring (pinned). The `.ghost` (dashed, where a drag started) and `.was` (solid, the unpinned value; [line 132](../styles.css#L132)) circles are the two hollow markers.

### Tables and small text

Source: [lines 46–53](../styles.css#L46-L53)

These rules cover legends, tables (`border-collapse: collapse` merges cell borders into single lines), right-aligned numeric cells (`td.n`), the small share bar under each recipe item, and `.tag`, the small grey caption text.

### Element contribution chart

Source: [lines 54–69](../styles.css#L54-L69)

```css
:root{--s-heel:light-dark(#2a78d6,#3987e5);--s-primary:light-dark(#eb6834,#d95926);...}
.cbars{position:relative;height:220px;display:flex;gap:clamp(6px,2vw,16px);...}
.cbar{position:relative;flex:1 1 0;display:flex;flex-direction:column-reverse;gap:2px;...}
.cbar i{display:block;flex:var(--f) 1 0;min-height:0;background:var(--c)}
```

- **Source colours.** The `--s-*` tokens are the five source-class colours. They're shared with the charge makeup card, and were checked for colour-blind separation in both themes.
- **`.cbars`** is a row of equal-width bars (`flex: 1 1 0` gives each the same share of the width).
- **Each `.cbar` is a vertical flexbox**, with `column-reverse` so stacking starts at the bottom. Its segments use `flex: var(--f) 1 0`: each grows in proportion to its share, so the segments always fill exactly 100% of the height with no arithmetic in JavaScript. `gap: 2px` puts a thin background-coloured line between items.
- **Behaviour:**
  - `.cbars.hov .cbar:not(.on)` fades the other bars while one is hovered.
  - `.ctip` is the floating tooltip.
  - `pointer-events: none` stops it from stealing the mouse.

### App layout: sidebar, steps, cards, tabs, drawer

Source: [lines 70–98](../styles.css#L70-L98)

```css
.app{display:grid;grid-template-columns:minmax(0,1fr);gap:24px;...}
@media(min-width:1000px){.app{grid-template-columns:minmax(320px,360px) minmax(0,1fr)}
  .side{position:sticky;top:calc(env(safe-area-inset-top,0px) + 12px);max-height:calc(100vh - 24px);overflow:auto}}
```

- **The layout switch.** Below 1000px it's one column, with the sidebar above the results. From 1000px it's two columns, with a sticky sidebar that scrolls internally if it's taller than the window. `env(safe-area-inset-top)` accounts for phone notches.
- **The numbered steps.** `.step .num` is a circle made with `border-radius: 50%` and centred with `display: inline-grid; place-items: center`.
- **The results grid.** `.rgrid` puts the makeup and chemistry cards side by side from 1340px (6:5 width ratio), and stacks them below that.
- **Tabs.** `.tabs button[aria-selected=true]` draws the active tab's blue underline. The style follows the accessibility attribute, so the two can never disagree.
- **The drawer.** `.drawer` turns the native `<dialog>` into a full-height panel on the right (`margin: 0 0 0 auto`). `::backdrop` styles the dimmed page behind it, and `.drawer-head` stays at the top while the table scrolls.

### Sidebar inputs, inventory and mix tables, notes and alerts

Source: [lines 99–115](../styles.css#L99-L115)

- **`.chemin`** is a responsive grid of heel chemistry boxes. `repeat(auto-fill, minmax(84px, 1fr))` fits as many 84px+ columns as there's room for.
- **Row markers.** `box-shadow: inset 3px 0 0 var(--blue)` draws a coloured bar on the left edge of a row's first cell: blue for must-use, red (`.conf`) for conflicts. It doesn't change the cell's size the way a border would.
- **Faded rows.** `.inv tr.excl{opacity:.55}` fades excluded items.
- **Shared helpers:** `.pill`, `.note`, `.bad`, `.good`, `.alert`, `pre`, `textarea`, `.row` (a wrapping flex row), and `.scroll` (horizontal scroll for wide tables).

### Responsive tables: the `.stack` pattern

Source: [line 116](../styles.css#L116)

```css
@media(max-width:600px){ ... .stack thead{display:none}.stack tr{display:grid;padding-block:10px}
  .stack td{display:flow-root;border:0;padding:3px 0;padding-inline-start:8em;text-align:start}
  .stack td::before{content:attr(data-l);float:inline-start;width:7.5em;margin-inline-start:-8em;...;color:var(--mute)} ... }
```

On phones, a 5-column table doesn't fit. Below 600px, every table with class `stack` changes shape:

1. The header row is hidden.
2. Each row becomes a small vertical card (`tr { display: grid }`).
3. Each cell is indented by 8em, and `::before` shows that cell's `data-l` attribute in the indent as a label (`content: attr(data-l)`).

The `data-l` labels are added by the small `MutationObserver` script in `index.html`'s `<head>`, which copies each column's header text onto its cells. So a row reads like "lbs · 72,000 / Cost · $60,480" instead of overflowing the screen.

### Charge makeup card

Source: [lines 118–133](../styles.css#L118-L133)

- **`.classbar`** is a thin horizontal flex bar. Each segment's `flex` value is its lbs, so the widths are proportional. Only the first and last segments get rounded ends.
- **`.sw`** is a small colour swatch.
- **Group rows.** `.recipe tr.ghead td` shades group header rows. `.gtog` strips a `<button>` back to look like text, and its `.caret` rotates −90° when `aria-expanded=false`, again styled from the accessibility attribute.
- **Item rows.** `tr.item` rows are indented under their group, and `tr.gone` (items a pin dropped) is muted.
- **`.pinsum`** is the pin summary box, with a blue left edge.
- **The phone block at the end** removes the item indent and keeps group header numbers visible in stacked mode.

### Why this recipe

Source: [lines 135–137](../styles.css#L135-L137)

Full-width tables, plus a smaller, muted heading (`h3.minor`) for the secondary "Unused inventory" section. Binding constraints come first and stand out.

## Things to try

- **Inspect the tokens.** In developer tools, select `<html>` and edit `--blue` in the Styles panel; every blue on the page changes at once.
- **Test dark mode.** Switch your operating system to dark mode, or use developer tools' "Emulate CSS prefers-color-scheme: dark".
- **Test the phone layout.** Use the device toolbar (Ctrl/Cmd+Shift+M) at 400px wide, and watch the `.stack` tables turn into cards.
