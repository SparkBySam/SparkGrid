import SparkGridCore
import SwiftUI

/// Help on iPad (Nov 25): the Mac's topics, written for touch and the iPad's menus.
struct iPadHelpView: View {
  @Environment(\.dismiss) private var dismiss

  struct Topic: Identifiable {
    let title: String
    let symbol: String
    let paragraphs: [String]
    var id: String { title }
  }

  static let topics: [Topic] = [
    Topic(
      title: "Getting Around", symbol: "hand.draw",
      paragraphs: [
        String(
          localized:
            "Tap a cell to select it. Press and hold, then drag, to select a range. Pinch to zoom; drag a line between column letters or row numbers to resize."
        ),
        String(
          localized:
            "Edit › Go To jumps to an address such as U37, a range such as B2:D40, a cell on another sheet such as Sales!A1, or a defined name. With a keyboard, arrows move, Tab and Return move right and down, and Shift-arrow selects."
        ),
        String(
          localized:
            "Edit › Select Blank Cells selects the empty cells in the selection, or in the part of the sheet that holds data when one cell is selected. Fill colors, formats and Clear reach them all, and Rows & Columns › Delete Rows in the press-and-hold menu removes their rows."
        ),
        String(
          localized:
            "The font menu's Add Fonts… loads .ttf, .otf or .ttc files from Files, and they stay in the menu."
        ),
      ]),
    Topic(
      title: String(localized: "Typing and Editing"), symbol: "character.cursor.ibeam",
      paragraphs: [
        String(
          localized:
            "Tap the formula bar, or double-tap a cell, to type. Start with an apostrophe (') to keep something as text, such as '00123."
        ),
        String(
          localized:
            "Typing the start of text already in the column offers the rest, selected: type We and West appears. Return takes it, typing on replaces it, Delete removes it. Settings › Typing turns it off."
        ),
        String(
          localized:
            "Drag the dot at the corner of the selection to fill: Jan becomes Feb, Mar…; 10, 20 goes on 30, 40; a formula moves with each cell. Press and hold a cell for Cut, Copy, Paste, Paste Special, Fill, rows and columns, and notes."
        ),
        String(
          localized:
            "The paintbrush at the left of the format bar is Format Painter: tap it, then the cells to give the same look. The … button's Cell Styles gives cells a ready-made look in one step: Good, Bad and Neutral, Input and Output, headings, Title and Total. Every change can be undone."
        ),
      ]),
    Topic(
      title: "Formulas", symbol: "function",
      paragraphs: [
        String(
          localized:
            "Start with = to write a formula, such as =SUM(B2:B20). Insert › Function lists every function by kind with a search; while you type, the arguments of the function you are in show under the formula bar."
        ),
        String(
          localized:
            "Insert › Names gives cells a name to use in formulas, such as =SUM(Sales). When a file uses a function Spark Grid doesn't have, the cell keeps the result saved in the file, and the formula is saved back unchanged."
        ),
      ]),
    Topic(
      title: "Data", symbol: "line.3.horizontal.decrease.circle",
      paragraphs: [
        String(
          localized:
            "The Data menu sorts by one column or several, adds filter buttons to the header row, and holds Dropdown List, Data Validation, Text to Columns, Remove Duplicates and Goal Seek."
        ),
        String(
          localized:
            "The half-filled circle at the end of the format bar is Highlight: conditional formatting rules that color cells by their values, with color scales, data bars and icon sets. Insert › Table turns a block into a styled table."
        ),
      ]),
    Topic(
      title: "Charts", symbol: "chart.bar",
      paragraphs: [
        String(
          localized:
            "Select the data with its header row and choose Insert › Chart. Pick a type, the column of labels and the columns of values. Press and hold a chart to edit or delete it. Charts made here open on a Mac, and the other way round."
        )
      ]),
    Topic(
      title: "Files", symbol: "doc",
      paragraphs: [
        String(
          localized:
            "Spark Grid opens .xlsx, .csv, Numbers and .ods files, and saves .xlsx as you work. CSV, Numbers and .ods files open read-only; Share a Copy saves a workbook copy."
        ),
        String(
          localized:
            "The workbook's name at the top has Rename, Duplicate, Move To and Delete. The share button prints, makes a PDF of the sheet or the workbook, or sends a copy as .xlsx, .csv, .tsv, .ods or a web page."
        ),
        String(
          localized:
            "On the start screen, press and hold a recent file for Rename, Duplicate, Share and Delete. Deleted files go to Recently Deleted in the Files app."
        ),
      ]),
    Topic(
      title: "Settings", symbol: "gearshape",
      paragraphs: [
        String(
          localized:
            "The gear opens Settings: light or dark, an accent color, readable text on filled cells, names under the format bar's buttons, and the note about functions Spark Grid can't calculate."
        )
      ]),
  ]

  var body: some View {
    NavigationStack {
      List {
        ForEach(Self.topics) { topic in
          NavigationLink {
            ScrollView {
              VStack(alignment: .leading, spacing: 14) {
                ForEach(topic.paragraphs, id: \.self) {
                  Text($0).fixedSize(horizontal: false, vertical: true)
                }
              }
              .padding(24)
              .frame(maxWidth: 640, alignment: .leading)
            }
            .navigationTitle(topic.title)
          } label: {
            Label(topic.title, systemImage: topic.symbol)
          }
        }
        Section {
          NavigationLink {
            LaunchIntroView(screen: .welcome)
              .navigationBarTitleDisplayMode(.inline)
          } label: {
            Label("Welcome to Spark Grid", systemImage: "hand.wave")
          }
          Link("Support Page", destination: URL(string: "https://sparkgridapp.com/support/")!)
        }
      }
      .navigationTitle("Spark Grid Help")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
    }
  }
}
