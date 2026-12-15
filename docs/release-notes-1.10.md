# Spark Grid 1.10 release notes

Draft text for App Store Connect for 1.10 (18), from the project's files; not pasted yet. Updated Dec 14: the new languages stay out of 1.10 (Sam), and the fixes since Dec 9 are added. Text for the App Store must not name other companies' products, and App Store Connect rejects "<" in What's New. What's New must stay under 4,000 characters.

## What's New in This Version

Your currency and number style, moving rows and columns by dragging, and a long list of fixes from real everyday use.

New
• Your currency: the Currency button uses your Mac's currency. Choose another symbol, and whether it goes before or after the number, in Settings > General or Format Cells.
• Your number style: numbers show and type the way your region writes them, such as 1 234,50 € in France. Saved files and formulas stay in the standard form, so they open the same anywhere.
• Move rows and columns: select whole rows or columns and drag them to a new place. Formulas, names and highlights follow.
• Delete Cells: remove just the selected cells and shift the cells below up, or the cells to the right left. Formulas follow.
• Copy cells as a table: copied cells paste into mail and documents as a formatted table.
• Rows that repeat on every printed page, read from your file or set in Print.

Improved
• CSV files keep leading zeros (00123), spaces, dates, negative amounts in brackets and a sep= line, and saving one writes formula results.
• Printing and PDF include charts and pictures.
• Numbers line up on the right, as in other spreadsheet apps, and currency shows thousands separators: $1,250.00.
• New charts pick a sensible column to plot and label every category that fits.
• Lookups work over typed-in tables and CHOOSE, and a formula missing its closing brackets is closed when you press Return.
• Files keep hidden gridlines and their column widths.

Fixed
• Replace no longer changes the hidden digits of a rounded number.
• A cell with a line break shows both lines' text.
• Status bar Sum and Average leave out dates.
• Workbooks from early versions of Spark Grid no longer open with each highlight rule twice.
• New Spreadsheet works when no window is open.
• Workbooks with tables and pivot tables save cleanly for other spreadsheet apps.
• Dates with a language tag in their format show just the date.
• Spark Grid no longer takes over as your default spreadsheet app.
• The General tab of Settings fits on smaller screens.
• Numbers written like 1.5E+19 stay numbers when saved.
• Column filters read numbers in your region's style and in any currency.
• CSV dates such as 05/04/2026 open in your region's order.
• Highlight rules written as formulas follow inserted, deleted and moved rows and columns.
• Redo works after undoing Duplicate Sheet, and cancelling a new PivotTable no longer marks the window as edited.
• Amounts typed as 25%, 1,234 or $1.50 save as numbers, so other apps can add them up.
• A formula that sums a range containing itself now shows a circular reference right away.
• Text such as 0x3f or inf stays text instead of becoming a number.
• Shift-click a cell to select the box from the active cell to it, and Shift-click a column or row header to select every column or row up to it.

## Promotional Text

Spark Grid now shows money and numbers the way your region writes them, lets you drag rows and columns into place, and brings dozens of fixes from everyday use.

## Build

1.10 (18), Mac and Quick Look. The iPad target stays 1.7 (13).
