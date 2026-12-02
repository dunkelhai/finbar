import Foundation
import FinbarCore

let usage = """
Finbar \(FinbarInfo.version) — an animated mascot for the MacBook Pro Touch Bar.

Usage: finbar [command] [options]

Run `finbar help` for the full list of commands.
"""

let args = Array(CommandLine.arguments.dropFirst())
if args.first == "version" || args.first == "--version" {
    print(FinbarInfo.version)
} else {
    print(usage)
}
