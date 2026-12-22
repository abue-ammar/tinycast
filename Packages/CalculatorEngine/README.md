# CalculatorEngine

**Part of [Tinycast](../../README.md)** · [Local Swift package](Package.swift) · Swift 6.4 · macOS 26+

Tinycast’s [inline calculator](../../docs/features/calculator.md) uses CalculatorEngine for
arithmetic, unit and currency conversions, dates and time zones. The package uses Foundation
and has no third-party dependencies.

Each answer has separate display and clipboard text. For example, the launcher shows
`1,500 px` and copies `1500px` so you can paste it directly into a stylesheet.

| Query                   | Display     | Clipboard   |
| ----------------------- | ----------- | ----------- |
| `2^10`                  | `1,024`     | `1024`      |
| `5in * 300ppi`          | `1,500 px`  | `1500px`    |
| `5 feet 3 inches to cm` | `160.02 cm` | `160.02 cm` |
| `20% off 500`           | `400`       | `400`       |

## Evaluate a query

```swift
import CalculatorEngine
import Foundation

let result = CalcEngine.evaluate("5in * 300ppi", now: .now, calendar: .current)

if let result, case let .value(display, copyText) = result.payload {
    print(display)   // 1,500 px
    print(copyText)  // 1500px
}
```

[`CalcEngine.evaluate`](Sources/CalculatorEngine/CalcEngine.swift) runs as the user types.
A `nil` result leaves the launcher free to show ordinary search results. A recognized query
can also return `.error(message:)`, for example when someone tries to convert kilograms to seconds.
For a value, [`canChain`](Sources/CalculatorEngine/CalcResult.swift) tells the launcher whether
it can use the answer in the next calculation.

## Dates, currencies and number formats

The caller supplies the current instant and calendar, so tests can fix the time and time zone.
Pass available fiat and crypto snapshots in `CurrencyRates`. The result’s `rateFeeds` says which
feeds the calculation needs, even if the snapshots are missing. The engine makes no network requests.

Pass a `CalcNumberFormat` to read regional separators. Keep the original result for history
and call `format.localized(result)` when presenting it. This lets a change in number format
apply to earlier calculations too.

## Run the tests

The [calculator tests](Tests/CalculatorEngineTests) run with the rest of Tinycast.
Choose **Run All Tests** in VS Code or run this command from the repository root.

```sh
swift test
```
