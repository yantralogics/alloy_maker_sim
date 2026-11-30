# app.R — Alloy Maker Simulator (R Shiny port of the web page)
# Least-cost aluminum furnace charge: LP solved with GLPK (Rglpk), what-if UI with pins, melt-mix limits,
# must-use items, element contribution and binding-constraint explanations.
# Units: mass lbs, cost $/lb, composition wt%. Sample inventory, prices and furnace are synthetic;
# alloy limits approximate Aluminum Association registrations — verify against your own specs.
#
# Run:  shiny::runApp("rShinyApp")   (needs shiny, bslib, ggplot2, DT, jsonlite, Rglpk)

library(shiny)
library(bslib)
library(ggplot2)
library(DT)
library(jsonlite)
library(Rglpk)

# ============================================================================
# Sample data (generated from sample-data.js; same items, alloys and furnace)
# ============================================================================
SAMPLE_ELEMENTS <- c("Si", "Fe", "Cu", "Mn", "Mg", "Cr", "Zn", "Ti", "Zr")
SAMPLE_INVENTORY <- list(
  list(id = "PRI-1020", name = "P1020 primary ingot", melt_class = "primary", comp = c(Si = 0.04, Fe = 0.08, Cu = 0.002, Mn = 0.002, Mg = 0.001, Cr = 0.001, Zn = 0.005, Ti = 0.005, Zr = 0), availableLbs = 500000, cost = 1.32, recovery = 0.995),
  list(id = "PRI-0303", name = "P0303 high-purity ingot", melt_class = "primary", comp = c(Si = 0.02, Fe = 0.03, Cu = 0.001, Mn = 0.001, Mg = 0.001, Cr = 0.001, Zn = 0.002, Ti = 0.002, Zr = 0), availableLbs = 60000, cost = 1.48, recovery = 0.995),
  list(id = "PRI-0506", name = "P0506 ingot", melt_class = "primary", comp = c(Si = 0.03, Fe = 0.05, Cu = 0.002, Mn = 0.001, Mg = 0.001, Cr = 0.001, Zn = 0.003, Ti = 0.003, Zr = 0), availableLbs = 120000, cost = 1.4, recovery = 0.995),
  list(id = "PRI-1535", name = "P1535 commercial ingot", melt_class = "primary", comp = c(Si = 0.12, Fe = 0.3, Cu = 0.005, Mn = 0.005, Mg = 0.002, Cr = 0.002, Zn = 0.01, Ti = 0.01, Zr = 0), availableLbs = 200000, cost = 1.27, recovery = 0.995),
  list(id = "PRI-SOW", name = "P1020 sows", melt_class = "primary", comp = c(Si = 0.05, Fe = 0.09, Cu = 0.003, Mn = 0.002, Mg = 0.001, Cr = 0.001, Zn = 0.005, Ti = 0.005, Zr = 0), availableLbs = 150000, cost = 1.29, recovery = 0.99),
  list(id = "HRD-SI50", name = "Al-50Si hardener", melt_class = "hardener", comp = c(Si = 50, Fe = 0.3, Cu = 0.01, Mn = 0.01, Mg = 0, Cr = 0, Zn = 0.01, Ti = 0.01, Zr = 0), availableLbs = 30000, cost = 1.65, recovery = 0.98),
  list(id = "HRD-SIMET", name = "Silicon metal 553", melt_class = "hardener", comp = c(Si = 98.5, Fe = 0.5, Cu = 0.01, Mn = 0.01, Mg = 0, Cr = 0, Zn = 0, Ti = 0.03, Zr = 0), availableLbs = 20000, cost = 1.45, recovery = 0.97, elementRecovery = c(Si = 0.95)),
  list(id = "HRD-MG", name = "Magnesium ingot 99.8", melt_class = "hardener", comp = c(Si = 0.01, Fe = 0.02, Cu = 0.005, Mn = 0.01, Mg = 99.8, Cr = 0, Zn = 0.01, Ti = 0, Zr = 0), availableLbs = 15000, cost = 2.6, recovery = 0.95, elementRecovery = c(Mg = 0.92)),
  list(id = "HRD-CU50", name = "Al-50Cu hardener", melt_class = "hardener", comp = c(Si = 0.1, Fe = 0.2, Cu = 50, Mn = 0.01, Mg = 0, Cr = 0, Zn = 0.01, Ti = 0, Zr = 0), availableLbs = 10000, cost = 3.1, recovery = 0.99),
  list(id = "HRD-CU33", name = "Al-33Cu hardener", melt_class = "hardener", comp = c(Si = 0.1, Fe = 0.2, Cu = 33, Mn = 0.01, Mg = 0, Cr = 0, Zn = 0.01, Ti = 0, Zr = 0), availableLbs = 12000, cost = 2.8, recovery = 0.99),
  list(id = "HRD-MN25", name = "Al-25Mn hardener", melt_class = "hardener", comp = c(Si = 0.1, Fe = 0.3, Cu = 0.01, Mn = 25, Mg = 0, Cr = 0, Zn = 0.01, Ti = 0, Zr = 0), availableLbs = 10000, cost = 2.2, recovery = 0.98),
  list(id = "HRD-MN75", name = "Mn 75% tablets", melt_class = "hardener", comp = c(Si = 0.1, Fe = 0.5, Cu = 0.01, Mn = 75, Mg = 0, Cr = 0, Zn = 0.01, Ti = 0, Zr = 0), availableLbs = 6000, cost = 2.4, recovery = 0.97, elementRecovery = c(Mn = 0.95)),
  list(id = "HRD-CR20", name = "Al-20Cr hardener", melt_class = "hardener", comp = c(Si = 0.1, Fe = 0.25, Cu = 0.01, Mn = 0.01, Mg = 0, Cr = 20, Zn = 0.01, Ti = 0, Zr = 0), availableLbs = 4000, cost = 4.8, recovery = 0.98),
  list(id = "HRD-CR75", name = "Cr 75% tablets", melt_class = "hardener", comp = c(Si = 0.1, Fe = 0.3, Cu = 0.01, Mn = 0.01, Mg = 0, Cr = 75, Zn = 0.01, Ti = 0, Zr = 0), availableLbs = 2000, cost = 5.2, recovery = 0.97, elementRecovery = c(Cr = 0.95)),
  list(id = "HRD-ZN", name = "Zinc SHG ingot", melt_class = "hardener", comp = c(Si = 0, Fe = 0.003, Cu = 0.002, Mn = 0, Mg = 0, Cr = 0, Zn = 99.99, Ti = 0, Zr = 0), availableLbs = 25000, cost = 1.55, recovery = 0.97, elementRecovery = c(Zn = 0.96)),
  list(id = "HRD-ZR10", name = "Al-10Zr hardener", melt_class = "hardener", comp = c(Si = 0.1, Fe = 0.2, Cu = 0.01, Mn = 0.01, Mg = 0, Cr = 0, Zn = 0.01, Ti = 0, Zr = 10), availableLbs = 5000, cost = 4.5, recovery = 0.99),
  list(id = "HRD-TIB", name = "Al-5Ti-1B rod", melt_class = "hardener", comp = c(Si = 0.1, Fe = 0.15, Cu = 0.01, Mn = 0.01, Mg = 0, Cr = 0, Zn = 0.01, Ti = 5, Zr = 0), availableLbs = 3000, cost = 3.4, recovery = 0.99),
  list(id = "HRD-TI10", name = "Al-10Ti hardener", melt_class = "hardener", comp = c(Si = 0.1, Fe = 0.2, Cu = 0.01, Mn = 0.01, Mg = 0, Cr = 0, Zn = 0.01, Ti = 10, Zr = 0), availableLbs = 3000, cost = 2.9, recovery = 0.99),
  list(id = "SCR-6061-INT", name = "6061 internal returns", melt_class = "internal_scrap", comp = c(Si = 0.62, Fe = 0.35, Cu = 0.28, Mn = 0.07, Mg = 1, Cr = 0.2, Zn = 0.06, Ti = 0.03, Zr = 0), availableLbs = 120000, cost = 0.92, recovery = 0.97),
  list(id = "SCR-6063-INT", name = "6063 internal returns", melt_class = "internal_scrap", comp = c(Si = 0.44, Fe = 0.18, Cu = 0.03, Mn = 0.04, Mg = 0.56, Cr = 0.02, Zn = 0.03, Ti = 0.02, Zr = 0), availableLbs = 90000, cost = 0.94, recovery = 0.97),
  list(id = "SCR-6082-INT", name = "6082 internal returns", melt_class = "internal_scrap", comp = c(Si = 1, Fe = 0.35, Cu = 0.06, Mn = 0.65, Mg = 0.85, Cr = 0.1, Zn = 0.08, Ti = 0.04, Zr = 0), availableLbs = 50000, cost = 0.93, recovery = 0.97),
  list(id = "SCR-3003-INT", name = "3003 internal returns", melt_class = "internal_scrap", comp = c(Si = 0.25, Fe = 0.5, Cu = 0.12, Mn = 1.2, Mg = 0.02, Cr = 0, Zn = 0.05, Ti = 0.02, Zr = 0), availableLbs = 60000, cost = 0.95, recovery = 0.97),
  list(id = "SCR-2024-INT", name = "2024 internal returns", melt_class = "internal_scrap", comp = c(Si = 0.2, Fe = 0.25, Cu = 4.4, Mn = 0.6, Mg = 1.5, Cr = 0.03, Zn = 0.1, Ti = 0.04, Zr = 0), availableLbs = 40000, cost = 1.1, recovery = 0.97),
  list(id = "SCR-5052-INT", name = "5052 internal returns", melt_class = "internal_scrap", comp = c(Si = 0.12, Fe = 0.28, Cu = 0.04, Mn = 0.05, Mg = 2.5, Cr = 0.24, Zn = 0.04, Ti = 0.02, Zr = 0), availableLbs = 50000, cost = 0.97, recovery = 0.97, elementRecovery = c(Mg = 0.95)),
  list(id = "SCR-5083-INT", name = "5083 internal returns", melt_class = "internal_scrap", comp = c(Si = 0.15, Fe = 0.28, Cu = 0.05, Mn = 0.7, Mg = 4.45, Cr = 0.14, Zn = 0.08, Ti = 0.03, Zr = 0), availableLbs = 40000, cost = 0.99, recovery = 0.96, elementRecovery = c(Mg = 0.94)),
  list(id = "SCR-7075-INT", name = "7075 internal returns", melt_class = "internal_scrap", comp = c(Si = 0.1, Fe = 0.2, Cu = 1.6, Mn = 0.05, Mg = 2.5, Cr = 0.23, Zn = 5.6, Ti = 0.04, Zr = 0.01), availableLbs = 40000, cost = 1.12, recovery = 0.97),
  list(id = "SCR-7055-INT", name = "7055 internal returns", melt_class = "internal_scrap", comp = c(Si = 0.05, Fe = 0.08, Cu = 2.3, Mn = 0.02, Mg = 2.05, Cr = 0.02, Zn = 8, Ti = 0.03, Zr = 0.12), availableLbs = 30000, cost = 1.18, recovery = 0.97),
  list(id = "SCR-6061-CHIP", name = "6061 saw chips", melt_class = "internal_scrap", comp = c(Si = 0.62, Fe = 0.4, Cu = 0.28, Mn = 0.08, Mg = 0.98, Cr = 0.19, Zn = 0.07, Ti = 0.03, Zr = 0), availableLbs = 25000, cost = 0.7, recovery = 0.86, maxPct = 10),
  list(id = "SCR-DROSS", name = "Dross concentrate", melt_class = "internal_scrap", comp = c(Si = 0.4, Fe = 0.6, Cu = 0.15, Mn = 0.1, Mg = 0.7, Cr = 0.05, Zn = 0.1, Ti = 0.03, Zr = 0), availableLbs = 20000, cost = 0.35, recovery = 0.55, maxPct = 5),
  list(id = "SCR-6063-EXT", name = "6063 extrusion scrap", melt_class = "purchased_scrap", comp = c(Si = 0.42, Fe = 0.22, Cu = 0.03, Mn = 0.04, Mg = 0.62, Cr = 0.02, Zn = 0.04, Ti = 0.02, Zr = 0), availableLbs = 150000, cost = 1.02, recovery = 0.96),
  list(id = "SCR-6063-PNT", name = "Painted 6063 window extrusion", melt_class = "purchased_scrap", comp = c(Si = 0.45, Fe = 0.25, Cu = 0.05, Mn = 0.05, Mg = 0.55, Cr = 0.03, Zn = 0.05, Ti = 0.02, Zr = 0), availableLbs = 80000, cost = 0.86, recovery = 0.92),
  list(id = "SCR-6061-EXT", name = "6061 purchased clips", melt_class = "purchased_scrap", comp = c(Si = 0.62, Fe = 0.4, Cu = 0.27, Mn = 0.08, Mg = 0.95, Cr = 0.18, Zn = 0.08, Ti = 0.03, Zr = 0), availableLbs = 80000, cost = 0.96, recovery = 0.97),
  list(id = "SCR-MIX6", name = "Mixed 6xxx scrap", melt_class = "purchased_scrap", comp = c(Si = 0.7, Fe = 0.45, Cu = 0.25, Mn = 0.12, Mg = 0.85, Cr = 0.08, Zn = 0.15, Ti = 0.03, Zr = 0), availableLbs = 200000, cost = 0.84, recovery = 0.94, maxPct = 40),
  list(id = "SCR-UBC", name = "UBC shred", melt_class = "purchased_scrap", comp = c(Si = 0.25, Fe = 0.45, Cu = 0.15, Mn = 0.9, Mg = 1.1, Cr = 0.02, Zn = 0.08, Ti = 0.02, Zr = 0), availableLbs = 100000, cost = 0.78, recovery = 0.9, maxPct = 30),
  list(id = "SCR-CANSTK", name = "New can stock clips (3004/5182)", melt_class = "purchased_scrap", comp = c(Si = 0.22, Fe = 0.45, Cu = 0.17, Mn = 0.95, Mg = 1.6, Cr = 0.02, Zn = 0.07, Ti = 0.02, Zr = 0), availableLbs = 80000, cost = 0.92, recovery = 0.96),
  list(id = "SCR-LITHO", name = "Litho sheet (1050)", melt_class = "purchased_scrap", comp = c(Si = 0.07, Fe = 0.3, Cu = 0.01, Mn = 0.01, Mg = 0.01, Cr = 0, Zn = 0.02, Ti = 0.02, Zr = 0), availableLbs = 60000, cost = 1.04, recovery = 0.95),
  list(id = "SCR-EC", name = "EC wire (1350)", melt_class = "purchased_scrap", comp = c(Si = 0.05, Fe = 0.2, Cu = 0.005, Mn = 0.003, Mg = 0.003, Cr = 0.002, Zn = 0.01, Ti = 0.003, Zr = 0), availableLbs = 40000, cost = 1.12, recovery = 0.98),
  list(id = "SCR-FOIL", name = "Clean foil (1100/8079)", melt_class = "purchased_scrap", comp = c(Si = 0.12, Fe = 0.9, Cu = 0.05, Mn = 0.02, Mg = 0.01, Cr = 0, Zn = 0.03, Ti = 0.02, Zr = 0), availableLbs = 30000, cost = 0.6, recovery = 0.8, maxPct = 10),
  list(id = "SCR-SHEET", name = "Old sheet (mixed 3xxx/5xxx)", melt_class = "purchased_scrap", comp = c(Si = 0.3, Fe = 0.55, Cu = 0.15, Mn = 0.8, Mg = 1, Cr = 0.05, Zn = 0.2, Ti = 0.03, Zr = 0), availableLbs = 100000, cost = 0.8, recovery = 0.92, maxPct = 30),
  list(id = "SCR-SIDING", name = "Painted siding (3105)", melt_class = "purchased_scrap", comp = c(Si = 0.3, Fe = 0.55, Cu = 0.15, Mn = 0.45, Mg = 0.5, Cr = 0.05, Zn = 0.2, Ti = 0.05, Zr = 0), availableLbs = 60000, cost = 0.7, recovery = 0.88, maxPct = 20),
  list(id = "SCR-RAD", name = "Aluminum radiators, cleaned", melt_class = "purchased_scrap", comp = c(Si = 0.6, Fe = 0.5, Cu = 0.15, Mn = 1.1, Mg = 0.05, Cr = 0.02, Zn = 1, Ti = 0.03, Zr = 0), availableLbs = 40000, cost = 0.72, recovery = 0.9, maxPct = 15),
  list(id = "SCR-5XXX", name = "Mixed 5xxx clips", melt_class = "purchased_scrap", comp = c(Si = 0.2, Fe = 0.35, Cu = 0.06, Mn = 0.35, Mg = 3.3, Cr = 0.12, Zn = 0.08, Ti = 0.03, Zr = 0), availableLbs = 90000, cost = 0.98, recovery = 0.95, elementRecovery = c(Mg = 0.93)),
  list(id = "SCR-5083-PLT", name = "Marine 5083 plate scrap", melt_class = "purchased_scrap", comp = c(Si = 0.15, Fe = 0.3, Cu = 0.05, Mn = 0.7, Mg = 4.5, Cr = 0.12, Zn = 0.08, Ti = 0.03, Zr = 0), availableLbs = 50000, cost = 1, recovery = 0.95, elementRecovery = c(Mg = 0.93)),
  list(id = "SCR-2XXX", name = "Mixed 2xxx aerospace clips", melt_class = "purchased_scrap", comp = c(Si = 0.25, Fe = 0.3, Cu = 4.3, Mn = 0.6, Mg = 1.4, Cr = 0.05, Zn = 0.15, Ti = 0.05, Zr = 0.02), availableLbs = 60000, cost = 1.05, recovery = 0.96),
  list(id = "SCR-7XXX", name = "Mixed 7xxx aerospace clips (7050/7075)", melt_class = "purchased_scrap", comp = c(Si = 0.1, Fe = 0.18, Cu = 2, Mn = 0.05, Mg = 2.3, Cr = 0.1, Zn = 6.5, Ti = 0.04, Zr = 0.08), availableLbs = 60000, cost = 1.1, recovery = 0.96),
  list(id = "SCR-A356-WHL", name = "A356 wheel scrap", melt_class = "purchased_scrap", comp = c(Si = 7, Fe = 0.12, Cu = 0.02, Mn = 0.02, Mg = 0.35, Cr = 0, Zn = 0.03, Ti = 0.12, Zr = 0), availableLbs = 80000, cost = 1.08, recovery = 0.97),
  list(id = "SCR-OLDCAST", name = "Mixed old cast (A380/A319)", melt_class = "purchased_scrap", comp = c(Si = 8.5, Fe = 1, Cu = 3.2, Mn = 0.3, Mg = 0.25, Cr = 0.05, Zn = 1.8, Ti = 0.05, Zr = 0), availableLbs = 80000, cost = 0.62, recovery = 0.88, maxPct = 25),
  list(id = "SCR-PISTON", name = "Pistons (4032)", melt_class = "purchased_scrap", comp = c(Si = 12, Fe = 0.6, Cu = 0.9, Mn = 0.05, Mg = 1, Cr = 0.05, Zn = 0.1, Ti = 0.05, Zr = 0), availableLbs = 30000, cost = 0.7, recovery = 0.9, maxPct = 15),
  list(id = "SCR-SHRED", name = "Auto shred (mixed wrought/cast)", melt_class = "purchased_scrap", comp = c(Si = 2.5, Fe = 0.8, Cu = 1, Mn = 0.3, Mg = 0.6, Cr = 0.05, Zn = 0.6, Ti = 0.04, Zr = 0), availableLbs = 80000, cost = 0.68, recovery = 0.88, maxPct = 15),
  list(id = "SCR-TURN", name = "Mixed turnings", melt_class = "purchased_scrap", comp = c(Si = 0.8, Fe = 0.9, Cu = 1, Mn = 0.3, Mg = 0.8, Cr = 0.08, Zn = 0.8, Ti = 0.04, Zr = 0.02), availableLbs = 40000, cost = 0.55, recovery = 0.82, maxPct = 10)
)
SAMPLE_ALLOYS <- list(
  list(code = "2024", name = "AA 2024", limits = list(
    Si = list(min = NA, max = 0.5, target = NA),
    Fe = list(min = NA, max = 0.5, target = NA),
    Cu = list(min = 3.8, max = 4.9, target = 4.4),
    Mn = list(min = 0.3, max = 0.9, target = 0.6),
    Mg = list(min = 1.2, max = 1.8, target = 1.5),
    Cr = list(min = NA, max = 0.1, target = NA),
    Zn = list(min = NA, max = 0.25, target = NA),
    Ti = list(min = NA, max = 0.15, target = NA),
    Zr = list(min = NA, max = 0.05, target = NA))),
  list(code = "3003", name = "AA 3003", limits = list(
    Si = list(min = NA, max = 0.6, target = NA),
    Fe = list(min = NA, max = 0.7, target = NA),
    Cu = list(min = 0.05, max = 0.2, target = 0.12),
    Mn = list(min = 1, max = 1.5, target = 1.2),
    Zn = list(min = NA, max = 0.1, target = NA),
    Zr = list(min = NA, max = 0.05, target = NA))),
  list(code = "5052", name = "AA 5052", limits = list(
    Si = list(min = NA, max = 0.25, target = NA),
    Fe = list(min = NA, max = 0.4, target = NA),
    Cu = list(min = NA, max = 0.1, target = NA),
    Mn = list(min = NA, max = 0.1, target = NA),
    Mg = list(min = 2.2, max = 2.8, target = 2.5),
    Cr = list(min = 0.15, max = 0.35, target = 0.25),
    Zn = list(min = NA, max = 0.1, target = NA),
    Zr = list(min = NA, max = 0.05, target = NA))),
  list(code = "5083", name = "AA 5083", limits = list(
    Si = list(min = NA, max = 0.4, target = NA),
    Fe = list(min = NA, max = 0.4, target = NA),
    Cu = list(min = NA, max = 0.1, target = NA),
    Mn = list(min = 0.4, max = 1, target = 0.7),
    Mg = list(min = 4, max = 4.9, target = 4.45),
    Cr = list(min = 0.05, max = 0.25, target = 0.15),
    Zn = list(min = NA, max = 0.25, target = NA),
    Ti = list(min = NA, max = 0.15, target = NA),
    Zr = list(min = NA, max = 0.05, target = NA))),
  list(code = "6061", name = "AA 6061", limits = list(
    Si = list(min = 0.4, max = 0.8, target = 0.62),
    Fe = list(min = NA, max = 0.7, target = NA),
    Cu = list(min = 0.15, max = 0.4, target = 0.28),
    Mn = list(min = NA, max = 0.15, target = NA),
    Mg = list(min = 0.8, max = 1.2, target = 1),
    Cr = list(min = 0.04, max = 0.35, target = 0.2),
    Zn = list(min = NA, max = 0.25, target = NA),
    Ti = list(min = NA, max = 0.15, target = NA),
    Zr = list(min = NA, max = 0.05, target = NA))),
  list(code = "6063", name = "AA 6063", limits = list(
    Si = list(min = 0.2, max = 0.6, target = 0.45),
    Fe = list(min = NA, max = 0.35, target = NA),
    Cu = list(min = NA, max = 0.1, target = NA),
    Mn = list(min = NA, max = 0.1, target = NA),
    Mg = list(min = 0.45, max = 0.9, target = 0.55),
    Cr = list(min = NA, max = 0.1, target = NA),
    Zn = list(min = NA, max = 0.1, target = NA),
    Ti = list(min = NA, max = 0.1, target = NA),
    Zr = list(min = NA, max = 0.05, target = NA))),
  list(code = "6082", name = "AA 6082", limits = list(
    Si = list(min = 0.7, max = 1.3, target = 1),
    Fe = list(min = NA, max = 0.5, target = NA),
    Cu = list(min = NA, max = 0.1, target = NA),
    Mn = list(min = 0.4, max = 1, target = 0.7),
    Mg = list(min = 0.6, max = 1.2, target = 0.9),
    Cr = list(min = NA, max = 0.25, target = NA),
    Zn = list(min = NA, max = 0.2, target = NA),
    Ti = list(min = NA, max = 0.1, target = NA),
    Zr = list(min = NA, max = 0.05, target = NA))),
  list(code = "7055", name = "AA 7055", limits = list(
    Si = list(min = NA, max = 0.1, target = NA),
    Fe = list(min = NA, max = 0.15, target = NA),
    Cu = list(min = 2, max = 2.6, target = 2.3),
    Mn = list(min = NA, max = 0.05, target = NA),
    Mg = list(min = 1.8, max = 2.3, target = 2.05),
    Cr = list(min = NA, max = 0.04, target = NA),
    Zn = list(min = 7.6, max = 8.4, target = 8),
    Ti = list(min = NA, max = 0.06, target = NA),
    Zr = list(min = 0.08, max = 0.25, target = 0.12))),
  list(code = "7075", name = "AA 7075", limits = list(
    Si = list(min = NA, max = 0.4, target = NA),
    Fe = list(min = NA, max = 0.5, target = NA),
    Cu = list(min = 1.2, max = 2, target = 1.6),
    Mn = list(min = NA, max = 0.3, target = NA),
    Mg = list(min = 2.1, max = 2.9, target = 2.5),
    Cr = list(min = 0.18, max = 0.28, target = 0.23),
    Zn = list(min = 5.1, max = 6.1, target = 5.6),
    Ti = list(min = NA, max = 0.2, target = NA),
    Zr = list(min = NA, max = 0.05, target = NA))),
  list(code = "A356", name = "A356.0", limits = list(
    Si = list(min = 6.5, max = 7.5, target = 7),
    Fe = list(min = NA, max = 0.2, target = NA),
    Cu = list(min = NA, max = 0.2, target = NA),
    Mn = list(min = NA, max = 0.1, target = NA),
    Mg = list(min = 0.25, max = 0.45, target = 0.35),
    Zn = list(min = NA, max = 0.1, target = NA),
    Ti = list(min = NA, max = 0.2, target = 0.12),
    Zr = list(min = NA, max = 0.05, target = NA)))
)
SAMPLE_FURNACE <- list(id = "F1", name = "Reverb furnace 1", minLbs = 180000, maxLbs = 200000, heelLbs = 20000, meltLbs = 180000)
SAMPLE_HEEL_COMP <- c(Si = 0.45, Fe = 0.2, Cu = 0.02, Mn = 0.03, Mg = 0.55, Cr = 0.01, Zn = 0.03, Ti = 0.02, Zr = 0)

# ============================================================================
# Solver core (port of alloy-core.js)
# ============================================================================
APP_VERSION <- "0.5.0"
TOL <- 1e-6
CLASS_LABEL <- c(primary = "Primary", hardener = "Hardeners", internal_scrap = "Internal scrap", purchased_scrap = "Purchased scrap")
MELT_CLASSES <- names(CLASS_LABEL)
# Melt-mix groups: share of melt lbs (heel included in the total) coming from these melt classes.
CLASS_GROUPS <- list(
  list(key = "primary", label = "Primary", classes = "primary"),
  list(key = "internal_scrap", label = "Internal scrap", classes = "internal_scrap"),
  list(key = "scrap", label = "All scrap", classes = c("internal_scrap", "purchased_scrap"))
)

`%||%` <- function(a, b) if (is.null(a)) b else a
# Element `k` of a named vector or list, or NULL (vectors error on a missing name with [[ ]]).
getk <- function(x, k) if (!is.null(x) && k %in% names(x)) x[[k]] else NULL
num <- function(v) {
  if (is.null(v) || length(v) == 0) return(NA_real_)
  v <- suppressWarnings(as.numeric(v[[1]]))
  if (is.na(v)) NA_real_ else v
}
nz <- function(v, d) if (is.na(v)) d else v               # NA -> default
rname <- function(s) gsub("[^A-Za-z0-9_]", "_", s)
fmt_lbs <- function(v) formatC(round(v), format = "d", big.mark = ",")
fmt_usd <- function(v) paste0("$", formatC(round(v), format = "d", big.mark = ","))
fmt_wt <- function(v) if (is.null(v) || is.na(v)) "—" else sprintf("%.3f", v)
sgn <- function(v, f) { t <- f(abs(v)); if (grepl("[1-9]", t)) paste0(if (v > 0) "+" else "−", t) else t }

make_scenario <- function(alloy_code = "6061") {
  alloy <- Filter(function(a) a$code == alloy_code, SAMPLE_ALLOYS)[[1]]
  list(
    name = paste(alloy_code, "baseline"), elements = SAMPLE_ELEMENTS, inventory = SAMPLE_INVENTORY, alloy = alloy,
    furnace = c(SAMPLE_FURNACE, list(heelAlloy = "6063", heelComp = as.list(SAMPLE_HEEL_COMP))),
    overrides = list(), chemPins = list(), classLimits = list()
  )
}

# Heel chemistry from an alloy spec: target, else mid-range, else half the max, else 0.
heel_chem_from_alloy <- function(alloy, elements) {
  vapply(elements, function(e) {
    l <- getk(alloy$limits, e) %||% list()
    mn <- num(l$min); mx <- num(l$max); t <- num(l$target)
    if (!is.na(t)) t else if (!is.na(mn) && !is.na(mx)) (mn + mx) / 2 else if (!is.na(mx)) mx / 2 else nz(mn, 0)
  }, numeric(1))
}

group_limits <- function(sc) {
  lapply(CLASS_GROUPS, function(g) {
    cl <- getk(sc$classLimits, g$key) %||% list()
    c(g, list(min = nz(num(cl$min), 0), max = nz(num(cl$max), 100)))
  })
}

# ---------- validation ----------
validate_scenario <- function(sc) {
  errors <- character(); warnings <- character()
  els <- sc$elements; f <- sc$furnace; alloy <- sc$alloy
  L <- fmt_lbs
  if (!length(els)) errors <- c(errors, "No elements defined.")
  if (is.null(alloy)) errors <- c(errors, "No target alloy selected.")
  if (!(nz(num(f$maxLbs), 0) > 0)) errors <- c(errors, "Furnace max charge (lbs) must be > 0.")
  if (!is.na(num(f$minLbs)) && num(f$minLbs) > nz(num(f$maxLbs), Inf)) errors <- c(errors, "Furnace min fill is above max.")
  heel <- nz(num(f$heelLbs), 0)
  if (heel > nz(num(f$maxLbs), 0)) errors <- c(errors, "Heel is larger than the furnace max.")
  melt <- num(f$meltLbs)
  if (!is.na(melt)) {
    lo <- nz(num(f$minLbs), 0); hi <- nz(num(f$maxLbs), Inf)
    if (melt < lo || melt > hi) errors <- c(errors, sprintf("Melt weight %s lbs is outside the furnace range (%s to %s lbs).", L(melt), L(lo), L(hi)))
    else if (melt < heel) errors <- c(errors, sprintf("Melt weight %s lbs is less than the heel.", L(melt)))
  }
  inv <- setNames(sc$inventory, vapply(sc$inventory, `[[`, "", "id"))
  for (it in sc$inventory) {
    tag <- paste("Item", it$id)
    if (!(it$melt_class %in% MELT_CLASSES)) warnings <- c(warnings, sprintf('%s: unknown melt_class "%s".', tag, it$melt_class))
    if (!(nz(num(it$cost), -1) >= 0)) errors <- c(errors, paste0(tag, ": cost must be ≥ 0."))
    r <- num(it$recovery)
    if (is.na(r) || !(r > 0 && r <= 1)) errors <- c(errors, paste0(tag, ": recovery must be in (0, 1]."))
    s <- sum(vapply(els, function(e) nz(num(getk(it$comp, e)), 0), numeric(1)))
    if (s > 100.0001) errors <- c(errors, sprintf("%s: listed elements sum to %.2f wt%% (> 100).", tag, s))
  }
  mandated <- 0
  for (id in names(sc$overrides)) {
    o <- sc$overrides[[id]]; it <- inv[[id]]
    if (is.null(it)) { warnings <- c(warnings, sprintf("Override for unknown item %s ignored.", id)); next }
    avail <- nz(num(o$availableLbs), num(it$availableLbs))
    need <- nz(num(o$lockLbs), num(o$minLbs))
    if (isTRUE(o$exclude) && !is.na(need) && need > 0) errors <- c(errors, paste0(it$name, ": marked both must-use and excluded."))
    if (!is.na(need) && need < 0) errors <- c(errors, paste0(it$name, ": must-use lbs cannot be negative."))
    if (!is.na(need) && !is.na(avail) && need > avail + 1e-6) errors <- c(errors, sprintf("%s: must-use %s lbs exceeds the %s lbs available.", it$name, L(need), L(avail)))
    mandated <- mandated + nz(need, 0) * nz(num(it$recovery), 1)
  }
  cap <- if (!is.na(melt)) melt else nz(num(f$maxLbs), Inf)
  if (mandated + heel > cap + 1e-6) errors <- c(errors, sprintf("Heel plus must-use items (%s lbs after melt loss) exceed the %s.", L(mandated + heel), if (!is.na(melt)) "melt weight" else "furnace max"))
  if (!is.null(alloy)) for (e in els) {
    l <- getk(alloy$limits, e); if (is.null(l)) next
    if (!is.na(num(l$min)) && !is.na(num(l$max)) && num(l$min) > num(l$max)) errors <- c(errors, sprintf("%s %s: min above max.", alloy$code, e))
  }
  for (e in names(sc$chemPins)) {
    v <- num(sc$chemPins[[e]])
    if (!(e %in% els)) { warnings <- c(warnings, sprintf("Pin for unknown element %s ignored.", e)); next }
    if (is.na(v) || v < 0) { errors <- c(errors, sprintf("%s pin must be a number ≥ 0.", e)); next }
    l <- getk(alloy$limits, e) %||% list()
    if ((!is.na(num(l$min)) && v < num(l$min)) || (!is.na(num(l$max)) && v > num(l$max)))
      warnings <- c(warnings, sprintf("%s pinned at %.3f wt%% is outside the %s spec.", e, v, alloy$code))
  }
  G <- setNames(group_limits(sc), vapply(CLASS_GROUPS, `[[`, "", "key"))
  for (g in G) {
    if (g$min < 0 || g$max > 100) errors <- c(errors, sprintf("%s limits must be between 0 and 100 %% of melt.", g$label))
    if (g$min > g$max) errors <- c(errors, sprintf("%s: min %s%% is above max %s%%.", g$label, g$min, g$max))
  }
  if (G$primary$min + G$scrap$min > 100) errors <- c(errors, sprintf("Primary min (%s%%) plus all-scrap min (%s%%) exceed 100 %% of melt.", G$primary$min, G$scrap$min))
  if (G$internal_scrap$min > G$scrap$max) errors <- c(errors, sprintf("Internal scrap min (%s%%) is above the all-scrap max (%s%%).", G$internal_scrap$min, G$scrap$max))
  list(ok = !length(errors), errors = errors, warnings = warnings)
}

# ---------- model ----------
# Normalised view of a scenario: items with effective bounds after overrides/locks.
prepare <- function(sc) {
  els <- sc$elements; f <- sc$furnace; ov <- sc$overrides %||% list()
  H <- nz(num(f$heelLbs), 0)
  rows <- list(); K <- list()
  for (it in sc$inventory) {
    o <- getk(ov, it$id) %||% list()
    if (isTRUE(o$exclude)) next
    avail <- nz(num(o$availableLbs), nz(num(it$availableLbs), Inf))
    lo <- nz(num(o$minLbs), nz(num(it$minLbs), 0)); hi <- avail
    if (!is.na(num(o$maxLbs %||% it$maxLbs))) hi <- min(hi, num(o$maxLbs %||% it$maxLbs))
    lock <- num(o$lockLbs)
    if (!is.na(lock)) { lo <- lock; hi <- lock }
    r <- nz(num(it$recovery), 1)
    K[[length(K) + 1]] <- vapply(els, function(e) nz(num(getk(it$comp, e)), 0) / 100 * nz(num(getk(it$elementRecovery, e)), r), numeric(1))
    rows[[length(rows) + 1]] <- data.frame(id = it$id, name = it$name, cls = it$melt_class, v = paste0("x_", rname(it$id)),
      cost = nz(num(o$cost), num(it$cost)), r = r, lo = lo, hi = hi, avail = avail, locked = !is.na(lock), mandated = lo > 0,
      maxPct = nz(num(o$maxPct), num(it$maxPct)), stringsAsFactors = FALSE)
  }
  items <- do.call(rbind, rows)
  Km <- matrix(unlist(K), nrow = nrow(items), byrow = TRUE, dimnames = list(items$id, els))
  pins <- sc$chemPins %||% list()
  limits <- lapply(setNames(els, els), function(e) {
    l <- getk(sc$alloy$limits, e) %||% list()
    L <- list(min = num(l$min), max = num(l$max), target = num(l$target), pinned = NA_real_, specMin = num(l$min), specMax = num(l$max))
    pv <- num(getk(pins, e))
    if (!is.na(pv)) { L$min <- pv; L$max <- pv; L$target <- NA_real_; L$pinned <- pv }   # held exactly; spec kept for display
    L
  })
  heel <- f$heelComp %||% list()
  melt <- num(f$meltLbs)
  list(els = els, items = items, K = Km, limits = limits, H = H,
       heelEl = vapply(els, function(e) H * nz(num(getk(heel, e)), 0) / 100, numeric(1)),
       Mmin = if (!is.na(melt)) melt else nz(num(f$minLbs), 0), Mmax = if (!is.na(melt)) melt else num(f$maxLbs),
       meltFixed = !is.na(melt), groups = group_limits(sc))
}

# A small LP builder: named variables (with bounds and objective) and named rows of named coefficients.
lp_new <- function() { m <- new.env(); m$vars <- list(); m$rows <- list(); m }
lp_var <- function(m, name, obj = 0, lb = 0, ub = Inf) {
  if (is.null(m$vars[[name]])) m$vars[[name]] <- list(obj = 0, lb = lb, ub = ub)
  m$vars[[name]]$obj <- m$vars[[name]]$obj + obj
  invisible(m)
}
lp_row <- function(m, name, coefs, dir, rhs) { m$rows[[length(m$rows) + 1]] <- list(name = name, coefs = coefs, dir = dir, rhs = rhs); invisible(m) }

# build_lp(p, mode, ...)
#  mode 'cost'   : minimise Σ c x
#  mode 'target' : minimise weighted |chem − target| subject to Σ c x ≤ costCap
#  mode 'stable' : among charges no worse than costCap (and devCap, the target deviation, when given),
#                  pick the one closest to `base` (lbs per item), so a pinned charge only differs from its
#                  unpinned baseline where the pin requires it.
#  mode 'elastic': penalised slack on spec rows (relax = "spec") or inventory / caps / mix (relax = "inventory")
build_lp <- function(p, mode = "cost", costCap = NA, relax = NULL, shift = list(), base = NULL, devCap = NA) {
  m <- lp_new(); it <- p$items; Mref <- p$Mmax
  sh <- function(k) nz(num(getk(shift, k)), 0)
  elastic_inv <- mode == "elastic" && identical(relax, "inventory")
  elastic_spec <- mode == "elastic" && identical(relax, "spec")
  for (i in seq_len(nrow(it))) {
    hi <- it$hi[i] + sh(paste0("avail_", it$id[i]))
    if (elastic_inv && !it$locked[i]) {
      b <- paste0("sB_", rname(it$id[i]))
      lp_var(m, b, 100 / Mref)
      lp_row(m, rname(paste0("avail_", it$id[i])), setNames(c(1, -1), c(it$v[i], b)), "<=", hi)
      hi <- Inf
    }
    lp_var(m, it$v[i], if (mode == "cost") it$cost[i] else 0, it$lo[i], hi)
  }
  lp_var(m, "M", 0, p$Mmin, p$Mmax)
  lp_row(m, "mass", c(M = 1, setNames(-it$r, it$v)), "==", p$H)
  use_targets <- mode == "target" || (mode == "stable" && !is.na(devCap))
  dev_terms <- numeric()
  for (e in p$els) {
    L <- p$limits[[e]]; base_k <- setNames(p$K[, e], it$v)
    if (!is.na(L$min)) {
      cf <- c(base_k, M = -(L$min + sh(paste0("min_", e))) / 100)
      if (elastic_spec) { s <- paste0("sL_", e); lp_var(m, s, 100 / Mref); cf[s] <- 1 }
      lp_row(m, rname(paste0("min_", e)), cf, ">=", -p$heelEl[[e]])
    }
    if (!is.na(L$max)) {
      cf <- c(base_k, M = -(L$max + sh(paste0("max_", e))) / 100)
      if (elastic_spec) { s <- paste0("sU_", e); lp_var(m, s, 100 / Mref); cf[s] <- -1 }
      lp_row(m, rname(paste0("max_", e)), cf, "<=", -p$heelEl[[e]])
    }
    if (use_targets && !is.na(L$target)) {
      width <- if (!is.na(L$min) && !is.na(L$max)) max(L$max - L$min, 1e-3) else max(nz(L$max, L$target), 1e-3)
      w <- 100 / (Mref * width)    # per lb of element deviation -> wt% / range width
      dP <- paste0("dP_", e); dM <- paste0("dM_", e)
      lp_var(m, dP, if (mode == "target") w else 0); lp_var(m, dM, if (mode == "target") w else 0)
      if (mode == "stable") dev_terms[c(dP, dM)] <- w
      lp_row(m, rname(paste0("tgt_", e)), c(base_k, M = -L$target / 100, setNames(c(-1, 1), c(dP, dM))), "==", -p$heelEl[[e]])
    }
  }
  # percentage caps: x <= pct/100 * M
  for (i in which(!is.na(it$maxPct))) {
    cf <- setNames(c(1, -(it$maxPct[i] + sh(paste0("cap_", it$id[i]))) / 100), c(it$v[i], "M"))
    if (elastic_inv) { s <- paste0("sC_", rname(it$id[i])); lp_var(m, s, 100 / Mref); cf[s] <- -1 }
    lp_row(m, rname(paste0("cap_", it$id[i])), cf, "<=", 0)
  }
  # melt-mix limits: Σ_group r x  >= / <=  pct/100 * M
  for (g in p$groups) {
    sel <- it$cls %in% g$classes
    for (b in c("min", "max")) {
      lim0 <- g[[b]]
      if ((b == "min" && lim0 <= 0) || (b == "max" && lim0 >= 100)) next
      row <- paste0("grp", b, "_", g$key)
      cf <- c(setNames(it$r[sel], it$v[sel]), M = -(lim0 + sh(row)) / 100)
      if (elastic_inv) { s <- paste0("sG_", row); lp_var(m, s, 100 / Mref); cf[s] <- if (b == "min") 1 else -1 }
      lp_row(m, row, cf, if (b == "min") ">=" else "<=", 0)
    }
  }
  if (mode %in% c("target", "stable")) lp_row(m, "costcap", setNames(it$cost, it$v), "<=", costCap)
  if (mode == "stable") {
    if (length(dev_terms)) lp_row(m, "devcap", dev_terms, "<=", devCap)
    for (i in seq_len(nrow(it))) {   # x - up + down = base; minimise total movement
      up <- paste0("mU_", rname(it$id[i])); dn <- paste0("mD_", rname(it$id[i]))
      lp_var(m, up, 1 / Mref); lp_var(m, dn, 1 / Mref)
      lp_row(m, rname(paste0("stb_", it$id[i])), setNames(c(1, -1, 1), c(it$v[i], up, dn)), "==", nz(num(getk(base, it$v[i])), 0))
    }
  }
  m
}

# Solve with GLPK. Returns primal values, row activities, row duals and reduced costs by name.
run_lp <- function(m) {
  vn <- names(m$vars); idx <- setNames(seq_along(vn), vn)
  ii <- integer(); jj <- integer(); vv <- numeric()
  for (r in seq_along(m$rows)) {
    cf <- m$rows[[r]]$coefs; cf <- cf[abs(cf) > 1e-14]
    if (!length(cf)) next
    ii <- c(ii, rep(r, length(cf))); jj <- c(jj, idx[names(cf)]); vv <- c(vv, unname(cf))
  }
  mat <- slam::simple_triplet_matrix(ii, jj, vv, nrow = length(m$rows), ncol = length(vn))
  lb <- vapply(m$vars, `[[`, 0, "lb"); ub <- vapply(m$vars, `[[`, 0, "ub")
  fin <- which(is.finite(ub))
  t0 <- Sys.time()
  res <- Rglpk_solve_LP(obj = vapply(m$vars, `[[`, 0, "obj"), mat = mat,
    dir = vapply(m$rows, `[[`, "", "dir"), rhs = vapply(m$rows, `[[`, 0, "rhs"),
    bounds = list(lower = list(ind = seq_along(vn), val = unname(lb)), upper = list(ind = fin, val = unname(ub[fin]))),
    max = FALSE)
  rn <- vapply(m$rows, `[[`, "", "name")
  list(ok = res$status == 0, status = res$status, obj = res$optimum, ms = as.numeric(Sys.time() - t0, units = "secs") * 1000,
       x = setNames(res$solution, vn), d = setNames(res$solution_dual, vn),
       act = setNames(res$auxiliary$primal, rn), dual = setNames(res$auxiliary$dual, rn),
       rhs = setNames(vapply(m$rows, `[[`, 0, "rhs"), rn), dir = setNames(vapply(m$rows, `[[`, "", "dir"), rn))
}

# CPLEX LP text of a model, for the Advanced tab.
lp_text <- function(m) {
  term <- function(cf) {
    cf <- cf[abs(cf) > 1e-14]; if (!length(cf)) return("0 M")
    s <- paste0(ifelse(cf < 0, "- ", "+ "), signif(abs(cf), 10), " ", names(cf), collapse = " ")
    sub("^\\+ ", "", s)
  }
  obj <- vapply(m$vars, `[[`, 0, "obj")
  rows <- vapply(m$rows, function(r) sprintf(" %s: %s %s %s", r$name, term(r$coefs), sub("==", "=", r$dir), signif(r$rhs, 10)), "")
  bnds <- vapply(names(m$vars), function(v) { b <- m$vars[[v]]; sprintf(" %s <= %s <= %s", signif(b$lb, 10), v, if (is.finite(b$ub)) signif(b$ub, 10) else "+inf") }, "")
  paste(c("Minimize", paste(" obj:", term(obj)), "Subject To", rows, "Bounds", bnds, "End"), collapse = "\n")
}

# ---------- results ----------
parse_result <- function(p, s) {
  it <- p$items; x <- pmax(0, s$x[it$v]); M <- s$x[["M"]]
  recipe <- data.frame(id = it$id, name = it$name, cls = it$cls, lbs = unname(x), cost = unname(x) * it$cost, unitCost = it$cost,
    meltLbs = unname(x) * it$r, reducedCost = unname(s$d[it$v]), atUpper = unname(x) >= it$hi - 1e-3 & is.finite(it$hi),
    avail = it$avail, locked = it$locked, mandated = it$mandated, minLbs = it$lo, stringsAsFactors = FALSE)
  charge <- sum(recipe$lbs)
  recipe$pctCharge <- if (charge > 0) recipe$lbs / charge * 100 else 0
  contrib <- list(); chem <- list()
  for (e in p$els) {
    lbs_e <- p$K[, e] * x
    L <- p$limits[[e]]
    pct <- if (M > 0) (p$heelEl[[e]] + sum(lbs_e)) / M * 100 else 0
    contrib[[e]] <- rbind(data.frame(id = "__heel", name = "Heel", cls = "heel", lbs = p$heelEl[[e]]),
                          data.frame(id = it$id, name = it$name, cls = it$cls, lbs = unname(lbs_e)))
    chem[[e]] <- data.frame(el = e, pct = pct, min = if (is.na(L$pinned)) L$min else L$specMin, max = if (is.na(L$pinned)) L$max else L$specMax,
                            target = L$target, pinned = L$pinned)
  }
  chem <- do.call(rbind, chem)
  groupShare <- vapply(p$groups, function(g) if (M > 0) sum(recipe$meltLbs[recipe$cls %in% g$classes]) / M * 100 else 0, 0)
  names(groupShare) <- vapply(p$groups, `[[`, "", "key")
  # binding rows: at their bound with a non-zero dual (equality and helper rows excluded)
  skip <- grepl("^(mass|costcap|devcap|tgt_|stb_)", names(s$act))
  at <- abs(s$act - s$rhs) < 1e-4 * pmax(1, abs(s$rhs))
  bi <- which(!skip & at & abs(s$dual) > 1e-9)
  binding <- data.frame(row = names(s$act)[bi], dual = unname(s$dual[bi]), stringsAsFactors = FALSE)
  up <- which(recipe$atUpper & !recipe$locked)
  if (length(up)) binding <- rbind(binding, data.frame(row = paste0("avail_", rname(recipe$id[up])), dual = recipe$reducedCost[up]))
  if (p$meltFixed) binding <- rbind(binding, data.frame(row = "furnace_melt", dual = s$d[["M"]]))
  else {
    if (abs(M - p$Mmax) < 1e-3) binding <- rbind(binding, data.frame(row = "furnace_max", dual = s$d[["M"]]))
    if (p$Mmin > 0 && abs(M - p$Mmin) < 1e-3) binding <- rbind(binding, data.frame(row = "furnace_min", dual = s$d[["M"]]))
  }
  cost <- sum(recipe$cost)
  list(meltLbs = M, chargeLbs = charge, heelLbs = p$H, cost = cost, costPerLbMelt = if (M > 0) cost / M else 0,
       recipe = recipe, chem = chem, contrib = contrib, groupShare = groupShare, binding = binding, solveMs = s$ms)
}

item_label <- function(p, rid) { i <- match(rid, rname(p$items$id)); if (is.na(i)) rid else sprintf("%s (%s)", p$items$name[i], p$items$id[i]) }
describe_row <- function(row, p) {
  g_of <- function(k) Filter(function(g) g$key == k, p$groups)[[1]]
  if (grepl("^(min|max)_", row)) {
    b <- sub("_.*", "", row); e <- sub("^(min|max)_", "", row); L <- p$limits[[e]]
    return(if (!is.na(L$pinned)) sprintf("%s pinned at %s wt%%", e, L$pinned) else sprintf("%s %s %s wt%%", e, b, L[[b]]))
  }
  if (grepl("^avail_", row)) return(paste(item_label(p, sub("^avail_", "", row)), "availability"))
  if (grepl("^cap_", row)) { rid <- sub("^cap_", "", row); return(sprintf("%s max %s%% of charge", item_label(p, rid), p$items$maxPct[match(rid, rname(p$items$id))])) }
  if (grepl("^grp(min|max)_", row)) { b <- sub("^grp(min|max)_.*", "\\1", row); g <- g_of(sub("^grp(min|max)_", "", row)); return(sprintf("%s %s %s%% of melt", g$label, b, g[[b]])) }
  if (row == "furnace_melt") return(sprintf("Melt weight fixed at %s lbs", fmt_lbs(p$Mmax)))
  if (row == "furnace_max") return("Furnace max capacity")
  if (row == "furnace_min") return("Furnace min fill")
  row
}

# Marginal value of relaxing each binding constraint, by re-solve (cost-only model).
marginals <- function(p, base) {
  out <- list()
  for (row in base$binding$row) {
    if (grepl("^min_", row)) { shift <- setNames(list(-0.01), row); step <- "min −0.01 wt%" }
    else if (grepl("^max_", row)) { shift <- setNames(list(0.01), row); step <- "max +0.01 wt%" }
    else if (grepl("^cap_", row)) { shift <- setNames(list(1), paste0("cap_", p$items$id[match(sub("^cap_", "", row), rname(p$items$id))])); step <- "cap +1 % of charge" }
    else if (grepl("^grpmin_", row)) { shift <- setNames(list(-1), row); step <- "min −1 % of melt" }
    else if (grepl("^grpmax_", row)) { shift <- setNames(list(1), row); step <- "max +1 % of melt" }
    else if (grepl("^avail_", row)) { shift <- setNames(list(1000), paste0("avail_", p$items$id[match(sub("^avail_", "", row), rname(p$items$id))])); step <- "+1,000 lbs available" }
    else next
    s <- run_lp(build_lp(p, "cost", shift = shift))
    if (!s$ok) next
    sv <- base$cost - s$obj
    out[[length(out) + 1]] <- data.frame(row = row, label = describe_row(row, p), step = step, saving = if (abs(sv) < 0.5) 0 else sv)
  }
  if (!length(out)) return(data.frame(row = character(), label = character(), step = character(), saving = numeric()))
  out <- do.call(rbind, out); out[order(-out$saving), ]
}

elastic_diagnose <- function(p) {
  diag <- list()
  for (key in c("spec", "inventory")) {
    s <- run_lp(build_lp(p, "elastic", relax = key))
    if (!s$ok) { diag[[key]] <- list(feasible = FALSE); next }
    M <- s$x[["M"]]; v <- character()
    for (nm in names(s$x)) {
      amt <- s$x[[nm]]
      if (!grepl("^s[LUBCG]_", nm) || amt < 1e-6) next
      if (grepl("^sL_", nm)) { e <- sub("^sL_", "", nm); v <- c(v, sprintf("%s below %s by %.3f wt%%", e, if (!is.na(p$limits[[e]]$pinned)) "pinned value" else "min", amt / M * 100)) }
      else if (grepl("^sU_", nm)) { e <- sub("^sU_", "", nm); v <- c(v, sprintf("%s above %s by %.3f wt%%", e, if (!is.na(p$limits[[e]]$pinned)) "pinned value" else "max", amt / M * 100)) }
      else if (grepl("^sB_", nm)) v <- c(v, sprintf("Need %s lbs more of %s", fmt_lbs(amt), item_label(p, sub("^sB_", "", nm))))
      else if (grepl("^sC_", nm)) v <- c(v, sprintf("Raise %s cap by %.1f %% of charge", item_label(p, sub("^sC_", "", nm)), amt / M * 100))
      else if (grepl("^sG_grp", nm)) {
        b <- sub("^sG_grp(min|max)_.*", "\\1", nm); k <- sub("^sG_grp(min|max)_", "", nm)
        g <- Filter(function(g) g$key == k, p$groups)[[1]]
        v <- c(v, sprintf("%s the %s %s by %.1f %% of melt", if (b == "min") "Lower" else "Raise", tolower(g$label), b, amt / M * 100))
      }
    }
    diag[[key]] <- list(feasible = TRUE, violations = v)
  }
  diag
}

# Melt-mix limits that the must-use / exact / excluded items make impossible, before any chemistry.
class_limit_conflicts <- function(sc) {
  p <- prepare(sc); it <- p$items; out <- list()
  ov <- sc$overrides %||% list(); inv <- sc$inventory
  pct <- function(v) sprintf("%.1f%%", v * 100)
  for (g in p$groups) {
    inG <- it$cls %in% g$classes
    capv <- ifelse(is.finite(it$hi), it$hi, p$Mmax)
    mandG <- sum(it$r[inG] * it$lo[inG]); capG <- sum(it$r[inG] * capv[inG])
    mandO <- sum(it$r[!inG] * it$lo[!inG]); capO <- sum(it$r[!inG] * capv[!inG])
    excluded <- function(want) Filter(Negate(is.null), lapply(inv, function(x) if (isTRUE(getk(ov, x$id)$exclude) && ((x$melt_class %in% g$classes) == want)) x$id))
    if (g$min > 0) {
      S <- min(capG, p$Mmax - p$H - mandO)
      best <- if (S > 0) S / max(p$Mmin, p$H + mandO + S) else 0
      if (best < g$min / 100 - TOL) {
        items <- c(it$id[!inG & it$mandated], it$id[inG & it$locked], unlist(excluded(TRUE)))
        out[[length(out) + 1]] <- list(group = g$key, bound = "min", items = items,
          text = sprintf("%s can reach at most %s of the melt with the current heel%s, below the %s%% min.", g$label, pct(best), if (length(items)) " and pre-assigned items" else "", g$min))
      }
    }
    if (g$max < 100) {
      Mx <- min(p$Mmax, p$H + mandG + capO)
      least <- if (Mx > 0) mandG / Mx else 0
      if (least > g$max / 100 + TOL) {
        items <- c(it$id[inG & it$mandated], it$id[!inG & it$locked], unlist(excluded(FALSE)))
        out[[length(out) + 1]] <- list(group = g$key, bound = "max", items = items,
          text = sprintf("Must-use %s items put at least %s of the melt in this class, above the %s%% max.", tolower(g$label), pct(least), g$max))
      }
    }
  }
  out
}

# Cheapest charge, then (optionally) closest to target within tol of that cost. NULL when infeasible.
objective_solve <- function(p, target, tol) {
  s1 <- run_lp(build_lp(p, "cost"))
  if (!s1$ok) return(NULL)
  cheapest <- parse_result(p, s1)
  if (!target) return(list(cheapest = cheapest, final = cheapest, dev = NA))
  s2 <- run_lp(build_lp(p, "target", costCap = cheapest$cost * (1 + tol) + 1e-6))
  if (s2$ok) list(cheapest = cheapest, final = parse_result(p, s2), dev = s2$obj) else list(cheapest = cheapest, final = cheapest, dev = NA)
}

# Pin effect: cost change and per-item lbs / cost change against the unpinned baseline.
# Item cost changes (Δlbs × $/lb) sum exactly to the total cost change.
pin_changes <- function(sc, final, baseline) {
  info <- list(values = sc$chemPins, unpinnedCost = NA, delta = NA, deltaPct = NA, baseline = if (baseline$feasible) baseline else NULL,
               changes = data.frame(id = character(), name = character(), cls = character(), from = numeric(), to = numeric(), dLbs = numeric(), dCost = numeric()))
  if (!baseline$feasible) return(info)
  b <- baseline$result$recipe; r <- final$recipe
  from <- b$lbs[match(r$id, b$id)]; from[is.na(from)] <- 0
  ch <- data.frame(id = r$id, name = r$name, cls = r$cls, from = from, to = r$lbs, dLbs = r$lbs - from, dCost = (r$lbs - from) * r$unitCost, stringsAsFactors = FALSE)
  info$changes <- ch[abs(ch$dLbs) >= 0.5, ]
  info$unpinnedCost <- baseline$cost
  info$delta <- final$cost - baseline$cost
  info$deltaPct <- if (baseline$cost > 0) info$delta / baseline$cost * 100 else NA
  info
}

without_mandates <- function(sc) {
  sc$overrides <- lapply(sc$overrides, function(o) { o$lockLbs <- NULL; o$minLbs <- NULL; o })
  sc$overrides <- Filter(length, sc$overrides)
  sc
}

# solve_scenario(sc, mode = "target"|"cost", tol_pct, marginals, baseline)
#  mode 'target' (default): cheapest first, then closest to target within tol_pct of the cheapest cost.
solve_scenario <- function(sc, mode = "target", tol_pct = 5, want_marginals = TRUE, baseline = NULL) {
  v <- validate_scenario(sc)
  if (!v$ok) return(list(status = "invalid", validation = v))
  p <- prepare(sc)
  conflicts <- class_limit_conflicts(sc)
  lp_cost <- build_lp(p, "cost")
  s1 <- run_lp(lp_cost)
  has_mand <- any(p$items$mandated)
  free <- NULL
  if (has_mand) { sf <- run_lp(build_lp(prepare(without_mandates(sc)), "cost")); free <- list(feasible = sf$ok, cost = if (sf$ok) sf$obj else NA) }
  has_pins <- length(sc$chemPins) > 0
  has_targets <- any(!is.na(vapply(p$limits, `[[`, 0, "target")))
  tol <- tol_pct / 100
  # Pins are compared with the unpinned charge solved under the same objective (`baseline` reuses one, e.g. during a preview).
  if (has_pins && is.null(baseline)) {
    sc0 <- sc; sc0$chemPins <- list(); pu <- prepare(sc0)
    b <- objective_solve(pu, mode == "target" && any(!is.na(vapply(pu$limits, `[[`, 0, "target"))), tol)
    baseline <- if (is.null(b)) list(feasible = FALSE) else list(feasible = TRUE, cost = b$final$cost, cheapestCost = b$cheapest$cost, result = b$final)
  }
  if (!s1$ok) {
    d <- elastic_diagnose(p)
    if (has_mand) d$mandates <- free
    if (has_pins) d$pins <- if (baseline$feasible) list(feasible = TRUE, cost = baseline$cheapestCost) else list(feasible = FALSE)
    return(list(status = "infeasible", validation = v, classConflicts = conflicts, lp = lp_text(lp_cost), diagnosis = d))
  }
  cheapest <- parse_result(p, s1)
  final <- cheapest; dev <- NA; obj_mode <- "cost"
  if (mode == "target" && has_targets) {
    obj_mode <- "target"
    # A pinned charge gets no more target-seeking budget than the unpinned charge spent, so its cost
    # change is the pin's own cost and a pin at the current value reproduces the baseline.
    cap <- if (has_pins && baseline$feasible) max(cheapest$cost, baseline$cost) else cheapest$cost * (1 + tol)
    s2 <- run_lp(build_lp(p, "target", costCap = cap + 1e-6))
    if (s2$ok) { final <- parse_result(p, s2); final$solveMs <- final$solveMs + cheapest$solveMs; dev <- s2$obj }
  }
  pins <- NULL
  if (has_pins) {
    if (baseline$feasible) {
      # Among charges as cheap (and as close to target) as this one, take the one nearest the baseline.
      br <- baseline$result$recipe
      base <- setNames(as.list(br$lbs), paste0("x_", rname(br$id)))
      ss <- run_lp(build_lp(p, "stable", base = base, costCap = final$cost + max(0.01, final$cost * 1e-7), devCap = if (is.na(dev)) NA else dev * (1 + 1e-6) + 1e-7))
      if (ss$ok) { ms <- final$solveMs; final <- parse_result(p, ss); final$solveMs <- ms + ss$ms }
    }
    pins <- pin_changes(sc, final, baseline)
  }
  binding <- cheapest$binding
  binding$label <- vapply(binding$row, describe_row, "", p = p)
  rc <- cheapest$recipe[cheapest$recipe$lbs < 1e-6 & !cheapest$recipe$locked, ]
  out <- list(status = "optimal", mode = obj_mode, validation = v, classConflicts = conflicts, result = final, cheapest = cheapest,
              lp = lp_text(lp_cost), binding = binding, pins = pins,
              mandates = if (has_mand) list(premium = if (isTRUE(free$feasible)) max(0, cheapest$cost - free$cost) else NA) else NULL,
              reducedCosts = data.frame(id = rc$id, name = rc$name, unitCost = rc$unitCost, reducedCost = rc$reducedCost, enterBelow = rc$unitCost - rc$reducedCost))
  if (want_marginals) out$marginals <- marginals(p, cheapest)
  out
}

# ============================================================================
# Display helpers
# ============================================================================
# Source-class colours (validated categorical palette, light mode), shared by the makeup card and the contribution chart.
SRC_COL <- c(heel = "#2a78d6", primary = "#eb6834", internal_scrap = "#1baf7a", purchased_scrap = "#eda100", hardener = "#e87ba4")
SRC_LABEL <- c(heel = "Heel", primary = "Primary", internal_scrap = "Internal scrap", purchased_scrap = "Purchased scrap", hardener = "Hardeners")
INK <- "#10131a"; MUTE <- "#5b6270"; BLUE <- "#0b4f8a"; RED <- "#c1121f"; BAND <- "#d6e4f2"; PANEL <- "#f4f6f9"
esc <- function(x) htmltools::htmlEscape(as.character(x))
alloy_by_code <- function(code) Filter(function(a) a$code == code, SAMPLE_ALLOYS)[[1]]
ITEM_KEYS <- vapply(SAMPLE_INVENTORY, function(i) rname(i$id), "")

# Gauge scale per element: a little beyond the largest of max, target, value and min.
gauge_hi <- function(ch) { h <- max(c(ch$max, ch$target, ch$pct, ch$min), na.rm = TRUE) * 1.25; if (!is.finite(h) || h <= 0) 1 else h }

# Charge makeup, grouped by melt class, with change vs unpinned when pins are active.
recipe_card_html <- function(out, sc, collapsed = character(), note = NULL, preview = NULL) {
  R <- out$result; P <- out$pins; M <- R$meltLbs
  chg <- if (!is.null(P) && !is.null(P$baseline)) P$changes else NULL
  binding <- out$binding$row
  gl <- setNames(group_limits(sc), vapply(CLASS_GROUPS, `[[`, "", "key"))
  lim_txt <- function(key) {
    g <- gl[[key]]; if (is.null(g) || (g$min <= 0 && g$max >= 100)) return("")
    at <- any(c(paste0("grpmin_", key), paste0("grpmax_", key)) %in% binding)
    rng <- if (g$min > 0 && g$max < 100) sprintf("%s–%s%%", g$min, g$max) else if (g$min > 0) sprintf("≥ %s%%", g$min) else sprintf("≤ %s%%", g$max)
    paste0(" · limit ", rng, if (at) ' <span class="bad">at limit</span>' else "")
  }
  delta <- function(d) if (abs(d) < 0.5) '<span class="tag">—</span>' else sprintf('<span class="chg">%s %s</span>', if (d > 0) "▲" else "▼", sgn(d, fmt_lbs))
  used <- R$recipe[R$recipe$lbs > 0.5, ]
  maxL <- max(1, used$lbs)
  ncol <- if (is.null(chg)) 5 else 6
  rows <- character()
  if (R$heelLbs > 0) rows <- c(rows, sprintf('<tr class="heelrow"><td colspan="%d"><i class="sw" style="background:%s"></i>In furnace: %s lbs %sheel · %.1f%% of melt · not charged, no cost</td></tr>',
    ncol, SRC_COL[["heel"]], fmt_lbs(R$heelLbs), if (length(sc$furnace$heelAlloy) && nzchar(sc$furnace$heelAlloy %||% "")) paste0(esc(sc$furnace$heelAlloy), " ") else "", R$heelLbs / M * 100))
  for (k in MELT_CLASSES) {
    items <- used[used$cls == k, ]; items <- items[order(-items$lbs), ]
    gone <- if (!is.null(chg)) chg[chg$cls == k & chg$to < 0.5 & chg$from >= 0.5, ] else NULL
    gd <- if (!is.null(chg)) sum(chg$dLbs[chg$cls == k]) else 0
    open <- !(k %in% collapsed)
    lk <- if (k %in% c("primary", "internal_scrap")) k else ""
    rows <- c(rows, sprintf('<tr class="ghead"><td><button type="button" class="gtog" aria-expanded="%s" onclick="Shiny.setInputValue(\'toggle_group\', \'%s\', {priority: \'event\'})"><span class="caret">%s</span><i class="sw" style="background:%s"></i>%s<span class="tag"> · %s</span></button><div class="tag">%.1f%% of melt%s</div></td><td class="n">%s</td><td class="n">%.1f%%</td><td class="n">%s</td><td class="n">%s</td>%s</tr>',
      tolower(open), k, if (open) "▾" else "▸", SRC_COL[[k]], CLASS_LABEL[[k]],
      if (nrow(items)) sprintf("%d item%s", nrow(items), if (nrow(items) > 1) "s" else "") else "none used",
      sum(items$meltLbs) / M * 100, if (nzchar(lk)) lim_txt(lk) else "",
      fmt_lbs(sum(items$lbs)), sum(items$lbs) / R$chargeLbs * 100, if (sum(items$lbs) > 0.5) sprintf("%.3f", sum(items$cost) / sum(items$lbs)) else "—",
      fmt_usd(sum(items$cost)), if (is.null(chg)) "" else sprintf('<td class="n">%s</td>', delta(gd))))
    if (open) {
      for (i in seq_len(nrow(items))) {
        r <- items[i, ]; c <- if (!is.null(chg)) chg[chg$id == r$id, ] else NULL
        tags_ <- paste0(esc(r$id),
          if (r$locked) sprintf('<span class="pill">must use, exactly %s</span>', fmt_lbs(r$minLbs)) else if (r$mandated) sprintf('<span class="pill">must use, ≥ %s</span>', fmt_lbs(r$minLbs)) else "",
          if (r$atUpper && !r$locked) ' · <span class="bad">all available used</span>' else "")
        rows <- c(rows, sprintf('<tr class="item"><td>%s%s<div class="tag">%s</div><div class="share"><i style="width:%.1f%%;background:%s"></i></div></td><td class="n">%s</td><td class="n">%.1f%%</td><td class="n">%.2f</td><td class="n">%s</td>%s</tr>',
          esc(r$name), if (!is.null(c) && nrow(c) && c$from < 0.5) '<span class="pill new">new</span>' else "", tags_, r$lbs / maxL * 100, SRC_COL[[k]],
          fmt_lbs(r$lbs), r$pctCharge, r$unitCost, fmt_usd(r$cost), if (is.null(chg)) "" else sprintf('<td class="n">%s</td>', delta(if (!is.null(c) && nrow(c)) c$dLbs else 0))))
      }
      if (!is.null(gone)) for (i in seq_len(nrow(gone))) rows <- c(rows, sprintf('<tr class="item gone"><td><s>%s</s><div class="tag">%s · dropped by the pin (was %s lbs)</div></td><td class="n">0</td><td class="n">—</td><td class="n">—</td><td class="n">—</td><td class="n">%s</td></tr>',
        esc(gone$name[i]), esc(gone$id[i]), fmt_lbs(gone$from[i]), delta(gone$dLbs[i])))
    }
    if (k == "purchased_scrap") rows <- c(rows, sprintf('<tr class="gfoot"><td colspan="%d">All scrap (internal + purchased): %.1f%% of melt%s</td></tr>', ncol, R$groupShare[["scrap"]], lim_txt("scrap")))
  }
  cls_lbs <- vapply(MELT_CLASSES, function(k) sum(used$lbs[used$cls == k]), 0)
  bar <- paste0(vapply(MELT_CLASSES[cls_lbs > 0.5], function(k) sprintf('<i style="flex:%.1f 1 0;background:%s" title="%s %.1f%% of charge"></i>', cls_lbs[[k]], SRC_COL[[k]], CLASS_LABEL[[k]], cls_lbs[[k]] / R$chargeLbs * 100), ""), collapse = "")
  movers <- if (!is.null(chg) && nrow(chg)) { t <- chg[order(-abs(chg$dCost)), ][seq_len(min(3, nrow(chg))), ]; paste(sprintf("%s lbs %s (%s)", vapply(t$dLbs, sgn, "", f = fmt_lbs), esc(t$name), vapply(t$dCost, sgn, "", f = fmt_usd)), collapse = ", ") } else ""
  pinsum <- if (!is.null(P)) sprintf('<div class="pinsum">%s%s%s</div>',
    if (!is.null(preview)) sprintf("<b>Preview: %s at %s</b> (not applied yet). ", esc(preview$el), fmt_wt(preview$v)) else "",
    if (!is.null(P$baseline)) sprintf("<b>Pins: %s (%s)</b> vs unpinned.%s", sgn(P$delta, fmt_usd), sgn(P$deltaPct, function(v) sprintf("%.2f%%", v)), if (nzchar(movers)) paste0(" Biggest changes: ", movers, ".") else " The charge is unchanged.") else "No unpinned charge to compare with.",
    if (!is.null(note)) sprintf('<div class="bad">%s</div>', note) else "") else ""
  HTML(paste0('<h5>Charge makeup</h5><p class="note">Charged lbs before melt loss, by melt class. Group rows show the class total; average $/lb is cost ÷ lbs.',
    if (!is.null(chg)) " The last column is the change against the unpinned charge." else "", '</p>',
    '<div class="classbar">', bar, '</div>', pinsum,
    '<div class="tscroll"><table class="recipe"><thead><tr><th>Item</th><th class="n">lbs</th><th class="n">% charge</th><th class="n">$/lb</th><th class="n">Cost</th>',
    if (!is.null(chg)) '<th class="n">Change vs unpinned</th>' else "", '</tr></thead><tbody>', paste(rows, collapse = ""), '</tbody>',
    sprintf('<tfoot><tr><td>Total charge · %d items</td><td class="n">%s</td><td class="n">100%%</td><td class="n">%.3f</td><td class="n">%s</td>%s</tr></tfoot></table></div>',
      nrow(used), fmt_lbs(R$chargeLbs), R$cost / R$chargeLbs, fmt_usd(R$cost), if (!is.null(chg)) sprintf('<td class="n">%s</td>', sgn(P$delta, fmt_usd)) else "")))
}

# Chemistry gauges: spec band, aim tick, predicted dot (carmine at a limit, ringed when pinned), unpinned value as a hollow circle.
gauge_plot <- function(out, preview = NULL) {
  ch <- out$result$chem; n <- nrow(ch)
  bset <- out$binding$row
  was <- if (!is.null(out$pins$baseline)) out$pins$baseline$result$chem$pct else rep(NA, n)
  d <- do.call(rbind, lapply(seq_len(n), function(i) {
    c <- ch[i, ]; hi <- gauge_hi(c)
    pinned <- !is.na(c$pinned); bind <- !pinned && any(c(paste0("min_", c$el), paste0("max_", c$el)) %in% bset)
    lim <- if (!is.na(c$min) && !is.na(c$max)) sprintf("%s–%s", fmt_wt(c$min), fmt_wt(c$max)) else if (!is.na(c$max)) paste("max", fmt_wt(c$max)) else if (!is.na(c$min)) paste("min", fmt_wt(c$min)) else "no limit"
    data.frame(y = n - i + 1, el = c$el, hi = hi, lo = nz(c$min, 0) / hi, up = nz(c$max, hi) / hi, has_rng = !is.na(c$min) || !is.na(c$max),
      tgt = c$target / hi, v = min(1, c$pct / hi), was = if (!pinned && !is.na(was[i]) && abs(was[i] - c$pct) > 5e-4) min(1, was[i] / hi) else NA,
      state = if (pinned) "pinned" else if (bind) "at a limit" else "predicted",
      label = sprintf("%s  %s%s%s", fmt_wt(c$pct), if (pinned) "pinned · " else "", lim, if (!is.na(c$target)) paste(" · aim", fmt_wt(c$target)) else ""))
  }))
  pv <- if (!is.null(preview)) d[d$el == preview$el, ] else NULL
  g <- ggplot(d) +
    geom_rect(aes(xmin = 0, xmax = 1, ymin = y - 0.3, ymax = y + 0.3), fill = PANEL) +
    geom_rect(data = d[d$has_rng, ], aes(xmin = lo, xmax = up, ymin = y - 0.22, ymax = y + 0.22), fill = BAND) +
    geom_segment(data = d[!is.na(d$tgt), ], aes(x = tgt, xend = tgt, y = y - 0.3, yend = y + 0.3), colour = BLUE, linewidth = 0.9) +
    geom_point(data = d[!is.na(d$was), ], aes(x = was, y = y), shape = 21, size = 3, colour = MUTE, fill = NA, stroke = 0.8) +
    geom_point(aes(x = v, y = y, colour = state, fill = state, shape = state), size = 3.6, stroke = 1.6) +
    scale_colour_manual(values = c(predicted = INK, `at a limit` = RED, pinned = BLUE), name = NULL) +
    scale_fill_manual(values = c(predicted = INK, `at a limit` = RED, pinned = "white"), name = NULL) +
    scale_shape_manual(values = c(predicted = 21, `at a limit` = 21, pinned = 21), name = NULL) +
    geom_text(aes(x = 1.04, y = y, label = label), hjust = 0, size = 3.4, colour = INK) +
    scale_y_continuous(breaks = d$y, labels = d$el, expand = expansion(add = 0.5)) +
    scale_x_continuous(limits = c(0, 1.75), expand = c(0, 0)) +
    theme_minimal(base_size = 13) +
    theme(axis.title = element_blank(), axis.text.x = element_blank(), panel.grid = element_blank(),
          axis.text.y = element_text(face = "bold", colour = INK, size = 12), legend.position = "top", legend.justification = "left")
  if (!is.null(pv) && nrow(pv)) g <- g + geom_point(data = data.frame(x = min(1, preview$v / pv$hi), y = pv$y), aes(x, y), shape = 21, size = 4.2, colour = BLUE, fill = "white", stroke = 1.6)
  g
}

# Element contribution: share of each element's lbs in the melt, by source, stacked to 100%.
contrib_data <- function(out) {
  R <- out$result
  do.call(rbind, lapply(names(R$contrib), function(e) {
    d <- R$contrib[[e]]; tot <- sum(d$lbs)
    d$share <- if (tot > 0) d$lbs / tot * 100 else 0
    d <- d[d$share >= 0.05, ]                          # trace amounts would only add a sliver
    if (!nrow(d)) return(NULL)
    d$el <- e; d
  }))
}
contrib_plot <- function(out) {
  d <- contrib_data(out); els <- out$result$chem$el
  d$el <- factor(d$el, levels = els)
  d$cls <- factor(d$cls, levels = rev(c("heel", "primary", "internal_scrap", "purchased_scrap", "hardener")))
  d <- d[order(d$el, d$cls, d$lbs), ]
  d$grp <- paste(d$cls, d$id)
  wtl <- setNames(vapply(out$result$chem$pct, fmt_wt, ""), els)
  ggplot(d, aes(x = el, y = share, fill = cls, group = interaction(cls, -lbs))) +
    geom_col(position = "stack", width = 0.62, colour = "white", linewidth = 0.5) +
    scale_fill_manual(values = SRC_COL, labels = SRC_LABEL, name = NULL, breaks = c("heel", "primary", "internal_scrap", "purchased_scrap", "hardener")) +
    scale_y_continuous(labels = function(v) paste0(v, "%"), breaks = c(0, 25, 50, 75, 100), expand = c(0, 0)) +
    scale_x_discrete(labels = function(e) paste0(e, "\n", wtl[e], " wt%")) +
    coord_cartesian(ylim = c(0, 100.5)) +
    theme_minimal(base_size = 13) +
    theme(axis.title = element_blank(), panel.grid.major.x = element_blank(), panel.grid.minor = element_blank(),
          panel.grid.major.y = element_line(colour = "#e3e5ea"), legend.position = "top", legend.justification = "left",
          axis.text.x = element_text(colour = INK))
}

kpi <- function(value, label) div(class = "kpi", tags$b(value), tags$span(label))

# Independent self-checks (port of the main cases in alloy-tests.js); chemistry is recomputed from the recipe.
recompute_chem <- function(sc, recipe) {
  f <- sc$furnace; M <- nz(num(f$heelLbs), 0)
  el <- vapply(sc$elements, function(e) M * nz(num(getk(f$heelComp, e)), 0) / 100, 0)
  for (i in seq_len(nrow(recipe))) {
    it <- Filter(function(x) x$id == recipe$id[i], sc$inventory)[[1]]
    M <- M + recipe$lbs[i] * it$recovery
    for (e in sc$elements) el[[e]] <- el[[e]] + recipe$lbs[i] * nz(num(getk(it$comp, e)), 0) / 100 * nz(num(getk(it$elementRecovery, e)), it$recovery)
  }
  list(M = M, pct = el / M * 100)
}
run_self_checks <- function() {
  res <- list()
  t <- function(name, fn) res[[length(res) + 1]] <<- tryCatch(data.frame(Result = "Pass", Check = name, Detail = fn() %||% ""),
                                                              error = function(e) data.frame(Result = "Fail", Check = name, Detail = conditionMessage(e)))
  chk <- function(ok, msg) if (!isTRUE(ok)) stop(msg)
  in_spec <- function(sc, pct) for (e in sc$elements) { l <- getk(sc$alloy$limits, e); if (is.null(l)) next
    chk(is.na(num(l$min)) || pct[[e]] >= num(l$min) - 1e-6, sprintf("%s %.4f below min", e, pct[[e]])); chk(is.na(num(l$max)) || pct[[e]] <= num(l$max) + 1e-6, sprintf("%s %.4f above max", e, pct[[e]])) }
  for (a in SAMPLE_ALLOYS) t(sprintf("%s: optimal, in spec, within furnace and inventory limits", a$code), function() {
    sc <- make_scenario(a$code); o <- solve_scenario(sc, mode = "cost", want_marginals = FALSE)
    chk(o$status == "optimal", paste("status", o$status)); rc <- recompute_chem(sc, o$result$recipe); in_spec(sc, rc$pct)
    chk(abs(rc$M - sc$furnace$meltLbs) < 0.5, "melt weight not met")
    chk(all(o$result$recipe$lbs <= o$result$recipe$avail + 1e-3), "over availability")
    sprintf("$%s · %.4f $/lb melt", fmt_lbs(o$result$cost), o$result$costPerLbMelt) })
  t("Pinned chemistry is hit exactly", function() {
    sc <- make_scenario("6061"); sc$chemPins <- list(Mg = 1.10, Si = 0.70); o <- solve_scenario(sc, want_marginals = FALSE)
    pct <- recompute_chem(sc, o$result$recipe)$pct; chk(abs(pct[["Mg"]] - 1.10) < 1e-4 && abs(pct[["Si"]] - 0.70) < 1e-4, "pin missed")
    sprintf("Mg 1.10 + Si 0.70 → %s vs unpinned", sgn(o$pins$delta, fmt_usd)) })
  t("Pin changes per item add up to the cost change", function() {
    sc <- make_scenario("6061"); sc$chemPins <- list(Mg = 1.15)
    for (m in c("cost", "target")) { o <- solve_scenario(sc, mode = m, want_marginals = FALSE); chk(abs(sum(o$pins$changes$dCost) - o$pins$delta) < 1, paste(m, "sum mismatch")) } })
  t("Pinning an element at its unpinned value changes nothing", function() {
    for (m in c("cost", "target")) { b <- solve_scenario(make_scenario("6061"), mode = m, want_marginals = FALSE)
      for (e in c("Mg", "Fe", "Cu")) { sc <- make_scenario("6061"); sc$chemPins <- setNames(list(b$result$chem$pct[b$result$chem$el == e]), e)
        o <- solve_scenario(sc, mode = m, want_marginals = FALSE); chk(sum(abs(o$pins$changes$dLbs)) < 5, sprintf("%s %s moved", m, e)) } } })
  t("Locked and excluded items are honoured", function() {
    sc <- make_scenario("6061"); sc$overrides <- list(`SCR-UBC` = list(lockLbs = 20000), `SCR-MIX6` = list(exclude = TRUE))
    o <- solve_scenario(sc, mode = "cost", want_marginals = FALSE); r <- o$result$recipe
    chk(abs(r$lbs[r$id == "SCR-UBC"] - 20000) < 0.5, "lock missed"); chk(!("SCR-MIX6" %in% r$id[r$lbs > 1e-6]), "excluded item used") })
  t("Melt-mix limits are honoured", function() {
    sc <- make_scenario("6061"); sc$classLimits <- list(primary = list(min = 25), scrap = list(min = 50, max = 70))
    o <- solve_scenario(sc, mode = "cost", want_marginals = FALSE); gs <- o$result$groupShare
    chk(gs[["primary"]] >= 25 - 1e-4 && gs[["scrap"]] <= 70 + 1e-4, "limit broken"); sprintf("primary %.1f%% · scrap %.1f%%", gs[["primary"]], gs[["scrap"]]) })
  t("Must-use items above a melt-mix max are flagged", function() {
    sc <- make_scenario("6061"); sc$overrides <- list(`SCR-6061-INT` = list(lockLbs = 100000)); sc$classLimits <- list(internal_scrap = list(max = 20))
    o <- solve_scenario(sc, mode = "cost", want_marginals = FALSE); chk(length(o$classConflicts) > 0 && o$status == "infeasible", "not flagged"); o$classConflicts[[1]]$text })
  t("Infeasible case is diagnosed with actionable relaxations", function() {
    sc <- make_scenario("6063"); keep <- c("SCR-MIX6", "SCR-UBC", "SCR-6061-INT")
    for (it in sc$inventory) if (!(it$id %in% keep)) sc$overrides[[it$id]] <- list(exclude = TRUE)
    o <- solve_scenario(sc, mode = "cost"); chk(o$status == "infeasible" && length(o$diagnosis$spec$violations) > 0, "no relaxation"); paste(o$diagnosis$spec$violations, collapse = "; ") })
  t("Validation rejects bad input", function() {
    sc <- make_scenario("6061"); sc$inventory[[1]]$recovery <- 1.4; sc$furnace$meltLbs <- 250000
    chk(solve_scenario(sc)$status == "invalid", "not rejected") })
  do.call(rbind, res)
}

# JSON in/out, compatible with the web page's scenario JSON.
scenario_to_json <- function(sc) {
  sc$inventory <- lapply(sc$inventory, function(i) { i$comp <- as.list(i$comp); if (!is.null(i$elementRecovery)) i$elementRecovery <- as.list(i$elementRecovery); i })
  sc$furnace$heelComp <- as.list(sc$furnace$heelComp)
  toJSON(sc, auto_unbox = TRUE, pretty = TRUE, na = "null", null = "null", digits = NA)
}
scenario_from_json <- function(txt) {
  sc <- fromJSON(txt, simplifyVector = FALSE)
  sc$elements <- unlist(sc$elements)
  for (k in c("overrides", "chemPins", "classLimits")) if (is.null(sc[[k]]) || !length(sc[[k]])) sc[[k]] <- list()
  sc
}

# ============================================================================
# UI
# ============================================================================
CSS <- "
body{font-variant-numeric:tabular-nums}
.note{font-size:13px;color:#5b6270;margin:4px 0 10px}.tag{font-size:12.5px;color:#5b6270}.bad{color:#c1121f}.good{color:#1d7a46}
.step-h{font-size:15px;font-weight:600;display:flex;align-items:center;gap:8px;margin:4px 0 6px}
.step-h .num{display:inline-grid;place-items:center;width:22px;height:22px;border-radius:50%;background:#0b4f8a;color:#fff;font-size:12.5px}
.kpis{display:flex;flex-wrap:wrap;gap:1px;background:#e3e5ea;border:1px solid #e3e5ea;border-radius:10px;overflow:hidden;margin-bottom:16px}
.kpi{flex:1 1 150px;background:#fff;padding:12px 14px}.kpi b{display:block;font-size:24px;line-height:1.15;white-space:nowrap}.kpi span{font-size:13px;color:#5b6270}
.mix td{padding:2px 4px;vertical-align:middle}.mix .form-group{margin:0}.mix input{width:72px}
.mix tr.conf td:first-child{box-shadow:inset 3px 0 0 #c1121f}.mix input.conf{border:2px solid #c1121f}
.conflist{margin:6px 0 0;padding-left:18px;font-size:13.5px;color:#c1121f}
.badge-conf{background:#c1121f;color:#fff;border-radius:12px;padding:2px 10px;font-size:13px;font-weight:600}
.classbar{display:flex;gap:2px;height:14px;margin:4px 0 12px}.classbar i{display:block;min-width:2px}.classbar i:first-child{border-radius:4px 0 0 4px}.classbar i:last-child{border-radius:0 4px 4px 0}
.sw{display:inline-block;width:10px;height:10px;border-radius:2px;margin-right:6px}
.tscroll{overflow-x:auto}
table.recipe,table.plain{width:100%;border-collapse:collapse;font-size:14px}
table.recipe th,table.recipe td,table.plain th,table.plain td{padding:6px 8px;border-bottom:1px solid #e3e5ea;text-align:left;vertical-align:top}
td.n,th.n{text-align:right;white-space:nowrap}
table.recipe tr.ghead td{background:#f4f6f9;font-weight:600}table.recipe tr.ghead .tag{font-weight:400}
.gtog{border:0;background:none;padding:0;font-weight:600;color:#10131a}.gtog .caret{display:inline-block;width:1em;color:#5b6270}
table.recipe tr.item td:first-child{padding-left:24px}table.recipe tr.gone td{color:#5b6270}
table.recipe tr.heelrow td,table.recipe tr.gfoot td{font-size:13px;color:#5b6270}
table.recipe tfoot td{font-weight:700;border-top:2px solid #e3e5ea}
.share{height:6px;background:#f4f6f9;border-radius:3px;margin-top:5px}.share i{display:block;height:100%;border-radius:3px}
.pill{display:inline-block;font-size:12px;padding:1px 7px;border-radius:10px;background:#d6e4f2;margin-left:4px;white-space:nowrap}.pill.new{background:#10131a;color:#fff}
.chg{white-space:nowrap;font-weight:600}
.pinsum{background:#f4f6f9;border-left:3px solid #0b4f8a;border-radius:0 8px 8px 0;padding:8px 12px;margin:0 0 12px;font-size:14px}
.pinchip{display:inline-flex;align-items:center;gap:6px;background:#d6e4f2;border-radius:14px;padding:2px 4px 2px 10px;margin:0 6px 6px 0;font-size:13.5px}
.pinchip button{border:0;background:none;color:#0b4f8a;font-weight:600;text-decoration:underline;font-size:12.5px}
.alertbox{border-left:4px solid #c1121f;background:#f4f6f9;padding:14px 16px;border-radius:0 8px 8px 0}
.invtbl tr.must td:first-child{box-shadow:inset 3px 0 0 #0b4f8a}.invtbl tr.conf td:first-child{box-shadow:inset 3px 0 0 #c1121f}
.invtbl td{vertical-align:middle;padding:4px 6px}.invtbl .form-group{margin:0}.invtbl select,.invtbl input{min-width:110px}
pre.lp{max-height:420px;overflow:auto;font-size:12.5px;background:#f4f6f9;padding:12px;border-radius:8px}
"

ui <- page_sidebar(
  title = "Alloy Maker Simulator",
  theme = bs_theme(version = 5, primary = BLUE, base_font = font_collection("IBM Plex Sans", "system-ui", "-apple-system", "Segoe UI", "sans-serif")),
  fillable = FALSE,
  tags$head(tags$style(HTML(CSS)),
    tags$script(HTML("$(document).on('keyup', '#invFind', function(){ var q = this.value.toLowerCase(); $('#invTable tbody tr').each(function(){ $(this).toggle(!q || this.cells[0].textContent.toLowerCase().indexOf(q) >= 0); }); });"))),
  sidebar = sidebar(width = 370, open = "always",
    div(class = "note", style = "margin:0", textOutput("status", inline = TRUE)),
    div(class = "step-h", span(class = "num", "1"), "Target"),
    selectInput("alloy", "Alloy", choices = setNames(vapply(SAMPLE_ALLOYS, `[[`, "", "code"), vapply(SAMPLE_ALLOYS, `[[`, "", "name")), selected = "6061"),
    layout_columns(col_widths = c(7, 5),
      selectInput("mode", "Objective", choices = c("Cheapest, then closest to target" = "target", "Cheapest only" = "cost")),
      numericInput("tol", "Cost tolerance %", value = 5, min = 0, max = 10, step = 0.1)),
    hr(style = "margin:4px 0"),
    div(class = "step-h", span(class = "num", "2"), "Furnace and heel"),
    div(class = "note", style = "margin:0", sprintf("%s: %s to %s lbs melt, heel included.", SAMPLE_FURNACE$name, fmt_lbs(SAMPLE_FURNACE$minLbs), fmt_lbs(SAMPLE_FURNACE$maxLbs))),
    numericInput("meltLbs", "Melt weight, lbs", value = SAMPLE_FURNACE$meltLbs, min = SAMPLE_FURNACE$minLbs, max = SAMPLE_FURNACE$maxLbs, step = 1000),
    div(class = "note", style = "margin-top:-8px", "Total metal after melting, heel included. Leave blank to let the optimizer choose within the furnace range."),
    layout_columns(col_widths = c(6, 6),
      selectInput("heelAlloy", "Heel alloy", choices = c(setNames(vapply(SAMPLE_ALLOYS, `[[`, "", "code"), vapply(SAMPLE_ALLOYS, `[[`, "", "name")), "Empty furnace (no heel)" = ""), selected = "6063"),
      numericInput("heelLbs", "Heel weight, lbs", value = SAMPLE_FURNACE$heelLbs, min = 0, step = 1000)),
    accordion(open = FALSE, accordion_panel("Heel chemistry, wt%",
      div(class = "note", style = "margin:0 0 6px", "Filled from the heel alloy's target (or mid-spec). Overwrite with the previous heat's spectro result."),
      layout_column_wrap(width = "90px", !!!lapply(SAMPLE_ELEMENTS, function(e) numericInput(paste0("hc_", e), e, value = round(heel_chem_from_alloy(alloy_by_code("6063"), e), 3), min = 0, step = 0.01))))),
    hr(style = "margin:4px 0"),
    div(class = "step-h", span(class = "num", "3"), "Melt mix limits"),
    div(class = "note", style = "margin:0", "Share of melt lbs (after melt loss; the heel counts in the total) from each class."),
    tags$table(class = "mix", tags$thead(tags$tr(tags$th("Class"), tags$th("Min %"), tags$th("Max %"), tags$th("Now"))),
      tags$tbody(lapply(CLASS_GROUPS, function(g) tags$tr(id = paste0("mixrow_", g$key),
        tags$td(g$label), tags$td(numericInput(paste0("mix_", g$key, "_min"), NULL, 0, min = 0, max = 100, step = 1)),
        tags$td(numericInput(paste0("mix_", g$key, "_max"), NULL, 100, min = 0, max = 100, step = 1)), tags$td(class = "n", textOutput(paste0("mixnow_", g$key), inline = TRUE)))))),
    uiOutput("mixConf"),
    actionLink("clearMix", "Reset to 0–100%"),
    hr(style = "margin:4px 0"),
    div(class = "step-h", span(class = "num", "4"), "Inventory"),
    div(class = "note", style = "margin:0", textOutput("invSum", inline = TRUE)),
    div(actionButton("openInv", "Pre-assign items…", class = "btn-outline-primary btn-sm"), uiOutput("invBadge", inline = TRUE))
  ),
  uiOutput("banner"),
  uiOutput("kpis"),
  uiOutput("mainResults"),
  navset_card_tab(id = "detail",
    nav_panel("Why this recipe", uiOutput("why")),
    nav_panel("Inventory data", div(class = "note", sprintf("Inventory chemistry (%d items)", length(SAMPLE_INVENTORY))), DTOutput("invData")),
    nav_panel("Advanced",
      h6("Scenario JSON"),
      div(class = "note", "Edit the scenario (same format as the web page: elements, inventory, alloy, furnace, overrides, chemPins, classLimits), then solve it."),
      textAreaInput("json", NULL, width = "100%", rows = 12),
      div(actionButton("solveJson", "Solve pasted scenario", class = "btn-primary btn-sm"), actionButton("resetJson", "Back to setup", class = "btn-outline-secondary btn-sm"), textOutput("jsonMsg", inline = TRUE)),
      h6("LP model", style = "margin-top:18px"),
      div(class = "note", "The cost-only model in CPLEX LP format, generated from the scenario. Duals and marginal values come from this model."),
      uiOutput("lp"),
      h6("Self-checks", style = "margin-top:18px"),
      div(class = "note", "Solver checks on the sample data; chemistry is recomputed independently from each recipe."),
      actionButton("runChecks", "Run checks", class = "btn-outline-primary btn-sm"), uiOutput("checks"))
  )
)

# ============================================================================
# Server
# ============================================================================
server <- function(input, output, session) {
  rv <- reactiveValues(pins = list(), use = setNames(rep("", length(ITEM_KEYS)), ITEM_KEYS), qty = setNames(rep(NA_real_, length(ITEM_KEYS)), ITEM_KEYS),
                       preview = NULL, prev_base = NULL, last_ok = NULL, slider_set = NA, collapsed = character(), custom = NULL, checks = NULL)

  # ---- heel ----
  observeEvent(input$heelAlloy, {
    if (!nzchar(input$heelAlloy)) { updateNumericInput(session, "heelLbs", value = 0); for (e in SAMPLE_ELEMENTS) updateNumericInput(session, paste0("hc_", e), value = 0); return() }
    hc <- heel_chem_from_alloy(alloy_by_code(input$heelAlloy), SAMPLE_ELEMENTS)
    for (e in SAMPLE_ELEMENTS) updateNumericInput(session, paste0("hc_", e), value = round(hc[[e]], 3))
    if (isTRUE(input$heelLbs == 0)) updateNumericInput(session, "heelLbs", value = SAMPLE_FURNACE$heelLbs)
  }, ignoreInit = TRUE)
  observeEvent(input$alloy, { rv$pins <- list(); rv$preview <- NULL }, ignoreInit = TRUE)
  observeEvent(input$clearMix, for (g in CLASS_GROUPS) { updateNumericInput(session, paste0("mix_", g$key, "_min"), value = 0); updateNumericInput(session, paste0("mix_", g$key, "_max"), value = 100) })

  # ---- inventory pre-assignment ----
  overrides <- reactive({
    ov <- list()
    for (i in seq_along(SAMPLE_INVENTORY)) {
      k <- ITEM_KEYS[i]; u <- rv$use[[k]]; q <- max(0, nz(rv$qty[[k]], 0)); id <- SAMPLE_INVENTORY[[i]]$id
      if (u == "exclude") ov[[id]] <- list(exclude = TRUE) else if (u == "min") ov[[id]] <- list(minLbs = q) else if (u == "lock") ov[[id]] <- list(lockLbs = q)
    }
    ov
  })
  lapply(seq_along(SAMPLE_INVENTORY), function(i) {
    k <- ITEM_KEYS[i]
    observeEvent(input[[paste0("use_", k)]], {
      u <- input[[paste0("use_", k)]]; rv$use[[k]] <- u
      if (u %in% c("min", "lock") && is.na(rv$qty[[k]])) { rv$qty[[k]] <- 5000; updateNumericInput(session, paste0("qty_", k), value = 5000) }
    }, ignoreInit = TRUE)
    observeEvent(input[[paste0("qty_", k)]], rv$qty[[k]] <- input[[paste0("qty_", k)]], ignoreInit = TRUE)
  })
  observeEvent(input$openInv, {
    conf_items <- unique(unlist(lapply(result()$classConflicts, `[[`, "items")))
    rows <- lapply(seq_along(SAMPLE_INVENTORY), function(i) {
      it <- SAMPLE_INVENTORY[[i]]; k <- ITEM_KEYS[i]; u <- rv$use[[k]]
      tags$tr(class = paste(if (u %in% c("min", "lock")) "must", if (it$id %in% conf_items) "conf"),
        tags$td(it$name, div(class = "tag", it$id, " · ", CLASS_LABEL[[it$melt_class]], if (it$id %in% conf_items) span(class = "bad", " · conflicts with a melt mix limit"))),
        tags$td(class = "n", fmt_lbs(it$availableLbs)), tags$td(class = "n", sprintf("%.2f", it$cost)),
        tags$td(selectInput(paste0("use_", k), NULL, c("Optimizer decides" = "", "Must use, at least" = "min", "Must use, exactly" = "lock", "Exclude" = "exclude"), selected = u, width = "170px")),
        tags$td(numericInput(paste0("qty_", k), NULL, value = rv$qty[[k]], min = 0, step = 1000, width = "120px")))
    })
    showModal(modalDialog(title = "Pre-assign inventory", size = "xl", easyClose = TRUE, footer = tagList(actionButton("clearMust", "Clear all", class = "btn-outline-secondary"), modalButton("Done")),
      div(class = "note", "Items the charge must contain (at least, or exactly, a quantity), or must not use. Changes re-solve immediately."),
      tags$input(id = "invFind", type = "search", class = "form-control", placeholder = "Find item: name, ID or class", style = "max-width:320px;margin-bottom:8px"),
      div(class = "tscroll", tags$table(id = "invTable", class = "plain invtbl", tags$thead(tags$tr(tags$th("Item"), tags$th(class = "n", "Avail lbs"), tags$th(class = "n", "$/lb"), tags$th("Use"), tags$th("lbs"))), tags$tbody(rows)))))
  })
  observeEvent(input$clearMust, {
    rv$use[] <- ""; rv$qty[] <- NA
    for (k in ITEM_KEYS) { updateSelectInput(session, paste0("use_", k), selected = ""); updateNumericInput(session, paste0("qty_", k), value = NA) }
  })

  # ---- scenario and solve ----
  setup_scenario <- reactive({
    sc <- make_scenario(input$alloy)
    melt <- input$meltLbs
    sc$furnace$meltLbs <- if (is.null(melt) || is.na(melt)) NULL else melt
    sc$furnace$heelAlloy <- if (nzchar(input$heelAlloy)) input$heelAlloy else NULL
    sc$furnace$heelLbs <- max(0, nz(num(input$heelLbs), 0))
    sc$furnace$heelComp <- as.list(vapply(SAMPLE_ELEMENTS, function(e) max(0, nz(num(input[[paste0("hc_", e)]]), 0)), 0))
    sc$overrides <- overrides()
    sc$classLimits <- setNames(lapply(CLASS_GROUPS, function(g) list(min = nz(num(input[[paste0("mix_", g$key, "_min")]]), 0), max = nz(num(input[[paste0("mix_", g$key, "_max")]]), 100))), vapply(CLASS_GROUPS, `[[`, "", "key"))
    sc$chemPins <- rv$pins
    sc
  }) |> debounce(300)
  observeEvent(setup_scenario(), rv$custom <- NULL, ignoreInit = TRUE)   # any setup change leaves a pasted scenario
  scenario <- reactive(rv$custom %||% setup_scenario())
  result <- reactive({
    req(scenario())
    tryCatch(solve_scenario(scenario(), mode = input$mode, tol_pct = nz(num(input$tol), 0)),
             error = function(e) list(status = "invalid", validation = list(errors = paste("Solver error:", conditionMessage(e)), warnings = character())))
  })
  observeEvent(scenario(), updateTextAreaInput(session, "json", value = as.character(scenario_to_json(scenario()))))

  output$status <- renderText({ o <- result(); switch(o$status, optimal = sprintf("Optimal · %s%s", scenario()$alloy$code, if (!is.null(rv$preview)) " · previewing a pin" else ""), infeasible = "Infeasible", "Invalid input") })
  output$banner <- renderUI(if (!is.null(rv$custom)) div(class = "pinsum", "Showing the pasted scenario from Advanced. Change any setup input, or press “Back to setup”, to return."))
  output$invSum <- renderText({ u <- rv$use; must <- sum(u %in% c("min", "lock")); ex <- sum(u == "exclude")
    sprintf("Inventory: %d items, %s%s", length(u), if (must) paste(must, "must-use") else "none pre-assigned", if (ex) sprintf(", %d excluded", ex) else "") })
  output$invBadge <- renderUI({ n <- length(unique(unlist(lapply(result()$classConflicts, `[[`, "items")))); if (n) span(class = "badge-conf", sprintf("%d item%s in conflict", n, if (n > 1) "s" else "")) })
  lapply(CLASS_GROUPS, function(g) output[[paste0("mixnow_", g$key)]] <- renderText({ o <- result(); if (o$status == "optimal") sprintf("%.1f%%", o$result$groupShare[[g$key]]) else "—" }))
  output$mixConf <- renderUI({
    cs <- result()$classConflicts %||% list()
    keys <- vapply(CLASS_GROUPS, `[[`, "", "key")
    hl <- vapply(cs, function(c) sprintf("$('#mixrow_%s').addClass('conf');$('#mix_%s_%s').addClass('conf');", c$group, c$group, c$bound), "")
    tagList(tags$script(HTML(paste0("$('.mix tr').removeClass('conf');$('.mix input').removeClass('conf');", paste(hl, collapse = "")))),
      if (length(cs)) tags$ul(class = "conflist", lapply(cs, function(c) tags$li(c$text, if (length(c$items)) paste0(" Check: ", paste(vapply(c$items, function(id) Filter(function(x) x$id == id, SAMPLE_INVENTORY)[[1]]$name, ""), collapse = ", "), ".")))))
  })

  # ---- pins: pick an element, move the slider to preview, apply or cancel ----
  observeEvent(input$pinEl, {
    o <- result(); req(o$status == "optimal")
    ch <- o$result$chem[o$result$chem$el == input$pinEl, ]; hi <- gauge_hi(ch)
    v <- if (!is.na(ch$pinned)) ch$pinned else round(ch$pct, 3)
    rv$slider_set <- v; rv$preview <- NULL
    updateSliderInput(session, "pinVal", min = 0, max = signif(hi, 3), value = v, step = signif(hi / 400, 1))
  })
  observeEvent(input$pinVal, {
    if (isTRUE(abs(input$pinVal - rv$slider_set) < 1e-9)) return()     # programmatic update, not a user move
    if (is.null(rv$preview) || rv$preview$el != input$pinEl) { rv$prev_base <- result()$pins$baseline; rv$last_ok <- NULL }
    rv$preview <- list(el = input$pinEl, v = round(input$pinVal, 3))
  }, ignoreInit = TRUE)
  observeEvent(input$gauge_click, {   # clicking a gauge track previews that value
    o <- result(); req(o$status == "optimal", !is.null(input$gauge_click$x))
    ch <- o$result$chem; n <- nrow(ch); i <- n - round(input$gauge_click$y) + 1
    req(i >= 1, i <= n, input$gauge_click$x >= 0, input$gauge_click$x <= 1.02)
    el <- ch$el[i]; hi <- gauge_hi(ch[i, ]); v <- round(min(1, input$gauge_click$x) * hi, 3)
    updateSelectInput(session, "pinEl", selected = el)
    rv$prev_base <- o$pins$baseline; rv$last_ok <- NULL; rv$preview <- list(el = el, v = v); rv$slider_set <- v
    session$onFlushed(function() updateSliderInput(session, "pinVal", min = 0, max = signif(hi, 3), value = v, step = signif(hi / 400, 1)), once = TRUE)
  })
  preview_raw <- reactive({
    pv <- rv$preview; req(pv)
    sc <- scenario(); sc$chemPins[[pv$el]] <- pv$v
    o <- tryCatch(solve_scenario(sc, mode = input$mode, tol_pct = nz(num(input$tol), 0), want_marginals = FALSE, baseline = rv$prev_base), error = function(e) NULL)
    list(pv = pv, sc = sc, out = o)
  })
  preview <- debounce(preview_raw, 150)
  observeEvent(preview(), {
    p <- preview(); if (!is.null(p$out) && p$out$status == "optimal") { rv$last_ok <- p; if (is.null(rv$prev_base)) rv$prev_base <- p$out$pins$baseline }
  })
  observeEvent(input$applyPin, { pv <- rv$preview; req(pv); rv$pins[[pv$el]] <- pv$v; rv$preview <- NULL; rv$slider_set <- pv$v })
  observeEvent(input$cancelPin, { rv$preview <- NULL })
  observeEvent(input$clearPins, { rv$pins <- list(); rv$preview <- NULL })
  observeEvent(input$unpin, { rv$pins[[input$unpin]] <- NULL; rv$preview <- NULL })
  observeEvent(input$toggle_group, { k <- input$toggle_group; rv$collapsed <- if (k %in% rv$collapsed) setdiff(rv$collapsed, k) else c(rv$collapsed, k) })

  # What the result cards show: the live preview when one is running, else the committed solve.
  shown <- reactive({
    o <- result(); pv <- rv$preview
    if (is.null(pv) || o$status != "optimal") return(list(out = o, sc = scenario(), preview = NULL, note = NULL))
    p <- tryCatch(preview(), error = function(e) NULL)
    if (!is.null(p) && identical(p$pv, pv) && !is.null(p$out) && p$out$status == "optimal") return(list(out = p$out, sc = p$sc, preview = pv, note = NULL))
    lo <- rv$last_ok
    note <- if (!is.null(p) && identical(p$pv, pv)) sprintf("No in-spec charge with %s at %s%s.", pv$el, fmt_wt(pv$v), if (!is.null(lo)) sprintf("; showing %s at %s", lo$pv$el, fmt_wt(lo$pv$v)) else "") else NULL
    if (!is.null(lo) && lo$pv$el == pv$el) list(out = lo$out, sc = lo$sc, preview = lo$pv, note = note) else list(out = o, sc = scenario(), preview = pv, note = note)
  })

  # ---- results ----
  output$kpis <- renderUI({
    s <- shown(); o <- s$out; req(o$status == "optimal"); R <- o$result
    div(class = "kpis",
      kpi(fmt_usd(R$cost), paste0("Charge cost", if (o$mode == "target") paste0(" · cheapest is ", fmt_usd(o$cheapest$cost)) else "")),
      kpi(sprintf("$%.4f", R$costPerLbMelt), "per lb of melt"),
      kpi(fmt_lbs(R$meltLbs), sprintf("lbs melt (incl. %s heel%s)", fmt_lbs(R$heelLbs), if (!is.null(s$sc$furnace$heelAlloy)) paste(" of", s$sc$furnace$heelAlloy) else "")),
      kpi(fmt_lbs(R$chargeLbs), sprintf("lbs charged · %d items", sum(R$recipe$lbs > 0.5))),
      if (!is.null(o$mandates)) kpi(if (is.na(o$mandates$premium)) "—" else fmt_usd(o$mandates$premium), "extra cost of must-use items"),
      kpi(sprintf("%.0f ms", R$solveMs), "solve time"))
  })
  output$mainResults <- renderUI({
    o <- result()
    if (o$status == "invalid") return(div(class = "alertbox", tags$b("Input problems"), tags$ul(lapply(o$validation$errors, tags$li))))
    if (o$status == "infeasible") {
      d <- o$diagnosis
      lst <- function(k) if (!isTRUE(d[[k]]$feasible)) tags$li("No relaxation of this kind fixes it.") else if (length(d[[k]]$violations)) lapply(d[[k]]$violations, tags$li) else tags$li("None needed.")
      return(div(class = "alertbox", h5(class = "bad", "No in-spec charge exists"),
        div(class = "note", "Two smallest-change fixes, found by re-solving with penalised slack:"),
        if (!is.null(d$pins)) p(tags$b(if (isTRUE(d$pins$feasible)) "The pinned chemistry causes this." else "Pins are not the only cause."), if (isTRUE(d$pins$feasible)) sprintf("Unpinned, the cheapest in-spec charge costs %s. Move or clear a pin.", fmt_usd(d$pins$cost)), actionButton("clearPins", "Clear pins", class = "btn-outline-primary btn-sm")),
        if (!is.null(d$mandates)) p(tags$b(if (isTRUE(d$mandates$feasible)) "The must-use items cause this." else "Must-use items are not the only cause."), if (isTRUE(d$mandates$feasible)) sprintf("Without them, an in-spec charge costs %s.", fmt_usd(d$mandates$cost))),
        if (length(o$classConflicts)) p(tags$b("Melt mix limits conflict with the pre-assigned inventory (highlighted in setup): "), paste(vapply(o$classConflicts, `[[`, "", "text"), collapse = " ")),
        tags$b("Accept off-spec chemistry"), tags$ul(lst("spec")), tags$b("Or change inventory / caps"), tags$ul(lst("inventory"))))
    }
    tagList(
      layout_columns(col_widths = breakpoints(sm = 12, xl = c(7, 5)),
        card(card_body(uiOutput("recipe"))),
        card(card_body(
          h5(sprintf("Predicted chemistry vs %s", scenario()$alloy$name)),
          div(class = "note", "Click a gauge, or pick an element and move the slider, to preview a pinned value; the charge makeup updates as you move. Apply keeps the pin."),
          plotOutput("gauges", height = paste0(40 * length(SAMPLE_ELEMENTS) + 50, "px"), click = "gauge_click"),
          uiOutput("pinControls")))),
      card(card_body(
        h5("Element contribution"),
        div(class = "note", "Where each element in the melt comes from, as a share of that element's lbs (after recovery). Colour is the source class; white gaps separate individual items. Hover a bar for the breakdown."),
        plotOutput("contrib", height = "300px", hover = hoverOpts("contrib_hover", delay = 80)),
        uiOutput("contribHover"),
        tags$details(tags$summary("Contribution table"), tableOutput("contribTable"))))
    )
  })
  output$recipe <- renderUI({ s <- shown(); req(s$out$status == "optimal"); recipe_card_html(s$out, s$sc, rv$collapsed, s$note, s$preview) })
  output$gauges <- renderPlot({ s <- shown(); req(s$out$status == "optimal"); gauge_plot(s$out, s$preview) }, res = 96)
  output$pinControls <- renderUI({
    o <- result(); req(o$status == "optimal")
    sel <- isolate(input$pinEl) %||% "Mg"; ch <- o$result$chem[o$result$chem$el == sel, ]; hi <- gauge_hi(ch)
    v <- isolate(rv$preview$v) %||% (if (!is.na(ch$pinned)) ch$pinned else round(ch$pct, 3))
    isolate(rv$slider_set <- v)
    tagList(
      layout_columns(col_widths = c(3, 9),
        selectInput("pinEl", "Element", choices = SAMPLE_ELEMENTS, selected = sel),
        sliderInput("pinVal", "Pin at, wt%", min = 0, max = signif(hi, 3), value = v, step = signif(hi / 400, 1), width = "100%")),
      div(actionButton("applyPin", "Apply pin", class = "btn-primary btn-sm"), actionButton("cancelPin", "Cancel preview", class = "btn-outline-secondary btn-sm"),
          if (length(rv$pins)) actionButton("clearPins", "Clear all pins", class = "btn-outline-secondary btn-sm")),
      if (length(rv$pins)) div(style = "margin-top:8px", lapply(names(rv$pins), function(e) span(class = "pinchip", sprintf("%s pinned at %s", e, fmt_wt(rv$pins[[e]])),
        tags$button(type = "button", onclick = sprintf("Shiny.setInputValue('unpin', '%s', {priority: 'event'})", e), "unpin")))),
      lapply(Filter(function(w) grepl("pinned", w), o$validation$warnings), function(w) div(class = "note bad", w)))
  })
  output$contrib <- renderPlot({ o <- result(); req(o$status == "optimal"); contrib_plot(o) }, res = 96)
  output$contribHover <- renderUI({
    h <- input$contrib_hover; o <- result(); req(o$status == "optimal")
    if (is.null(h$x)) return(div(class = "note", "Hover a bar to list every item's share of that element."))
    els <- o$result$chem$el; i <- round(h$x); req(i >= 1, i <= length(els)); e <- els[i]
    d <- contrib_data(o); d <- d[d$el == e, ]; d <- d[order(match(d$cls, c("heel", "primary", "internal_scrap", "purchased_scrap", "hardener")), -d$lbs), ]
    div(class = "pinsum", tags$b(sprintf("%s · %s wt%% in melt: ", e, fmt_wt(o$result$chem$pct[i]))),
        paste(sprintf("%s %.1f%%", d$name, d$share), collapse = " · "))
  })
  output$contribTable <- renderTable({
    o <- result(); req(o$status == "optimal"); d <- contrib_data(o)
    srcs <- intersect(c("heel", "primary", "internal_scrap", "purchased_scrap", "hardener"), unique(d$cls))
    tab <- data.frame(Element = o$result$chem$el)
    for (k in srcs) tab[[SRC_LABEL[[k]]]] <- vapply(tab$Element, function(e) { s <- sum(d$share[d$el == e & d$cls == k]); if (s > 0) sprintf("%.1f%%", s) else "—" }, "")
    tab
  }, striped = FALSE, align = "l")

  output$why <- renderUI({
    o <- result()
    if (o$status != "optimal") return(div(class = "note", if (o$status == "infeasible") "No in-spec charge exists, so there is no recipe to explain. See the fixes above." else "No recipe to explain: fix the input problems first."))
    m <- o$marginals; fr <- o$binding[grepl("^furnace", o$binding$row), ]
    rc <- o$reducedCosts[order(o$reducedCosts$reducedCost), ]
    tagList(
      h6("Binding constraints"),
      div(class = "note", "Limits the cheapest charge is pressed against, from the cheapest-only solve. Saving = cost reduction from re-solving with that one limit relaxed by the step shown."),
      tags$table(class = "plain", tags$thead(tags$tr(tags$th("Binding constraint"), tags$th("Relax by"), tags$th(class = "n", "Saving"))),
        tags$tbody(if (nrow(m)) lapply(seq_len(nrow(m)), function(i) tags$tr(tags$td(m$label[i]), tags$td(m$step[i]), tags$td(class = "n", fmt_usd(m$saving[i])))) else tags$tr(tags$td(colspan = 3, "No binding limits.")),
          lapply(seq_len(nrow(fr)), function(i) tags$tr(tags$td(fr$label[i]), tags$td("—"), tags$td(class = "n", "—"))))),
      h6("Unused inventory", style = "margin-top:24px;color:#5b6270"),
      tags$table(class = "plain", tags$thead(tags$tr(tags$th("Unused item"), tags$th(class = "n", "Now $/lb"), tags$th(class = "n", "Enters below $/lb"))),
        tags$tbody(if (nrow(rc)) lapply(seq_len(nrow(rc)), function(i) tags$tr(tags$td(rc$name[i], div(class = "tag", rc$id[i])), tags$td(class = "n", sprintf("%.2f", rc$unitCost[i])),
          tags$td(class = "n", if (rc$enterBelow[i] > 0) sprintf("%.3f", rc$enterBelow[i]) else "never at ≥ $0"))) else tags$tr(tags$td(colspan = 3, "Every item is used.")))),
      div(class = "note", "“Enters below” is the price at which an unused item would start to appear in the cheapest recipe (from GLPK reduced costs)."))
  })
  output$invData <- renderDT({
    d <- do.call(rbind, lapply(SAMPLE_INVENTORY, function(i) data.frame(Item = i$name, ID = i$id, Class = CLASS_LABEL[[i$melt_class]], `Avail lbs` = i$availableLbs, `$/lb` = i$cost,
      Recovery = sprintf("%.1f%%", i$recovery * 100), `Max % of charge` = nz(num(i$maxPct), NA), t(i$comp[SAMPLE_ELEMENTS]), check.names = FALSE)))
    datatable(d, rownames = FALSE, options = list(pageLength = 15, scrollX = TRUE)) |> formatRound("Avail lbs", 0)
  })
  output$lp <- renderUI({ o <- result(); tags$pre(class = "lp", o$lp %||% "") })
  observeEvent(input$solveJson, {
    sc <- tryCatch(scenario_from_json(input$json), error = function(e) e)
    if (inherits(sc, "error")) { output$jsonMsg <- renderText(paste(" Not valid JSON:", conditionMessage(sc))); return() }
    output$jsonMsg <- renderText(""); rv$custom <- sc; rv$preview <- NULL
  })
  observeEvent(input$resetJson, { rv$custom <- NULL })
  observeEvent(input$runChecks, rv$checks <- run_self_checks())
  output$checks <- renderUI({
    ck <- rv$checks; req(ck); np <- sum(ck$Result == "Pass")
    tagList(div(class = if (np == nrow(ck)) "good" else "bad", style = "margin:8px 0", sprintf("%d of %d passed", np, nrow(ck))),
      tags$table(class = "plain", tags$thead(tags$tr(tags$th("Result"), tags$th("Check"), tags$th("Detail"))),
        tags$tbody(lapply(seq_len(nrow(ck)), function(i) tags$tr(tags$td(class = if (ck$Result[i] == "Pass") "good" else "bad", ck$Result[i]), tags$td(ck$Check[i]), tags$td(class = "tag", ck$Detail[i]))))))
  })
}

shinyApp(ui, server)
