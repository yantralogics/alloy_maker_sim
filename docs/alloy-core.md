# alloy-core.js: the solver core

[`alloy-core.js`](../alloy-core.js) is the brain of the app. It knows nothing about the page: no buttons, no HTML. It takes a **scenario** (a plain JavaScript object describing inventory, alloy, furnace and user choices) and returns a **result** (a plain object with the recipe, chemistry, costs and explanations). The page and the tests both call it the same way.

If you haven't yet, read the two primers in [README.md](README.md) first: the JavaScript features and the five-minute linear programming introduction.

## The overall approach

The file is a pipeline of small functions. Each takes data in and gives new data back, and none of them touch the page:

```mermaid
flowchart TD
  SC[scenario object] --> V[validateScenario<br/>catch bad input early]
  V -->|errors| INV[status: invalid]
  V -->|ok| P[prepare<br/>normalise into 'p']
  P --> B[buildLP<br/>write LP text]
  B --> H[runHighs<br/>HiGHS solves it]
  H --> R[parse<br/>numbers → recipe, chemistry, binding]
  R --> X[explain:<br/>marginals, reduced costs, pin changes]
  H -->|infeasible| D[elasticDiagnose<br/>smallest fixes]
```

Five design choices shape everything else:

1. **The LP is written as text.** `buildLP` produces the human-readable *CPLEX LP format* (the same format shown in the page's Advanced tab), and HiGHS parses it. Text is slower than handing over arrays of numbers, but you can read it, copy it, and paste it into another solver to check.
2. **Every limit is linear.** Chemistry percentages are ratios, which aren't linear. Every chemistry limit is multiplied through by the melt mass `M`, as explained in the primer.
3. **One call can run many solves.** `solveScenario` may solve the cheapest charge, then a "closest to target" version, then the same scenario without must-use items, then without pins, then one re-solve per binding limit (for the savings table). Each is a separate small LP. With 50 items each takes a few milliseconds.
4. **Pure data in, pure data out.** Nothing in this file reads or writes the page. That's what lets the tests run it in Node.js.
5. **Rows and variables have meaningful names.** A row is `max_Fe`, not row 7. That makes the LP readable, and later code recognises a row's meaning from its name prefix with regular expressions (`/^max_/`).

### Names used throughout

| Name in code | Meaning |
| --- | --- |
| `sc` | the scenario object (see [sample-data.md](sample-data.md) for its shape) |
| `p` | the *prepared* scenario returned by `prepare(sc)`: easier to build an LP from |
| `it` | one inventory item |
| `e`, `el` | an element symbol such as `'Si'` |
| `x_<ID>` | LP variable: lbs charged of item `<ID>` (charged, so before melt loss) |
| `M` | LP variable: lbs of molten metal, heel included |
| `H` | heel lbs (metal already in the furnace) |
| `r` | an item's *recovery*: the fraction of charged lbs that ends up as metal (0.94 means 6% melt loss) |
| `k[e]` | lbs of element `e` that reach the melt per lb of the item charged |
| wt% | weight percent: 0.62 wt% Si means 0.62 lbs Si per 100 lbs metal |

---

## 1. The module wrapper and constants

Source: [lines 1–16](../alloy-core.js#L1-L16)

```js
(function (root) {
  'use strict';
  const VERSION = '0.5.0';
  const MELT_CLASSES = ['primary', 'hardener', 'internal_scrap', 'purchased_scrap'];
  const TOL = 1e-6;
  const CLASS_GROUPS = [
    { key: 'primary', label: 'Primary', classes: ['primary'] },
    { key: 'internal_scrap', label: 'Internal scrap', classes: ['internal_scrap'] },
    { key: 'scrap', label: 'All scrap', classes: ['internal_scrap', 'purchased_scrap'] }
  ];
```

- **The wrapper.** The whole file is one function that is defined and called immediately: an *IIFE*, explained in the README primer. Everything declared inside stays private, except what is exported at the very end.
- **`'use strict'`.** Turns on stricter JavaScript rules. For example, assigning to an undeclared variable becomes an error instead of silently creating a global.
- **`VERSION`.** Must match the `?v=0.5.0` tags in `index.html`, which make browsers fetch fresh files after an update.
- **`MELT_CLASSES`.** The four allowed categories of material.
- **`TOL`.** A tiny tolerance for comparing decimals. Computers store 0.1 + 0.2 as 0.30000000000000004, so exact `===` comparisons on decimals are unreliable.
- **`CLASS_GROUPS`.** The groups behind the "melt mix limits" (min/max % of the melt from primary, internal scrap, or all scrap). "All scrap" is a group of two classes.

## 2. Helpers

Source: [lines 18–45](../alloy-core.js#L18-L45)

### `num(v)`: tolerant number parsing

```js
const num = v => (v === '' || v === null || v === undefined || Number.isNaN(+v)) ? null : +v;
```

Input can come from a text box (`'0.62'`), JSON (`0.62` or `null`), or be missing (`undefined`). `num` converts all of these to either a real number or `null`; `+v` is a short way to convert to a number. Returning `null` for "no value" lets later code write `num(x) ?? 0` to supply defaults.

### `fmt(v)`: numbers for the LP text

```js
const fmt = v => {
  if (Math.abs(v) < 1e-14) return '0';
  const s = (+v).toPrecision(12);
  return s.includes('e') ? s : s.replace(/(\.\d*?)0+$/, '$1').replace(/\.$/, '');
};
```

It prints a number with up to 12 significant digits and strips trailing zeros, so `0.4000000000` becomes `0.4` and `5.000` becomes `5`. The two regular expressions do the stripping. Numbers too large or small for plain notation stay in scientific form (`1e-7`).

### `vname(id)` and `rname(s)`: safe names

```js
const vname = id => 'x_' + String(id).replace(/[^A-Za-z0-9_]/g, '_');
const rname = s => String(s).replace(/[^A-Za-z0-9_]/g, '_');
```

The LP format only allows letters, digits and underscores in names. `[^A-Za-z0-9_]` matches any other character, and the `g` flag replaces every one. So the item `SCR-6061-INT` becomes the variable `x_SCR_6061_INT`, and its cap row becomes `cap_SCR_6061_INT`. Keep this conversion in mind: it causes the [known bug in `marginals`](#11-marginals-what-relaxing-each-limit-would-save).

### `linexpr(terms)`: write `+ 1.2 x_a - 3 M`

```js
function linexpr(terms) {
  // terms: [[coef, var], ...] -> "+ 1.2 x_a - 3 M"
  const parts = [];
  for (const [c, v] of terms) {
    if (!c || Math.abs(c) < 1e-14) continue;
    parts.push((c < 0 ? '- ' : '+ ') + fmt(Math.abs(c)) + ' ' + v);
  }
  ...
```

A linear expression is represented as an array of `[coefficient, variableName]` pairs. For example, `[[1, 'M'], [-0.995, 'x_ING']]` becomes the string `M - 0.995 x_ING`:

- Zero coefficients are skipped.
- Each term becomes `+ coef name` or `- coef name`.
- The leading `+ ` is dropped.

If every coefficient was zero, the function writes `0 x` so the row is still valid. The second half wraps long expressions onto new lines every ~200 characters, because the HiGHS LP reader rejects very long lines.

## 3. `validateScenario(sc)`: catch bad input early

Source: [lines 47–110](../alloy-core.js#L47-L110)

Before building any LP, the code checks the input and collects two lists:

- **`errors`:** problems that make solving pointless. If any exist, `solveScenario` returns `{ status: 'invalid' }` and the page lists them.
- **`warnings`:** suspicious but allowed things, such as a pin outside the spec. A user may pin outside spec deliberately to explore.

The checks, in order:

| Area | Checks |
| --- | --- |
| Basics | elements exist; an alloy is selected |
| Furnace | max > 0; min ≤ max; heel ≤ max |
| Melt weight | if `meltLbs` is set, it lies within the furnace range and is at least the heel |
| Each item | known `melt_class` (warning); cost ≥ 0; recovery in (0, 1]; listed elements sum to ≤ 100 wt%; min ≤ max |
| Overrides (the user's must-use / exclude choices) | the item exists (warning if not); not both must-use and excluded; quantity ≥ 0; quantity ≤ available |
| Capacity | heel + must-use lbs (after melt loss) fit in the melt weight, or the furnace max |
| Alloy | for each element, min ≤ max; target inside the range (warnings) |
| Pins | known element (warning); value ≥ 0; outside spec (warning) |
| Melt mix limits | within 0–100; min ≤ max; primary min + scrap min ≤ 100; internal scrap min ≤ all-scrap max |

Some idioms worth noticing:

```js
const inv = Object.fromEntries((sc.inventory || []).map(i => [i.id, i]));
```

This builds a lookup table: `inv['PRI-1020']` is that item. Without it, you'd have to search the array every time.

```js
const mandatedLbs = Object.entries(sc.overrides || {}).reduce((s, [id, o]) =>
  s + (inv[id] ? (num(o.lockLbs) ?? num(o.minLbs) ?? 0) * (num(inv[id].recovery) ?? 1) : 0), 0);
```

`reduce` adds up the metal that the must-use items will contribute: quantity × recovery. `??` picks an exact quantity first, then a minimum, then 0. If the must-use metal plus the heel already exceeds the melt weight, no charge can work, so the code reports it now instead of letting the solver fail cryptically.

The function returns `{ ok: !errors.length, errors, warnings }`. `!errors.length` is `true` exactly when the list is empty.

## 4. `groupLimits(sc)`: melt mix limits with defaults

Source: [lines 112–116](../alloy-core.js#L112-L116)

```js
return CLASS_GROUPS.map(g => ({ ...g, min: num(cl[g.key]?.min) ?? 0, max: num(cl[g.key]?.max) ?? 100 }));
```

For each group, it copies the group's description (`...g`) and adds the user's min and max, defaulting to 0 and 100. Arrow functions returning an object literal need parentheses, `=> ({ ... })`. Otherwise the braces would be read as a function body.

## 5. `classLimitConflicts(sc)`: impossible melt mix limits

Source: [lines 118–152](../alloy-core.js#L118-L152)

This answers one question before any chemistry is considered:

> Do the user's must-use, exact or excluded items make a melt mix limit impossible?

If so, the page highlights the limit and the items behind it.

The reasoning uses extremes. Take one group (say "all scrap"):

- `mandG`: metal the group is **forced** to contribute (must-use minimums × recovery).
- `capG`: the **most** metal the group could contribute (everything available, or the locked amount).
- `mandO` and `capO`: the same two figures for all **other** items.

**Can the group reach its minimum share?** The best case is the group giving as much as possible (`S`) while everything else gives only its forced minimum:

```js
const S = Math.min(capG, p.Mmax - p.H - mandO);
const best = S > 0 ? S / Math.max(p.Mmin, p.H + mandO + S) : 0;
if (best < g.min / 100 - TOL) { ...conflict... }
```

`S` is also capped by the space left in the furnace: max melt − heel − other forced metal. The share is `S` divided by the melt, which is at least the furnace minimum. If even this best case is below the minimum, it's impossible.

**Can the group stay under its maximum share?** The best case now is the group giving only its forced metal while everything else fills the furnace:

```js
const M = Math.min(p.Mmax, p.H + mandG + capO);
const least = M > 0 ? mandG / M : 0;
if (least > g.max / 100 + TOL) { ...conflict... }
```

Each conflict records which items to blame. For a min conflict, that's other-class must-use items (they take up room), locked items in the group, and excluded items in the group. It also records a sentence for the page, e.g. "Must-use internal scrap items put at least 48.5% of the melt in this class, above the 20% max."

## 6. `prepare(sc)`: normalise the scenario

Source: [lines 154–200](../alloy-core.js#L154-L200)

The raw scenario mixes defaults, overrides and optional fields. `prepare` resolves all of that into one tidy object `p` that `buildLP` can use without asking questions.

**For each inventory item** (excluded items are skipped entirely):

```js
const cost = num(o.cost) ?? num(it.cost);              // a price override wins
const avail = num(o.availableLbs) ?? num(it.availableLbs);
let lo = num(o.minLbs) ?? num(it.minLbs) ?? 0;          // must-use minimum
let hi = avail ?? Infinity;                              // can't use more than you have
...
if (lock !== null) { lo = lock; hi = lock; }            // "exactly N lbs" = min and max both N
```

Then the key quantity, `k[e]`: lbs of element `e` reaching the melt per lb charged.

```js
const a = num(it.comp?.[e]) || 0;                  // wt% of e in the item
const er = num(it.elementRecovery?.[e]) ?? r;      // element-specific recovery, else the item's
k[e] = a / 100 * er;
```

*Worked example:* magnesium ingot is 99.8% Mg, and Mg burns off more than aluminum does (`elementRecovery: { Mg: 0.92 }`). So 1 lb charged adds 0.998 × 0.92 = 0.918 lbs of Mg to the melt.

**Limits per element.** Copied from the alloy. A **pin** replaces both min and max with the pinned value: "≥ 1.10 and ≤ 1.10" means exactly 1.10. It also removes the target, and keeps the original spec as `specMin`/`specMax` so the gauge can still draw the spec band.

```js
if (num(pins[e]) !== null) limits[e] = { ...limits[e], specMin: limits[e].min, specMax: limits[e].max,
  pinned: num(pins[e]), min: num(pins[e]), max: num(pins[e]), target: null };
```

**The returned `p`:**

| Field | Meaning |
| --- | --- |
| `els` | element list |
| `items` | one record per usable item: `id`, `name`, `melt_class`, `v` (LP variable name), `cost`, `r`, `k`, `lo`, `hi`, `avail`, `locked`, `mandated`, `maxPct` |
| `limits` | per element: `min`, `max`, `target`, and when pinned `pinned`, `specMin`, `specMax` |
| `H`, `heel`, `heelEl` | heel lbs, heel chemistry, and lbs of each element already in the heel (`H × wt% / 100`) |
| `groups` | melt mix limits (from `groupLimits`) |
| `Mmin`, `Mmax`, `meltFixed` | melt mass bounds. A fixed melt weight sets both to the same number |

## 7. `buildLP(p, opts)`: write the LP

Source: [lines 202–296](../alloy-core.js#L202-L296)

This is the heart of the file. It builds three lists and joins them into LP text:

- `obj`: objective terms, `[coef, var]` pairs.
- `rows`: constraints, each `[name, expressionText, sense, rightHandSide]`.
- `bounds`: lines like `0 <= x_ING <= 200000`.

### A complete example

For a two-item demo scenario (ingot and scrap, Si and Fe limits, 10,000 lbs heel, melt fixed at 100,000 lbs), `buildLP(p, { mode: 'cost' })` produces exactly this:

```
Minimize
 obj: 1.32 x_ING + 0.84 x_SCR
Subject To
 mass: 1 M - 0.995 x_ING - 0.94 x_SCR = 10000
 min_Si: 0.000398 x_ING + 0.00658 x_SCR - 0.002 M >= -45
 max_Si: 0.000398 x_ING + 0.00658 x_SCR - 0.006 M <= -45
 max_Fe: 0.000796 x_ING + 0.00423 x_SCR - 0.0035 M <= -20
 cap_SCR: 1 x_SCR - 0.4 M <= 0
Bounds
 0 <= x_ING <= 200000
 0 <= x_SCR <= 200000
 100000 <= M <= 100000
End
```

HiGHS's answer: 52,663 lbs ingot + 40,000 lbs scrap, costing $103,116, with Si 0.33% and Fe 0.23%. The scrap cap is binding, since the cheap scrap is used right up to 40%. Each section of the code produces one part of this text.

### Modes

`opts.mode` decides what the LP is for:

| Mode | Objective | Used for |
| --- | --- | --- |
| `'cost'` | minimise total cost | the cheapest charge; marginal re-solves |
| `'target'` | minimise distance from target chemistry, with cost capped (`opts.costCap`) | "cheapest, then closest to target" |
| `'stable'` | minimise lbs moved away from a baseline recipe (`opts.base`), with cost (and target distance, `opts.devCap`) capped | pins: avoid swapping between equally cheap items |
| `'elastic'` | minimise penalised slack, with `opts.relax.spec` or `opts.relax.inventory` | diagnosing infeasible scenarios |

`opts.limitShift` nudges individual limits (e.g. `{ max_Mn: 0.01 }`) for the marginal re-solves.

### Objective (cost mode)

```js
if (mode === 'cost') for (const it of p.items) obj.push([it.cost, it.v]);
```

Total cost = Σ price × lbs.

### Mass balance

```js
rows.push(['mass', linexpr([[1, 'M'], ...p.items.map(it => [-it.r, it.v])]), '=', p.H]);
```

`M − Σ r·x = H`, which says the melt is the heel plus the recovered metal of everything charged. In the example: `M − 0.995 x_ING − 0.94 x_SCR = 10000`.

### Chemistry limits (one or two rows per element)

```js
const base = p.items.map(it => [kt(it), it.v]);               // Σ k·x = element lbs from the charge
if (L.min !== null) {
  const lim = L.min + (shift[`min_${e}`] || 0);
  const terms = [...base, [-lim / 100, 'M']];
  ...
  rows.push([rname(`min_${e}`), linexpr(terms), '>=', -p.heelEl[e]]);
}
```

The underlying statement is: element lbs from the heel + element lbs from the charge ≥ min% × M. The heel's element lbs are a known constant, so they move to the right-hand side with a minus sign. That gives `Σ k·x − (min/100)·M ≥ −heelEl`.

In the example, `min_Si: 0.000398 x_ING + 0.00658 x_SCR − 0.002 M >= −45`. Here −45 is the 45 lbs of Si already in the heel, as 10,000 × 0.45%. The `max_` row is the same with `<=`. Elements with no limit get no row.

### Target rows (target and stable modes)

For an element with a target, the code adds two non-negative variables: `dP` (amount above target) and `dM` (amount below):

```js
rows.push([rname(`tgt_${e}`), linexpr([...base, [-L.target / 100, 'M'], [-1, `dP_${e}`], [1, `dM_${e}`]]), '=', -p.heelEl[e]]);
(mode === 'target' ? obj : devTerms).push([w, `dP_${e}`], [w, `dM_${e}`]);
```

The row says element lbs − target × M = dP − dM. Minimising dP + dM pulls the chemistry towards the target from either side. This is the standard LP trick for minimising an absolute value |a − b|.

The weight `w` divides by the element's spec range width:

```js
const width = (L.min !== null && L.max !== null) ? Math.max(L.max - L.min, 1e-3) : Math.max(L.max ?? L.target, 1e-3);
const w = 100 / (Mref * width);
```

So being 0.05% off on a tight element (Mg, range 0.40) costs more than 0.05% off on a wide one. In stable mode the same terms go into `devTerms`, which later become a cap (`devcap`) instead of the objective.

### Item caps

```js
const lim = it.maxPct + (shift[`cap_${it.id}`] || 0);
const terms = [[1, it.v], [-lim / 100, 'M']];
rows.push([rname(`cap_${it.id}`), linexpr(terms), '<=', 0]);
```

`x ≤ maxPct% × M`: dirty scrap may not exceed a share of the melt. Note the lookup key `cap_${it.id}` uses the **raw** id; see the marginals section for why that matters.

### Melt mix limits

```js
for (const g of p.groups) {
  const terms = p.items.filter(it => g.classes.includes(it.melt_class)).map(it => [it.r, it.v]);
  for (const [b, lim0, sense, sl] of [['min', g.min, '>=', 1], ['max', g.max, '<=', -1]]) {
    if (b === 'min' ? lim0 <= 0 : lim0 >= 100) continue;   // defaults add no rows
    ...
    rows.push([row, linexpr(t), sense, 0]);
```

The row reads: Σ (recovered metal of the group's items) − limit% × M is ≥ 0 or ≤ 0. The inner loop runs over a small table of the two bounds so the code isn't written twice. `sl` is the sign for the elastic slack. A min of 0 or a max of 100 can never bind, so those rows are skipped entirely; a test checks the default LP has no `grp` rows.

### Cost cap, deviation cap and the stable objective

```js
if (mode === 'target' || mode === 'stable') rows.push(['costcap', linexpr(p.items.map(it => [it.cost, it.v])), '<=', opts.costCap]);
if (mode === 'stable') {
  if (devTerms.length) rows.push(['devcap', linexpr(devTerms), '<=', opts.devCap]);
  for (const it of p.items) {
    const up = `mU_${rname(it.id)}`, dn = `mD_${rname(it.id)}`;
    rows.push([rname(`stb_${it.id}`), linexpr([[1, it.v], [-1, up], [1, dn]]), '=', opts.base?.[it.v] || 0]);
    extraVars.push([up, 1 / Mref], [dn, 1 / Mref]);
  }
}
```

- **Target mode** adds `costcap`: total cost ≤ the allowed budget.
- **Stable mode** adds three things:
  - the cost cap
  - a cap on target distance
  - for each item, `x − up + down = baseline lbs`, with `up + down` minimised

  Together these say: among charges that are just as good, take the one that moves the fewest lbs away from the baseline.

### Bounds and elastic slack

```js
let hi = it.hi + (shift[`avail_${it.id}`] || 0);
if (mode === 'elastic' && opts.relax?.inventory && !it.locked) {
  const b = `sB_${rname(it.id)}`;
  rows.push([rname(`avail_${it.id}`), linexpr([[1, it.v], [-1, b]]), '<=', hi]);
  extraVars.push([b, 100 / Mref]);
  hi = Infinity;
}
bounds.push(`${fmt(it.lo)} <= ${it.v} <= ${hi === Infinity ? '+inf' : fmt(hi)}`);
```

Normally an item's availability is a simple bound: `0 <= x <= available`.

In *elastic* mode, limits get **slack variables**: extra amounts the solver may "buy" at a penalty. They answer the question "what is the smallest change that makes this possible?"

| Slack | Meaning |
| --- | --- |
| `sL_e` / `sU_e` | how far below the min / above the max element `e` must go |
| `sB_<id>` | lbs to buy beyond what's available |
| `sC_<id>` | how far to raise an item cap |
| `sG_<row>` | how far to move a melt mix limit |

Every slack is ≥ 0 and appears in the objective with weight `100 / Mref`, so the solver minimises total slack.

### Joining it up

```js
const lp = ['Minimize', ' obj: ' + linexpr(obj), 'Subject To',
  ...rows.map(([n, ex, s, rhs]) => ` ${n}: ${ex} ${s} ${fmt(rhs)}`),
  'Bounds', ...bounds.map(b => ' ' + b), 'End'].join('\n');
```

An array of lines joined with newlines: exactly the text in the example above.

## 8. `runHighs` and `isOptimal`

Source: [lines 298–304](../alloy-core.js#L298-L304)

```js
function runHighs(highs, lp) {
  const t0 = (typeof performance !== 'undefined' ? performance : Date).now();
  const res = highs.solve(lp, { presolve: 'on' });
  res.ms = (typeof performance !== 'undefined' ? performance : Date).now() - t0;
  return res;
}
const isOptimal = r => r && r.Status === 'Optimal';
```

`highs.solve` does the work and returns an object like this:

```js
{
  Status: 'Optimal',                // or 'Infeasible', ...
  ObjectiveValue: 103115.56,
  Columns: { x_SCR: { Primal: 40000, Dual: 0, Lower: 0, Upper: 200000, ... }, ... },  // variables
  Rows:    [ { Name: 'min_Si', Primal: 84.16, Dual: 0, Lower: -45, Upper: Infinity }, ... ]
}
```

- **`Primal`** is a variable's chosen value, or a row's actual left-hand side.
- **`Dual`** is a row's shadow price, or a variable's reduced cost.

The timing uses `performance.now()` when it exists (it's more precise) and falls back to `Date.now()`.

## 9. `parse(p, res)`: turn numbers into meaning

Source: [lines 306–353](../alloy-core.js#L306-L353)

**Recipe.** One record per item: lbs charged, cost, recovered metal (`meltLbs`), reduced cost, and whether all available stock was used (`atUpper`). `Math.max(0, …)` clips tiny negative numbers such as −1e-12, which solvers sometimes return for zero.

**Chemistry.** For each element:

```js
const elLbs = p.heelEl[e] + p.items.reduce((s, it) => s + it.k[e] * Math.max(0, C[it.v]?.Primal || 0), 0);
const pct = M > 0 ? elLbs / M * 100 : 0;
```

That's heel lbs plus Σ k × lbs charged, divided by the melt. It also records `contrib`, the lbs from each source (heel first, then each item), which the page's element contribution chart draws. For a pinned element, `min` and `max` are switched back to the spec values so the gauge shows the real spec band.

**Binding constraints.** A row is binding when its value sits at its limit and its dual is nonzero:

```js
const atU = Number.isFinite(r.upper) && Math.abs(r.primal - r.upper) < 1e-4 * Math.max(1, Math.abs(r.upper));
const atL = ...same for lower...
if ((atU || atL) && Math.abs(r.dual) > 1e-9) binding.push({ row: r.name, dual: r.dual });
```

`mass`, `costcap` and `tgt_` rows are skipped: they're bookkeeping equalities, not limits a user could relax. Three more kinds are added by hand, because they're bounds rather than rows:
- items that used all available stock (`avail_…`)
- a fixed melt weight (`furnace_melt`)
- the melt sitting at furnace min or max

**Group shares.** The % of the melt from each melt mix group, for the "Now" column in the sidebar.

## 10. `describeRow(row, p)`: names for humans

Source: [lines 355–366](../alloy-core.js#L355-L366)

This turns `max_Mn` into "Mn max 0.15 wt%", `cap_SCR_MIX6` into "Mixed 6xxx scrap (SCR-MIX6) max 40% of charge", and so on. Each `if` tests one name pattern:

```js
if ((m = row.match(/^(min|max)_(.+)$/))) return ...
```

The double parentheses are deliberate: the assignment `m = …` happens inside the `if`, and its result (the match, or `null`) is what gets tested. `m[1]` is `'min'` or `'max'`, and `m[2]` is the element. `itemLabel` finds the item whose sanitized id matches.

## 11. `marginals`: what relaxing each limit would save

Source: [lines 368–387](../alloy-core.js#L368-L387)

For every binding constraint, this re-solves the cost LP with that one limit loosened by a small step, and reports the saving:

| Row kind | Step |
| --- | --- |
| `min_e` | min −0.01 wt% |
| `max_e` | max +0.01 wt% |
| `cap_…` | cap +1% of charge |
| `grpmin_…` / `grpmax_…` | melt mix limit ±1% of melt |
| `avail_…` | +1,000 lbs available |

```js
const res = runHighs(highs, buildLP(p, { mode: 'cost', limitShift: shift }));
const sv = base.cost - res.ObjectiveValue;
out.push({ row: key, label: describeRow(key, p), step, saving: Math.abs(sv) < 0.5 ? 0 : sv, dual: b.dual });
```

Why re-solve instead of using the dual? A dual is only exact for an infinitely small change. Re-solving with a real step gives an honest dollar figure, and with 50 items each re-solve takes a few milliseconds. Savings under $0.50 are shown as $0, and the list is sorted biggest first.

> **Known bug: item caps and availability always show $0 saving.** The binding row name is sanitized: `cap_SCR_6061_CHIP`. This function stores the step under that name, `shift['cap_SCR_6061_CHIP'] = 1`. But `buildLP` looks the step up under the raw id, `shift['cap_SCR-6061-CHIP']`, which doesn't exist, so it finds nothing. The re-solve is identical to the base and the saving is $0. The same happens for `avail_`. It only bites when an id contains characters other than letters, digits and `_`, and every sample id contains `-`.
>
> The fix is to make both sides use the same key, for example by having `buildLP` look up `shift[rname(`cap_${it.id}`)]`. The R Shiny version maps the names correctly; it reports, for example, $284 for raising the foil cap by 1%.

## 12. `elasticDiagnose(highs, p)`: why is it infeasible?

Source: [lines 389–411](../alloy-core.js#L389-L411)

When no charge exists, this solves two elastic LPs:

1. **`spec`:** allow chemistry limits to be violated, at a penalty. The answer says which elements must go out of spec, and by how much.
2. **`inventory`:** allow buying more stock, raising caps and moving melt mix limits. The answer says what to buy or loosen.

The loop then reads every slack variable with a positive value and turns it into a sentence:

```js
if ((m = name.match(/^sL_(.+)$/))) v.push({ kind: 'spec', text: `${m[1]} below min by ${(amt / M * 100).toFixed(3)} wt%`, ... });
else if ((m = name.match(/^sB_(.+)$/))) v.push({ kind: 'inventory', text: `Need ${...} lbs more of ${itemLabel(p, m[1])}`, ... });
```

Slack is measured in lbs of element, so dividing by `M` × 100 converts it to wt%. The `sF` branch handles a "furnace fill" slack that `buildLP` never creates; it is dead code.

## 13. `withoutMandates(sc)`

Source: [lines 417–424](../alloy-core.js#L417-L424)

```js
const { lockLbs, minLbs, ...rest } = o; if (Object.keys(rest).length) ov[id] = rest;
```

This is *rest destructuring*: it pulls out `lockLbs` and `minLbs` and collects everything else into `rest`. The result is a copy of the scenario with must-use quantities removed but exclusions kept. `solveScenario` solves it to compute the "extra cost of must-use items", and to tell the user whether must-use items cause an infeasibility.

## 14. `solveScenario(highs, sc, opts)`: the main entry point

Source: [lines 425–500](../alloy-core.js#L425-L500)

This is the only function the page needs. Its options:

| Option | Default | Meaning |
| --- | --- | --- |
| `mode` | `'target'` | `'cost'` = cheapest only; `'target'` = cheapest, then closest to target |
| `costTolPct` | `5` | how much above the cheapest cost "closest to target" may spend, in % |
| `marginals` | on | set `false` to skip the savings re-solves (faster; used while dragging a pin) |
| `baseline` | none | reuse an already-solved unpinned charge (used while dragging a pin) |

The page passes the Objective and Cost tolerance boxes in explicitly. The defaults matter only for direct callers such as the tests.

### Step by step

1. **Validate.** On errors, return `{ status: 'invalid', validation }` at once.
2. **Prepare** `p`, and compute `classConflicts` (section 5).
3. **Cheapest charge.** Build and solve the cost LP (`r1`).
4. **Must-use comparison.** If any item is must-use, also solve without the must-use quantities. The difference is the must-use premium.
5. **Baseline for pins.** If anything is pinned, solve the same scenario with no pins, using the same objective (`objectiveSolve`). Every pin comparison is against this. `opts.baseline` skips the work when the caller already has one.
6. **Infeasible?** If the cheapest LP has no solution, run `elasticDiagnose`. Then add whether must-use items or pins are the cause (the scenario is solvable without them), and return `{ status: 'infeasible', diagnosis, ... }`.
7. **Closest to target.** In target mode, solve again: minimise target distance, with cost capped.

   ```js
   const cap = hasPins && baseline.feasible ? Math.max(costOnly.cost, baseline.cost) : costOnly.cost * (1 + tol);
   ```

   Without pins, the budget is the cheapest cost + tolerance (5% by default). With pins, the budget is the larger of the pinned cheapest cost and what the unpinned charge actually cost. Otherwise a pin would raise the cheapest cost, widen the budget, and let the solver reshuffle the charge for reasons unrelated to the pin.
8. **Stabilise pinned charges.** Solve the `'stable'` LP. Among charges exactly as cheap (and as close to target) as the pinned answer, take the one nearest the baseline. Then `pinChanges` computes the differences.
9. **Package the output.** Explanations (binding, reduced costs, marginals) come from the *cheapest* solve, because they explain cost. Each model actually solved is also listed in `models`, with a title and a one-line note, so the page can show them all. The stage 2 note states the actual cost cap, e.g. "cost capped at $159,518 (costcap row): cheapest + 5% tolerance".

### What comes back (optimal case)

| Field | Contents |
| --- | --- |
| `status` | `'optimal'` |
| `mode` | `'target'` or `'cost'` (the mode actually used; target needs at least one element with a target) |
| `result` | the recipe to show: `recipe`, `chem`, `cost`, `meltLbs`, `chargeLbs`, `groupShare`, ... (from `parse`) |
| `cheapest` | the cost-only result (for "cheapest is $X") |
| `binding` | binding rows with readable `label`s |
| `marginals` | savings per binding limit (section 11) |
| `reducedCosts` | for each unused item: current price and `enterBelow`, the price at which it would start to be used (price − reduced cost) |
| `mandates` | must-use items and their extra cost, or `null` |
| `pins` | pin info from `pinChanges`, or `null` |
| `classConflicts` | from section 5 |
| `models` | every LP solved for this result, in order: `{ key, title, note, lp }`. `key` is `'cost'` (stage 1), `'target'` (stage 2, closest to target) or `'stable'` (closest to the unpinned charge, when pinned). For infeasible results it holds the cost model plus the elastic diagnosis models (`'elastic_spec'`, `'elastic_inventory'`). The Advanced tab shows each one |
| `lp`, `lpTarget`, `lpStable` | the same LP texts as plain fields: stage 1, stage 2 (or `null`), and the stable model (or `null`) |
| `validation` | errors (none) and warnings |

## 15. `objectiveSolve(highs, p, target, tol)`

Source: [lines 502–510](../alloy-core.js#L502-L510)

A compact version of steps 3 and 7, reused to solve the unpinned baseline the same way as the main charge. It returns `null` if infeasible, otherwise `{ costOnly, final, dev }`, where `dev` is the target-distance objective value.

## 16. `pinChanges(sc, final, baseline)`

Source: [lines 512–526](../alloy-core.js#L512-L526)

```js
const before = Object.fromEntries(baseline.result.recipe.map(r => [r.id, r.lbs]));
info.delta = final.cost - baseline.cost;
info.changes = final.recipe.map(r => {
  const from = before[r.id] || 0, d = r.lbs - from;
  return { id: r.id, name: r.name, melt_class: r.melt_class, from, to: r.lbs, dLbs: d, dCost: d * r.unitCost };
}).filter(c => Math.abs(c.dLbs) >= 0.5);
```

For each item, this compares lbs with and without the pins. The cost change of an item is its lbs change × its price, so the item changes always add up to the total `delta`; a test checks this. Changes under 0.5 lb are dropped as noise. The page uses `changes` for the "Change vs unpinned" column, and `delta` / `deltaPct` for the pin summary.

## 17. `heelChemFromAlloy(alloy, elements)`

Source: [lines 528–538](../alloy-core.js#L528-L538)

This gives a sensible default heel chemistry when the user picks a heel alloy. For each element, it uses the target, else the middle of the range, else half the max, else the min, else 0. The chained `? :` operators read as an if / else-if ladder:

```js
out[e] = t ?? (mn !== null && mx !== null ? (mn + mx) / 2 : mx !== null ? mx / 2 : mn ?? 0);
```

## 18. Exporting the API

Source: [lines 540–543](../alloy-core.js#L540-L543)

```js
const api = { VERSION, CLASS_GROUPS, pinChanges, groupLimits, classLimitConflicts, heelChemFromAlloy,
  withoutMandates, MELT_CLASSES, validateScenario, prepare, buildLP, solveScenario, describeRow };
if (typeof module !== 'undefined' && module.exports) module.exports = api;
else root.AlloyCore = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
```

`{ VERSION, prepare }` is shorthand for `{ VERSION: VERSION, prepare: prepare }`. In Node, `module` exists, so the API is exported for `require`. In a browser it doesn't, so the API is attached to the global object as `AlloyCore`. `globalThis` is the standard name for that global object (`window` in browsers). Anything not listed here, such as `parse` or `runHighs`, stays private.

---

## Try it yourself

After `npm install`, run this from the project folder to solve 6061 and print the recipe:

```bash
node -e "
const Core = require('./alloy-core.js'), S = require('./sample-data.js');
require('highs')().then(highs => {
  const out = Core.solveScenario(highs, S.scenario('6061'), { mode: 'cost' });
  console.log(out.status, Math.round(out.result.cost));
  for (const r of out.result.recipe) if (r.lbs > 1) console.log(r.id.padEnd(14), Math.round(r.lbs));
  console.log(out.lp.split('\n').slice(0, 6).join('\n'));   // the start of the LP text
});"
```

Things to try:
- Change `'cost'` to `'target'`.
- Add `chemPins: { Mg: 1.1 }` with `S.scenario('6061', { chemPins: { Mg: 1.1 } })`, then print `out.pins.changes`.
- Exclude a scrap with `{ overrides: { 'SCR-MIX6': { exclude: true } } }` and watch the cost rise.
