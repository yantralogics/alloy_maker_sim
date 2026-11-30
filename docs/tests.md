# Tests: alloy-tests.js, test/run-tests.js and package.json

The solver's answers have to be right, and "right" is checkable: an answer is wrong if its chemistry is out of spec, it uses more stock than exists, or it breaks a rule the user set. The test suite checks these things automatically, on every alloy and on many edge cases.

| File | Role |
| --- | --- |
| [`alloy-tests.js`](../alloy-tests.js) | The tests themselves: one function, `runTests(highs, Core, Sample)`, that returns a list of pass/fail results |
| [`test/run-tests.js`](../test/run-tests.js) | Runs those tests in Node.js and prints them; used by `npm test` |
| [`package.json`](../package.json) | Declares the `npm test` and `npm run serve` commands and the `highs` dependency for Node |

## The overall approach

1. **The same tests run in two places.** `alloy-tests.js` uses the browser/Node wrapper (see the README primer). The page's Advanced → "Run tests" button calls it with the in-page solver; `npm test` calls it with the Node solver. Both use the identical HiGHS build, so a pass in Node means a pass in the browser.
2. **Independent checks.** A test shouldn't trust the code it's testing. The key helper, `recompute`, recalculates the melt chemistry from the recipe by itself, straight from the scenario's raw data, without using any solver internals. If the LP were built wrong, the solver's own report might still look consistent, but the recomputed chemistry would expose it.
3. **No test framework.** Rather than installing Jest or Mocha, the file defines three tiny helpers. This keeps the project dependency-free and lets the same code run in the page.

## The helpers

Source: [lines 3–29](../alloy-tests.js#L3-L29)

```js
const results = [];
const t = (name, fn) => {
  try { const detail = fn(); results.push({ name, pass: true, detail: detail || '' }); }
  catch (e) { results.push({ name, pass: false, detail: e.message }); }
};
const assert = (c, m) => { if (!c) throw new Error(m); };
const near = (a, b, tol, m) => assert(Math.abs(a - b) <= tol, `${m}: ${a} vs ${b}`);
```

- **`t(name, fn)` defines and runs one test.** If `fn` finishes, the test passes, and whatever `fn` returns becomes the detail text, e.g. a cost. If `fn` throws, the test fails with the error message. `try/catch` is what turns a crash into a recorded failure, so one broken test doesn't stop the rest.
- **`assert(condition, message)` throws when the condition is false.**
- **`near(a, b, tol, message)` compares decimals with a tolerance.** Solvers return numbers like 189999.99996; testing `=== 190000` would fail for no real reason.

```js
function recompute(sc, recipe) {
  const f = sc.furnace; let M = f.heelLbs; const el = {};
  for (const e of sc.elements) el[e] = f.heelLbs * (f.heelComp[e] || 0) / 100;
  for (const r of recipe) {
    const it = sc.inventory.find(i => i.id === r.id);
    M += r.lbs * it.recovery;
    for (const e of sc.elements) el[e] += r.lbs * (it.comp[e] || 0) / 100 * (it.elementRecovery?.[e] ?? it.recovery);
  }
  return { M, pct: Object.fromEntries(sc.elements.map(e => [e, el[e] / M * 100])) };
}
```

`recompute` starts from the heel, then adds each recipe item's recovered metal and element lbs, and returns the melt mass and each element's wt%. `inSpec(sc, pct)` then checks every element against the alloy's min and max.

## What the tests cover

| Test (by name) | What it proves |
| --- | --- |
| *`<alloy>`: optimal, in spec, within furnace and inventory limits* (one per alloy) | Every sample alloy solves. The recomputed chemistry is in spec, the melt is in the furnace range, no item exceeds its stock or cap, and the cost equals Σ lbs × price |
| Target mode stays within cost tolerance and is closer to target | "Closest to target" costs at most 0.5% more (the tolerance this test passes) and really is closer |
| Locked quantity is honoured / Excluded item is not used | "Must use, exactly" and "Exclude" work |
| Raising a used scrap price never lowers total cost | A basic sanity property of cost minimisation |
| Binding constraints have positive marginal value | Every reported saving is ≥ 0 |
| Infeasible case is diagnosed with actionable relaxations | Making 6063 from dirty scrap only fails, and the diagnosis lists elements out of spec |
| Inventory shortfall diagnosis suggests purchase quantity | With too little stock, the diagnosis says how much more to buy |
| Must-use (at least) item appears with at least that quantity | Minimum quantities hold, chemistry is still in spec, and the premium is reported |
| Must-use above availability is rejected before solving | Validation catches it |
| Infeasibility caused by must-use items is identified | The diagnosis says the scenario works without them |
| Heel alloy and weight feed the chemistry | The heel's mass and chemistry are counted; an empty furnace also works |
| Heel plus must-use items larger than the furnace is rejected | Validation catches it |
| Pinned chemistry is hit exactly and its cost impact reported | Pins are hit to 0.0001 wt%; in cheapest-only mode a pin never lowers cost; the % change is consistent |
| Pin changes per item add up to the cost change and the baseline recipe | The "Change vs unpinned" column is arithmetically exact |
| Pinning an element at its unpinned value changes nothing | Guards the "equally cheap recipes" fix: a no-op pin moves under 5 lbs and costs nothing |
| Reusing a baseline gives the same pinned result | The drag preview's shortcut matches the full solve |
| Every model solved is returned for display, in order | Cost mode returns 1 model; target mode 2, with stage 2 really containing `tgt_` rows, `dP` variables and `costcap`; a pin adds the stable model; infeasible results include the elastic models |
| Unreachable pin is diagnosed as the cause | |
| Default melt-mix limits (0–100 %) add no constraints | The LP has no `grp` rows by default |
| Melt-mix min / max limits are honoured | Shares are recomputed and checked |
| Must-use items above a melt-mix max are flagged / … crowding out a melt-mix min are flagged | The conflict detection blames the right items, with no false alarms |
| Melt-mix limits that cannot hold are rejected | min > max, impossible sums, values over 100 |
| Melt weight is hit exactly; blank lets the furnace range decide | |
| Melt weight outside the furnace range is rejected | |
| Validation rejects bad input | Recovery > 1, compositions over 100% |

Most tests follow the same three steps:

1. **Arrange:** build a scenario, often with `Sample.scenario('6061', { overrides: … })`.
2. **Act:** call `Core.solveScenario(...)`.
3. **Assert:** check the result with `assert` and `near`, usually against `recompute`.

Tests that aren't about the savings table pass `marginals: false`, which skips the extra re-solves and keeps the suite fast.

**Not covered:** no test checks that the item-cap and availability savings in "Why this recipe" are right. That's how the bug described in [alloy-core.md → marginals](alloy-core.md#11-marginals-what-relaxing-each-limit-would-save) got through. A good first test to write would assert that raising a binding cap by 1% saves more than $0.

## test/run-tests.js: the Node runner

```js
const Core = require('../alloy-core.js'), Sample = require('../sample-data.js'), { runTests } = require('../alloy-tests.js');
require('highs')().then(highs => {
  const r = runTests(highs, Core, Sample);
  for (const x of r) console.log(x.pass ? 'PASS' : 'FAIL', x.name, '—', x.detail);
  const out = Core.solveScenario(highs, Sample.scenario('6061'));
  console.log(JSON.stringify({ mode: out.mode, cost: out.result.cost, ... }, null, 0));
  process.exit(r.every(x => x.pass) ? 0 : 1);
});
```

1. **`require`** loads the three shared files. They export through `module.exports` when running in Node.
2. **`require('highs')`** loads the solver from `node_modules` (installed by `npm install`). Calling it returns a Promise of the solver, just like `Module()` in the browser.
3. **It prints every result**, then a one-line JSON summary of a 6061 solve. That's handy for spotting changes between runs.
4. **The exit code.** `process.exit(0)` means success and `1` means failure. Tools like CI systems read the exit code to decide whether a check passed.

## package.json

```json
{
  "scripts": { "test": "node test/run-tests.js", "serve": "python3 -m http.server 8000" },
  "devDependencies": { "highs": "1.15.2" }
}
```

- **`npm test`** runs `node test/run-tests.js`.
- **`npm run serve`** starts a small local web server. The page needs one, because browsers won't load `highs.wasm` from a `file://` URL.
- **`devDependencies`** lists packages only needed for development. `highs` is used by the Node tests, and the browser uses its own copy (`highs.js`, `highs.wasm`). The exact version pin (`1.15.2`, no `^`) keeps Node and the browser on the same solver build.
- **`package-lock.json`** records the exact installed versions. `node_modules/` is excluded from git by `.gitignore`.

## Running them

```bash
npm install     # once: downloads the highs package into node_modules
npm test        # prints PASS/FAIL per test; exit code 1 if any failed
```

Or open the page, go to **Advanced → Solver tests**, and press **Run tests**.
