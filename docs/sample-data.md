# sample-data.js: the data the app starts with

[`sample-data.js`](../sample-data.js) contains no logic worth worrying about. It's the app's built-in dataset: 50 inventory items, 10 target alloys and one furnace. It's a good first file to read, because its shapes (an item, an alloy, a scenario) are what every other file passes around.

All of it is **synthetic**: prices and chemistries are invented, but realistic for each grade. Alloy limits approximate the Aluminum Association registrations and should be checked against real specs before real use.

## The overall approach

The file uses the same "works in the browser and in Node" wrapper as `alloy-core.js` (see the IIFE primer in [README.md](README.md#primer-1-javascript-youll-meet-in-this-code)). It defines a few constants and a `scenario()` function that assembles a ready-to-solve scenario, then publishes them:

```js
const api = { elements, inventory, alloys, furnaces, heelComp, scenario };
if (typeof module !== 'undefined' && module.exports) module.exports = api;   // Node: require('./sample-data.js')
else root.AlloySample = api;                                                 // browser: window.AlloySample
```

## Elements and the `c()` shorthand

Source: [lines 8–9](../sample-data.js#L8-L9)

```js
const elements = ['Si', 'Fe', 'Cu', 'Mn', 'Mg', 'Cr', 'Zn', 'Ti', 'Zr'];
const c = (Si, Fe, Cu, Mn, Mg, Cr, Zn, Ti, Zr = 0) => ({ Si, Fe, Cu, Mn, Mg, Cr, Zn, Ti, Zr });
```

`elements` is the list of tracked elements; aluminum is the balance. `c()` is a helper so 50 compositions don't each have to spell out nine property names:

- **Positional arguments** become named properties. `{ Si, Fe }` is shorthand for `{ Si: Si, Fe: Fe }`.
- **`Zr = 0` is a default parameter.** Most materials contain no zirconium, so the ninth argument can be left out.

`c(0.04, 0.08, 0.002, 0.002, 0.001, 0.001, 0.005, 0.005)` gives `{ Si: 0.04, Fe: 0.08, …, Zr: 0 }`, in wt%.

## Inventory items

Source: [lines 11–66](../sample-data.js#L11-L66)

One example from each kind:

```js
{ id: 'PRI-1020', name: 'P1020 primary ingot', melt_class: 'primary',
  comp: c(0.04, 0.08, 0.002, 0.002, 0.001, 0.001, 0.005, 0.005), availableLbs: 500000, cost: 1.32, recovery: 0.995 },
{ id: 'HRD-MG', name: 'Magnesium ingot 99.8', melt_class: 'hardener',
  comp: c(0.01, 0.02, 0.005, 0.01, 99.8, 0, 0.01, 0), availableLbs: 15000, cost: 2.60, recovery: 0.95, elementRecovery: { Mg: 0.92 } },
{ id: 'SCR-MIX6', name: 'Mixed 6xxx scrap', melt_class: 'purchased_scrap',
  comp: c(0.70, 0.45, 0.25, 0.12, 0.85, 0.08, 0.15, 0.03), availableLbs: 200000, cost: 0.84, recovery: 0.94, maxPct: 40 },
```

| Field | Required | Meaning |
| --- | --- | --- |
| `id` | yes | unique code. It becomes part of LP names after `-` → `_` (see [alloy-core.md](alloy-core.md#vnameid-and-rnames-safe-names)) |
| `name` | yes | shown in the UI |
| `melt_class` | yes | `primary`, `hardener`, `internal_scrap` or `purchased_scrap`. Drives grouping, colours and the melt mix limits |
| `comp` | yes | composition in wt% for each element |
| `availableLbs` | yes | stock on hand; the solver can't charge more |
| `cost` | yes | $/lb landed cost |
| `recovery` | yes | fraction of charged lbs that becomes metal. 0.94 means 6% is lost as dross and oxide |
| `elementRecovery` | no | per-element override: some elements burn off faster than aluminum. Mg in magnesium ingot recovers at 92% |
| `maxPct` | no | cap on this item's share of the melt, in %. Used for dirty or uncertain scrap |
| `minLbs`, `maxLbs` | no | per-heat usage limits (the core supports them; the sample data doesn't use them) |

The list is grouped by comments:

| Section | Count | Examples |
| --- | --- | --- |
| primary | 5 | P1020, P0303 high-purity, P1535 commercial, sows |
| hardeners and alloying additions | 13 | Al-50Si, silicon metal, magnesium, Al-50Cu, Mn and Cr tablets, zinc, Al-10Zr, Ti-B rod |
| internal returns (own scrap, known chemistry) | 11 | 6061, 6063, 2024, 5052, 7075, 7055 returns; saw chips; dross concentrate |
| purchased scrap | 21 | extrusion scrap, UBC shred, can stock clips, litho, EC wire, foil, old sheet, aerospace clips, old cast, pistons, auto shred, turnings |

Dirty grades (dross, foil, turnings, shred, old cast) have low recovery and a `maxPct` cap. Without caps, a cost-minimising solver would happily fill the furnace with the cheapest, dirtiest scrap.

## Alloys

Source: [lines 68–81](../sample-data.js#L68-L81)

```js
const L = (min, max, target) => ({ min: min ?? null, max: max ?? null, target: target ?? null });
const ZR = L(null, 0.05); // others, each
{ code: '6061', name: 'AA 6061', limits: { Si: L(0.40, 0.80, 0.62), Fe: L(null, 0.70), ..., Zr: ZR } },
```

`L()` builds one element's limit. Any part can be `null`:

- `L(0.40, 0.80, 0.62)`: min 0.40, max 0.80, aim 0.62 wt%.
- `L(null, 0.70)`: only a maximum. `min ?? null` turns a missing argument (`undefined`) into `null`, the "no limit" value the core expects.
- An element left out of `limits` entirely has no limit at all.

The ten alloys are 2024, 3003, 5052, 5083, 6061, 6063, 6082, 7055, 7075 and A356. Zirconium is limited to 0.05% in every alloy that doesn't register it, the standard "others, each" limit. This stops Zr-bearing 7xxx scrap from leaking into other alloys unnoticed. 7055 has a real Zr range (0.08–0.25).

## Furnace and heel

Source: [lines 83–88](../sample-data.js#L83-L88)

```js
const furnaces = [
  { id: 'F1', name: 'Reverb furnace 1', minLbs: 180000, maxLbs: 200000, heelLbs: 20000, meltLbs: 180000 }
];
const heelComp = c(0.45, 0.20, 0.02, 0.03, 0.55, 0.01, 0.03, 0.02);
```

- **`minLbs` / `maxLbs`:** the furnace's working range for the melt, heel included.
- **`heelLbs`:** metal left from the previous heat. It's already in the furnace and costs nothing now, but its chemistry counts.
- **`meltLbs`:** a fixed melt weight. When it's set, the solver hits exactly this weight. When it's `null`, the solver may pick anything between min and max.
- **`heelComp`:** the default heel chemistry, here typical of a 6063 heel. On the page, the heel chemistry boxes are refilled from whichever heel alloy the user picks.

## `scenario(alloyCode, extra)`: build a ready-to-solve scenario

Source: [lines 90–100](../sample-data.js#L90-L100)

```js
function scenario(alloyCode = '6061', extra = {}) {
  const f = furnaces[0];
  return Object.assign({
    name: `${alloyCode} baseline`,
    elements: elements.slice(),
    inventory: JSON.parse(JSON.stringify(inventory)),
    alloy: JSON.parse(JSON.stringify(alloys.find(a => a.code === alloyCode))),
    furnace: { ...f, heelAlloy: '6063', heelComp: { ...heelComp } },
    overrides: {}
  }, extra);
}
```

**Copies everywhere.** Callers change scenarios: the page sets the heel, and a test raises a price. If the scenario shared objects with the module's constants, one change would leak into every later scenario. So each part is copied:

- `elements.slice()` copies an array.
- `JSON.parse(JSON.stringify(x))` is a quick *deep* copy. It copies nested objects too, which `{ ...x }` (a *shallow* copy, one level only) doesn't.
- `{ ...f, heelAlloy: … }` copies the furnace and adds fields.

**`Object.assign(base, extra)`** copies `extra`'s properties onto the base. This is how tests add overrides in one line:

```js
Sample.scenario('6061', { overrides: { 'SCR-UBC': { lockLbs: 20000 } }, chemPins: { Mg: 1.10 } })
```

### The full scenario shape

This is the object `AlloyCore.solveScenario` expects. The page's Advanced tab shows it as JSON, and you can edit and re-solve it there.

| Key | Contents |
| --- | --- |
| `name` | label only |
| `elements` | `['Si', 'Fe', …]` |
| `inventory` | array of items (above) |
| `alloy` | `{ code, name, limits: { Si: { min, max, target }, … } }` |
| `furnace` | `{ minLbs, maxLbs, heelLbs, meltLbs, heelAlloy, heelComp: { Si: …, … } }` |
| `overrides` | per item id, any of:<br/>`{ exclude: true }`<br/>`{ minLbs: N }` (must use at least N)<br/>`{ lockLbs: N }` (must use exactly N)<br/>`{ cost: N }` (price override)<br/>`{ availableLbs: N }` |
| `chemPins` | `{ Mg: 1.10 }`: hold that element at exactly this wt% |
| `classLimits` | `{ primary: { min, max }, internal_scrap: { … }, scrap: { … } }` in % of melt; missing = 0–100 |

`chemPins` and `classLimits` aren't set by `scenario()`; the page and tests add them, and the core treats them as empty when missing.

## Things to try

Add an item and an alloy, then reload the page: they appear in the inventory drawer and the alloy dropdown with no other change. Run `npm test` afterwards. The first tests check that every alloy still solves in spec, so a typo in a composition shows up quickly.
