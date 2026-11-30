# Developing the LP model, step by step

This guide builds the app's optimisation model from scratch: from "we need to make 6061 in this furnace" to the exact equations the code sends to the solver. Each step adds one idea, explains *why* it's written the way it is, and shows where it lives in [`alloy-core.js`](../alloy-core.js).

You don't need a background in optimisation. You need a little algebra, and ideally the five-minute primer in [README.md](README.md#primer-2-linear-programming-in-five-minutes). For how the code is organised, read [alloy-core.md](alloy-core.md) alongside this.

Every number in the worked examples was produced by running the app's real code on the small **demo scenario** below. You can reproduce them; see [Reproducing the examples](#reproducing-the-examples).

## The demo scenario

Two materials, two elements, one furnace:

| Material | Price | Recovery | Si wt% | Fe wt% | Limit |
| --- | --- | --- | --- | --- | --- |
| Ingot (primary) | $1.32/lb | 0.995 | 0.04 | 0.08 | 200,000 lbs available |
| Scrap (purchased) | $0.84/lb | 0.94 | 0.70 | 0.45 | 200,000 lbs available; at most 40% |

- **Alloy limits:** Si 0.20–0.60 wt% (aim 0.45), Fe at most 0.35 wt%.
- **Furnace:** melt weight fixed at 100,000 lbs.
- **Heel:** 10,000 lbs already in the furnace, with Si 0.45 and Fe 0.20 wt%.

Scrap is much cheaper but dirtier. The model's job is to decide how much of each to charge.

---

## Step 0: State the problem in words

> Choose how many lbs of each available material to put in the furnace so that the molten metal:
> 1. weighs what the furnace needs,
> 2. has every element inside the alloy's limits,
> 3. doesn't use more of any material than we have, or more than its usage rules allow,
>
> at the **lowest total cost**.

Writing it in words first matters. Every phrase becomes either a variable, a constraint or the objective, and anything left out of the sentence will be left out of the model.

## Step 1: Choose the decision variables

The solver may change only the decision variables. We need:

| Variable | Meaning | Code name |
| --- | --- | --- |
| $x_i$ | lbs of material $i$ **charged** (before melt loss) | `x_ING`, `x_SCR_6061_INT`, … |
| $M$ | lbs of molten metal in the furnace, **heel included** | `M` |

Two choices here aren't obvious:

- **Charged lbs, not melted lbs.** Operators weigh what goes *into* the furnace, and prices are per lb bought. Melt loss is applied inside the constraints instead.
- **$M$ is a variable even though it's often fixed.** When the furnace has a working range (say 180,000–200,000 lbs), the solver can choose the batch size. When the user fixes the melt weight, $M$ simply gets equal lower and upper bounds. The same model covers both cases.

Every variable is non-negative: you can't charge −500 lbs.

## Step 2: Collect the parameters (the given numbers)

| Symbol | Meaning | Where it comes from |
| --- | --- | --- |
| $c_i$ | price of material $i$, $/lb | `cost` (or a price override) |
| $r_i$ | recovery: fraction of charged lbs that becomes metal | `recovery` |
| $a_{ie}$ | wt% of element $e$ in material $i$ | `comp` |
| $\rho_{ie}$ | recovery of element $e$ from material $i$ (defaults to $r_i$) | `elementRecovery` |
| $H$, $h_e$ | heel lbs and heel wt% of element $e$ | furnace and heel inputs |
| $L_e$, $U_e$, $T_e$ | min, max and target wt% of element $e$ | the alloy spec |
| $\text{avail}_i$ | lbs on hand | `availableLbs` |
| $p_i$ | cap on material $i$, in % | `maxPct` |

One derived number does most of the work: **element lbs reaching the melt per lb charged**,

$$k_{ie} = \frac{a_{ie}}{100}\,\rho_{ie}$$

For scrap Si: $k = 0.70/100 \times 0.94 = 0.00658$, so every lb of scrap charged puts 0.00658 lbs of Si into the melt. For magnesium ingot in the real data: $99.8/100 \times 0.92 = 0.918$ lbs of Mg per lb charged, because Mg burns off faster than aluminum.

*In code:* `prepare()` computes `k[e]` for every item ([alloy-core.js:175-180](../alloy-core.js#L175-L180)).

## Step 3: Mass balance: what the melt weighs

The melt is the heel plus the metal recovered from everything charged:

$$M = H + \sum_i r_i\,x_i$$

LP solvers want variables on the left and constants on the right:

$$M - \sum_i r_i\,x_i = H$$

**Demo:** `mass: 1 M - 0.995 x_ING - 0.94 x_SCR = 10000`

This single equation links the charge to the melt. Without it, $M$ would just be a free number.

## Step 4: Chemistry limits: turning a percentage into a linear constraint

This is the most important modelling step. The requirement "Si is at least 0.20 wt%" is a **ratio**:

$$\frac{\text{Si lbs in melt}}{M} \times 100 \;\ge\; L_\text{Si}$$

Si lbs in the melt come from the heel ($H h_\text{Si}/100$, a constant) plus the charge ($\sum_i k_{i,\text{Si}}\,x_i$). The trouble is that the constraint divides by $M$, which is a variable, and dividing by a variable isn't linear. Solvers for linear programs can't handle it.

**The fix: multiply both sides by $M$**, which is positive:

$$\frac{H h_e}{100} + \sum_i k_{ie}\,x_i \;\ge\; \frac{L_e}{100}\,M$$

Now everything is a constant times a variable. Move the variables left and the heel constant right:

$$\sum_i k_{ie}\,x_i \;-\; \frac{L_e}{100}\,M \;\ge\; -\frac{H h_e}{100}$$

The maximum is the same with $\le$ and $U_e$. This "multiply through by the denominator" trick only works because $M > 0$. Multiplying an inequality by a negative number would flip it.

**Demo:** the heel holds $10{,}000 \times 0.45/100 = 45$ lbs of Si and $20$ lbs of Fe:

```
min_Si: 0.000398 x_ING + 0.00658 x_SCR - 0.002 M  >= -45
max_Si: 0.000398 x_ING + 0.00658 x_SCR - 0.006 M  <= -45
max_Fe: 0.000796 x_ING + 0.00423 x_SCR - 0.0035 M <= -20
```

Fe has no minimum, so it gets no `min_Fe` row. Writing only the rows that exist keeps the model small.

*In code:* [alloy-core.js:224-239](../alloy-core.js#L224-L239).

## Step 5: Inventory and usage rules

**Availability and user choices become bounds** on each $x_i$, a lower and an upper limit:

$$\text{lo}_i \le x_i \le \text{hi}_i$$

| User choice | lo | hi |
| --- | --- | --- |
| Optimizer decides | 0 | available lbs |
| Must use, at least $N$ | $N$ | available lbs |
| Must use, exactly $N$ | $N$ | $N$ |
| Exclude | variable removed from the model entirely | |

Bounds are cheaper for the solver than general constraints, so simple limits are always written as bounds.

**Percentage caps** stop the solver filling the furnace with cheap dirty scrap:

$$x_i \le \frac{p_i}{100}\,M \quad\Longrightarrow\quad x_i - \frac{p_i}{100}\,M \le 0$$

Again, multiplying through by $M$ keeps it linear. **Demo:** `cap_SCR: 1 x_SCR - 0.4 M <= 0`.

> **A subtlety worth knowing.** The cap compares *charged* lbs of the item with the *melt* weight $M$, not with the total charge. The app's label says "max 40% of charge". Charged lbs are about 1–8% larger than melted lbs because of melt loss, so the effective share of the charge is slightly below the cap. This matches the PRD's formulation ($x_i \le p_i M$) and the tests. Just read the cap as "% of melt weight".

*In code:* bounds at [alloy-core.js:277-287](../alloy-core.js#L277-L287), caps at [alloy-core.js:247-253](../alloy-core.js#L247-L253).

## Step 6: Furnace capacity

$$M_\text{min} \le M \le M_\text{max}$$

This is a bound on $M$. A fixed melt weight sets $M_\text{min} = M_\text{max}$. In the demo, `100000 <= M <= 100000`.

## Step 7: Melt mix limits (class shares)

Planners also want rules like "at least 25% of the melt must be primary" or "no more than 70% scrap". Let $G$ be the set of materials in a class (primary; internal scrap; or all scrap = internal + purchased). The recovered metal from $G$ as a share of the melt:

$$\frac{\sum_{i \in G} r_i\,x_i}{M} \times 100 \;\ge\; \text{min}_G$$

This is the same ratio problem as chemistry, with the same fix:

$$\sum_{i \in G} r_i\,x_i - \frac{\text{min}_G}{100}\,M \;\ge\; 0$$

The maximum works the same way. Defaults of 0% and 100% can never bind, so the code doesn't write those rows at all; a test checks this.

*In code:* `grpmin_…` / `grpmax_…` rows, [alloy-core.js:254-264](../alloy-core.js#L254-L264).

## Step 8: The objective, and the complete cost model

Minimise what we pay for the charge:

$$\min \; \sum_i c_i\,x_i$$

The heel costs nothing now; it was paid for in an earlier heat. Putting steps 3–8 together gives the whole **cost model**:

$$
\begin{aligned}
\min\quad & \sum_i c_i x_i \\
\text{s.t.}\quad & M - \textstyle\sum_i r_i x_i = H && \text{(mass)}\\
& \textstyle\sum_i k_{ie} x_i - \tfrac{L_e}{100} M \ge -\tfrac{H h_e}{100} && \text{for elements with a min}\\
& \textstyle\sum_i k_{ie} x_i - \tfrac{U_e}{100} M \le -\tfrac{H h_e}{100} && \text{for elements with a max}\\
& x_i - \tfrac{p_i}{100} M \le 0 && \text{for capped items}\\
& \textstyle\sum_{i\in G} r_i x_i - \tfrac{\text{min}_G}{100} M \ge 0,\;\; \le \text{ for max} && \text{for set melt mix limits}\\
& \text{lo}_i \le x_i \le \text{hi}_i,\quad M_\text{min} \le M \le M_\text{max}
\end{aligned}
$$

**Demo solution** (`mode: 'cost'`):

| | Ingot | Scrap | Cost | Si | Fe |
| --- | --- | --- | --- | --- | --- |
| Cheapest charge | 52,663 lbs | 40,000 lbs | $103,116 | 0.329 wt% | 0.231 wt% |

Reading it: scrap is $0.48/lb cheaper, so the solver uses as much as allowed. It stops at exactly 40,000 lbs, the 40% cap, so **the cap is binding**. Si and Fe both sit comfortably inside their limits, so they are *not* binding. Ingot fills the rest of the furnace.

What if the cap were 50%? The model gives 43,216 lbs ingot + 50,000 lbs scrap at $99,045: $4,070 cheaper, still in spec (Si 0.391, Fe 0.266). The cap is what drives the cost here, and the next steps show how the model reports that by itself.

## Step 9: A second goal: get close to the target

The spec range is a pass/fail window, but metallurgists also have an **aim** (target) inside it: 0.45 Si in the demo. The cheapest charge (Si 0.329) passes, but it's far from aim. We'd like to *prefer* charges near aim without throwing cost away.

### Why not just add it to the cost?

You could minimise "cost + λ × distance from target", but then you have to choose λ, the exchange rate between dollars and wt%. Every λ gives a different answer, and no one can say what the right one is. Instead, the app solves **in stages**, in priority order. This is called *lexicographic* or *ε-constraint* optimisation:

1. Solve the cost model, giving the cheapest cost $C^*$.
2. Re-solve: **minimise distance from target**, subject to all the same constraints **plus** a budget:

$$\sum_i c_i x_i \;\le\; C^* \times \left(1 + \frac{\text{tol}}{100}\right)$$

The user chooses the trade-off directly, in money terms they understand: "Cost tolerance %", 5% by default.

### Measuring distance linearly

"Distance" means $|\text{actual} - \text{target}|$, and absolute values aren't linear. The standard trick is to introduce two non-negative variables per element, $d^+_e$ (amount above target) and $d^-_e$ (amount below), tied by an equality:

$$\sum_i k_{ie} x_i - \frac{T_e}{100} M - d^+_e + d^-_e = -\frac{H h_e}{100}$$

This says: (element lbs) − (target lbs) = $d^+ - d^-$. When minimising $d^+ + d^-$, the solver never makes both positive at once, because that would waste objective. So $d^+ + d^-$ is exactly the absolute difference, in lbs of element.

### Weighting elements fairly

Being 0.05 wt% off matters more on a tight element than on a wide one. So each element's distance is divided by its spec range width, and converted from lbs to wt%:

$$w_e = \frac{100}{M_\text{ref} \times (U_e - L_e)} \qquad \min \sum_e w_e\,(d^+_e + d^-_e)$$

The objective now reads "total distance from aim, measured in fractions of each element's spec range". **Demo:** Si's range is 0.40 wide, so $w = 100 / (100{,}000 \times 0.4) = 0.0025$. That's the `0.0025 dP_Si + 0.0025 dM_Si` in the generated target LP.

### Demo: what the tolerance buys

To make the effect visible, set the Si aim to 0.30. The cheapest charge has 0.329, so getting closer needs more of the expensive ingot.

| Si aim | Tolerance | Ingot | Scrap | Cost | vs cheapest | Si reached |
| --- | --- | --- | --- | --- | --- | --- |
| 0.30 | 0.5% | 53,860 | 38,733 | $103,631 | +0.5% (budget used up) | 0.321 |
| 0.30 | 5% | 57,104 | 35,300 | $105,029 | +1.9% (aim reached, budget left over) | **0.300** |
| 0.25 | 5% | 64,630 | 27,333 | $108,271 | +5.0% (budget used up) | 0.251 |

The model spends only what it needs. With a 0.5% budget it gets part of the way. With 5% it hits 0.30 exactly and stops, at +1.9%, because there's nothing more to gain. With a harder aim (0.25) it uses the whole 5% and gets close.

*In code:* `tgt_` rows and weights at [alloy-core.js:240-245](../alloy-core.js#L240-L245); the budget is `costcap`, set in `solveScenario` ([alloy-core.js:463-471](../alloy-core.js#L463-L471)).

### Seeing both stages in the app

Stage 1 and stage 2 are separate LPs, and **Advanced → LP models** shows each one. For 7075 with a 5% tolerance:

- **Stage 1** has a cost objective and no `tgt_` rows. It finds the cheapest charge, $151,922. That charge sits exactly on the *minimum* of Cu, Mg, Cr and Zn, because hardeners are expensive and the solver adds only what's required.
- **Stage 2** has the same constraints plus the additions described above:

  ```
  Minimize
   obj: 0.000694 dP_Cu + 0.000694 dM_Cu + 0.000694 dP_Mg + 0.000694 dM_Mg
      + 0.005556 dP_Cr + 0.005556 dM_Cr + 0.000556 dP_Zn + 0.000556 dM_Zn
  Subject To
   …all stage 1 rows…
   tgt_Cu: (Cu coefficients) … - 0.016 M - 1 dP_Cu + 1 dM_Cu = -4
   costcap: 1.32 x_PRI_1020 + … + 0.55 x_SCR_TURN <= 159518.4
  ```

  Cr's weight is 8× Cu's because its spec range is 8× narrower (0.10 vs 0.80). Stage 2 spends the full 5% ($159,518) and brings all four elements exactly to their aims: Cu 1.600, Mg 2.500, Cr 0.230, Zn 5.600.

Binding constraints, duals and savings in "Why this recipe" come from stage 1, because they explain *cost*.

## Step 10: Pins: what-if questions

A **pin** says "hold Si at exactly 0.25 wt%". That is just min = max = 0.25:

$$\frac{L_e}{100} M \le \text{Si lbs} \le \frac{U_e}{100} M \quad\text{with } L_e = U_e = 0.25$$

The code reuses the `min_` and `max_` rows with the pinned value, and drops that element's target, since the pin overrides it.

The interesting part is **reporting the pin's effect honestly**. The app solves the scenario twice, unpinned (the *baseline*) and pinned, and reports the difference. Two problems had to be solved to make that difference truthful.

**Problem 1: equally cheap recipes.** An LP often has many optimal solutions with the same cost. Two solves that differ only by a pin might land on different ones, and swap items for no reason related to the pin. The fix is a **third stage**:

> Among charges exactly as cheap (and, in target mode, exactly as close to target) as the pinned answer, choose the one **closest to the baseline recipe**.

"Closest" is measured as total lbs moved, $\sum_i |x_i - x_i^\text{base}|$, linearised with the same two-variable trick:

$$x_i - u_i + d_i = x_i^\text{base}, \qquad u_i, d_i \ge 0, \qquad \min \sum_i (u_i + d_i)$$

with the previous stages' results kept as caps (`costcap`, `devcap`). This never trades away cost or target closeness; it only removes pointless swaps. A test checks that pinning an element at its *current* value moves less than 5 lbs.

**Problem 2: the target budget grows with a pin.** The target stage's budget is a percentage of the cheapest cost, and a pin raises the cheapest cost. A bigger budget would let the solver reshuffle other elements, which again has nothing to do with the pin. So, under pins, the budget is capped at the larger of the pinned cheapest cost and the unpinned charge's actual cost.

**Demo:** pin Si at 0.25 (cost mode):

| Item | Change | × price | Cost change |
| --- | --- | --- | --- |
| Ingot | +12,054 lbs | × $1.32 | +$15,912 |
| Scrap | −12,760 lbs | × $0.84 | −$10,718 |
| **Total** | | | **+$5,194** |

The per-item cost changes add up exactly to the total. That's guaranteed, because cost is linear, and the "Change vs unpinned" column relies on it.

*In code:* the `'stable'` mode in `buildLP` ([alloy-core.js:266-274](../alloy-core.js#L266-L274)), and `pinChanges` ([alloy-core.js:514-526](../alloy-core.js#L514-L526)).

## Step 11: Reading the solution: binding limits, duals and reduced costs

An optimal solution comes with information about *why* it's optimal.

**Binding constraints.** A constraint is binding when the solution sits exactly on its limit. Only binding constraints affect cost: loosening a slack one changes nothing. In the demo, the scrap cap is binding, and Si and Fe are not.

**Duals (shadow prices).** For each constraint, the solver reports how much the objective changes per unit change of its right-hand side. In the demo the cap row is `x_SCR − 0.4 M ≤ 0`, and HiGHS reports its dual as **−0.407**: each extra lb allowed on the right saves $0.407. Raising the cap by 1% of a 100,000 lb melt allows 1,000 more lbs, so the dual predicts **$407** saved.

**Re-solving instead of trusting the dual.** The "Why this recipe" tab doesn't use the dual directly. For each binding limit, it re-solves with the limit loosened by a practical step (+0.01 wt%, +1% of melt, +1,000 lbs) and reports the real saving. In the demo, the re-solve gives **$407.01**, matching the dual. The re-solve is the safer number in general, for two reasons:

- A dual is exact only for very small changes. Past a certain point the recipe changes shape and the rate changes too.
- When several solutions are equally cheap, duals can be ambiguous.

With small models, re-solving costs only milliseconds.

**Reduced costs.** For an item the solver didn't use, the reduced cost says how much cheaper it would need to be before it enters the charge. The app shows this as "Enters below $X/lb". In the demo both items are used, so the list is empty.

> **Known issue:** in the full app, the re-solve for *item caps* and *availability* has a naming bug. Those rows always show $0 saving when the item id contains `-`, as every sample id does. The demo's id `SCR` has no `-`, which is why the saving shows correctly here. See [alloy-core.md](alloy-core.md#11-marginals-what-relaxing-each-limit-would-save).

## Step 12: When there's no solution: elastic diagnosis

If the constraints contradict each other, the solver can only say "infeasible", which tells the user nothing. To do better, the app solves an **elastic** version of the model. It adds a non-negative **slack** variable to each limit, which lets the limit be broken, and minimises total slack:

$$\sum_i k_{ie} x_i - \frac{U_e}{100} M - s^U_e \le -\frac{H h_e}{100}, \qquad \min \sum_e w\,s^U_e + \dots$$

The solver now always finds an answer. The slacks it was *forced* to use form the smallest set of changes that would make the scenario possible. They're reported in plain words.

All slacks get the weight $100 / M_\text{ref}$. Element slack is in lbs of element, and lbs × 100 / M is wt%. Inventory slack is in lbs of material, and lbs × 100 / M is % of melt. So every slack is measured in percent of the melt and they can be compared fairly.

The app runs two separate elastic models, because they answer different questions:

1. **"Accept off-spec chemistry":** only chemistry limits may stretch.
2. **"Or change inventory / caps":** only stock, item caps and melt mix limits may stretch.

**Demos:**
- Tighten Fe to max 0.05 wt%. Even the cleanest material, the ingot, is 0.08% Fe, and the heel is 0.20%, so no mix can reach 0.05. The spec model reports **"Fe above max by 0.109 wt%"**. The inventory model finds no fix, since no amount of buying makes Fe that low with these materials.
- Make only 30,000 lbs of ingot available. The cap stops scrap filling the gap, and the inventory model reports **"Need 22,663 lbs more of Ingot (ING)"**.

The app adds two more "is this the cause?" checks:
- solve again **without the must-use items**
- solve again **without the pins**

If either version works, that's the cause, and the page says so.

*In code:* `elasticDiagnose` ([alloy-core.js:389-411](../alloy-core.js#L389-L411)) and the slack variables in `buildLP`.

## Step 13: Catching contradictions before solving

Some contradictions can be proven with simple arithmetic, before any LP is built, and then explained more precisely than the elastic model can. Two kinds are checked:

- **Validation:** for example, must-use lbs + heel already exceed the melt weight, or a must-use quantity exceeds stock.
- **Melt mix conflicts:** for each class group, the code works out the most and the least share the group could possibly have, given what's forced and what's excluded. If the best case still misses the limit, it's impossible.

  > Locking 100,000 lbs of 6061 returns forces at least 48.5% internal scrap, above a 20% max.

  The page then highlights both the limit and the items responsible.

This is a general principle: check what you can with simple reasoning first, and save the solver for real trade-offs.

## Implementation notes

**LP text format.** The model is written in human-readable CPLEX LP format and parsed by HiGHS. It's slightly slower than passing number arrays, but anyone can read the model in the Advanced tab, copy it, and check it in another solver. The R Shiny version builds the same rows as a sparse matrix for GLPK and gets the same costs.

**Names carry meaning.** Rows and variables are named by role: `min_Si`, `cap_SCR_MIX6`, `grpmax_scrap`, `dP_Mg`, `sB_PRI_1020`. Later code recognises a row's meaning from its prefix, to label binding constraints and diagnoses.

**Tolerances.** Solvers work in floating point, so the code never tests exact equality:

| Purpose | Tolerance |
| --- | --- |
| A row counts as "at its limit" | within 1e-4 relative |
| A dual counts as "nonzero" | above 1e-9 |
| Savings shown as $0 | under $0.50 |
| Pin changes shown | 0.5 lb or more |

**How many solves one click runs.** The ones that produce the displayed result are listed in Advanced → LP models:

| Solve | When |
| --- | --- |
| Cheapest charge | always |
| Closest to target | target mode, if the alloy has targets |
| Without must-use items | if any item is must-use |
| Unpinned baseline (1–2 solves) | if anything is pinned (reused during a drag) |
| Stable "closest to baseline" | if anything is pinned |
| Elastic diagnosis (2 solves) | if infeasible |
| One re-solve per binding limit | for the savings table (skipped during drag previews) |

With 50 items and 9 elements, each solve takes a few milliseconds.

## Assumptions and limitations

Being explicit about what the model *doesn't* capture is part of building it.

- **Linear recovery.** Melt loss is a fixed fraction per material (and per element). Real losses depend on furnace practice, temperature and charge order.
- **Nominal chemistry.** Each material has one composition. Real scrap varies lot to lot, and a robust model would solve to a safety margin inside spec. This is listed as an open question in the PRD.
- **Continuous quantities.** The solver may choose 18,437 lbs. Whole bundles, minimum lot sizes, or "at most 8 distinct items" need integer variables. That's a *mixed-integer* program (MILP), which HiGHS supports, planned for v2.
- **Elements limited one at a time.** Combined limits such as "Si + Fe ≤ 0.95" (1xxx alloys) or "Ti + Zr ≤ 0.25" aren't modelled. They are easy to add; see below. Aluminum is the balance and isn't constrained, and "others, total" isn't tracked.
- **Item caps are % of melt weight.** See step 5.
- **The heel counts in melt mix shares but belongs to no class.** For example, with a 20,000 lb heel, primary can never reach 100% of the melt.

## Extending the model: adding a combined limit

Suppose an alloy requires **Si + Fe ≤ 0.95 wt%**. Follow the same recipe as every step above:

1. **In words:** Si lbs + Fe lbs in the melt must be at most 0.95% of the melt.
2. **As a ratio:** $(\text{Si lbs} + \text{Fe lbs}) / M \times 100 \le 0.95$.
3. **Multiply by $M$, move the heel constant right:**

$$\sum_i (k_{i,\text{Si}} + k_{i,\text{Fe}})\,x_i - 0.0095\,M \;\le\; -\frac{H\,(h_\text{Si} + h_\text{Fe})}{100}$$

4. **In code:** one more row in `buildLP`, next to the element rows:

```js
const sum = p.items.map(it => [it.k.Si + it.k.Fe, it.v]);
rows.push(['max_SiFe', linexpr([...sum, [-0.95 / 100, 'M']]), '<=', -(p.heelEl.Si + p.heelEl.Fe)]);
```

5. **Finish the job:**
   - Give `describeRow` a label for `max_SiFe`, so a binding limit reads well.
   - Optionally add a step in `marginals` and a slack in elastic mode.
   - Write a test that recomputes Si + Fe from the recipe.

Ratios between elements (say Mg/Si ≥ 1.5) linearise the same way: $\text{Mg lbs} - 1.5\,\text{Si lbs} \ge 0$.

## Reproducing the examples

From the project folder, after `npm install`:

```bash
node -e "
const Core = require('./alloy-core.js');
const sc = {
  elements: ['Si', 'Fe'],
  inventory: [
    { id: 'ING', name: 'Ingot', melt_class: 'primary', comp: { Si: 0.04, Fe: 0.08 }, availableLbs: 200000, cost: 1.32, recovery: 0.995 },
    { id: 'SCR', name: 'Scrap', melt_class: 'purchased_scrap', comp: { Si: 0.70, Fe: 0.45 }, availableLbs: 200000, cost: 0.84, recovery: 0.94, maxPct: 40 }],
  alloy: { code: 'X', name: 'Demo', limits: { Si: { min: 0.2, max: 0.6, target: 0.45 }, Fe: { min: null, max: 0.35, target: null } } },
  furnace: { minLbs: 100000, maxLbs: 100000, heelLbs: 10000, meltLbs: 100000, heelComp: { Si: 0.45, Fe: 0.2 } },
  overrides: {} };
require('highs')().then(h => {
  const out = Core.solveScenario(h, sc, { mode: 'cost' });
  console.log(out.lp);                                              // the model from step 8
  console.log(out.result.recipe.map(r => [r.id, Math.round(r.lbs)]), Math.round(out.result.cost));
  console.log(out.marginals);                                       // the cap saving from step 11
});"
```

Then try the variations:
- `sc.alloy.limits.Si.target = 0.30` with `{ mode: 'target', costTolPct: 5 }` (step 9)
- `sc.chemPins = { Si: 0.25 }` (step 10)
- `sc.alloy.limits.Fe.max = 0.05` (step 12)

## Glossary

| Term | Meaning |
| --- | --- |
| Decision variable | a number the solver chooses (lbs of each material, melt weight) |
| Parameter | a given number (price, composition, limit) |
| Constraint / row | a linear equation or inequality the answer must satisfy |
| Bound | a simple limit on one variable, such as $0 \le x \le 200{,}000$ |
| Objective | the linear formula minimised (cost, distance from target, lbs moved, slack) |
| Feasible / infeasible | some answer satisfies every constraint / none does |
| Binding | the answer sits exactly on this limit; loosening it could help |
| Dual / shadow price | change in the objective per unit change of a constraint's limit |
| Reduced cost | how much an unused item's price must fall before it's used |
| Slack variable | an added variable that lets a limit be broken, at a penalty |
| Lexicographic optimisation | optimise goals one at a time in priority order, holding earlier results as constraints |
| Linearisation | rewriting a non-linear condition (ratio, absolute value) as linear constraints |
| Recovery | fraction of charged metal (or of an element) that ends up in the melt |
| Heel | molten metal left in the furnace from the previous heat |
