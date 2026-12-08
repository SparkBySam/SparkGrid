# Gaps

Pick the top item that belongs to the current phase in `docs/STATUS.md`. Do not start a later phase early.

## This phase

Workflow gates W1–W8 are done. Correct answers is the next phase and is not started.

## Later, in order

1. Correct answers. Range reads must use calculated precedents. `TEXT` must follow the format code. Long formula chains must evaluate iteratively. Nov 18 (1.5): TEXT and cell formats match Excel in 480 cells, and long chains calculate in linear time; see `docs/STATUS.md`. The only known saved-result exception today is the malformed formula recorded in `corpus/known-differences.md`. Do not special-case that cell in the engine.
2. Typed entries other apps read differently: done in 1.7 (`3/4`, `15-Mar` and `1-2` are dates this year shown `d-mmm`, `2/30` February 1930; `1 1/2` is 1.5 shown `# ?/?`; a typed `#N/A` is the error, saved as one; `'007` keeps 007 since 1.6; SUM over times takes their format since 1.6).
3. From the Nov 18 edge-case check against Excel 16.115: 
4. From the second Nov 18 batch against Excel 16.115, in rough order of how often workbooks need them:
6. Done in 1.9: the comma union operator in brackets (`SUM((B1:B3,B5:B6))`, also COUNT, MAX, MIN, AVERAGE and the other aggregates, LARGE and the like, AREAS); CELL's "width" (spills the width and whether it is the default), "format", "color", "parentheses" and "protect"; ISFORMULA of a range spills (`UnionCellIsFormulaTests`).
7. Done in 1.9: LEN, LEFT, MID, RIGHT, FIND, SEARCH and REPLACE (and their B forms, which give the same in English) count UTF-16 units as Excel does: ห้าบาทถ้วน is 10, an emoji 2 (`ExcelTextUnitTests`).
8. Done in 1.9: saved results after a step that makes them all stale (a sort, a moved block, an Undo or Redo of a paste, fill or an assistant's write). Up to 40,000 formulas the save calculates them (since Nov 19); above that, since 1.9 Save, Save As and autosave calculate them as the file is written (18.4 s for the 115k-formula stress workbook, off the main thread, with a spinner on the save button), so a save soon after the step keeps every result. The save a close or Quit asks for still leaves them out, so quitting isn't held up; the formulas are saved and Excel and Spark Grid recalculate on open.
9. Done in 1.9: a defined name that is a formula (`=Data!$B$1*2`, `=OFFSET(Data!$A$1,0,0,COUNTA(Data!$A:$A))`, a name reading a name) puts the cells its formula reads into the workbook dependency graph, so editing them recalculates formulas that use the name on any sheet (`NamedFormulaDependencyTests`). Same-sheet reads already followed the name.
