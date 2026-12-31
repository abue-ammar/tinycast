# Launcher widgets

## Invariants

- Widgets occupy one row when the query is empty. Compact mode can show the same row under Search.
  An empty or hidden layout consumes no space and restores the compact shortcut buttons.
- The row has one selection index. Its selected card is identified by kind. The normal landing
  target is the first result after the row, including a due Join Meeting. If widgets are the only
  content, they take selection.
- `AppCore` owns `WidgetCoordinator`. The visible row drives work with SwiftUI tasks. The gallery
  uses fixed examples and can run in the Settings process without the launcher or live providers.
  The eleven built-in cards work with Extensions disabled. To test a local extension's widget,
  open the gallery in the Debug build of Tinycast.
- A card cannot enable its source. Calendar, Notes and AI keep their own switches and access
  checks. A disabled card offers setup. Hiding note and chat titles also hides the named items in
  Actions. No message body appears on a card.
- External data belongs to its source. Validate the place, folder, account, meeting occurrence or
  player before applying a result or dispatching an action. A menu keeps its original actions
  while live content refreshes and closes when its source or layout changes.

## Arrange a row

Run **Manage Widgets** or open **Settings → Widgets**. Add up to four different cards. Adding and
removing distribute the width equally. Moving and replacing carry the slot width. At four cards,
**Replace** asks which slot to reuse. **Undo** restores the previous arrangement in the pane.
Turning off **Show Widgets** preserves the layout.

**Show Widgets in Compact Mode** defaults to off. In Expanded mode, the switch is disabled
and keeps its saved value. The hint opens **General** and highlights **Window mode**.
With the switch on and at least one visible card, the compact launcher opens with Search and
the widget row. Search keeps keyboard focus. The shortcut buttons return in their saved order
when the switch is off or no cards are visible.

Widths use twelve tracks. Valid arrangements, including permutations, are `12`, `6+6`, `4+8`,
`3+9`, `4+4+4`, `3+3+6` and `3+3+3+3`. The launcher uses a 64 pt row at standard interface size.
The layout, title privacy and clock zones travel together in preferences, backups, window-mode
sync and [settings.json](settings-file.md#layout). Choose the weather city and flight number
separately on each Mac.

Empty cards show a status above a prompt, with the widget’s icon in the top-right corner.
Loading messages omit the icon. Idle Now Playing shows a play symbol on the left and opens
Music on Return. Hiding titles keeps the count on Notes and AI Chat Sessions.

## Keyboard and pointer

| Input                                  | Behavior                                                                                                                                                 |
| -------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| ↑ from compact Search                  | Select the first card. The shortcut bar expands to reveal it. An already visible row stays in place.                                                     |
| ↓ from Compact                         | Expand onto the ordinary result or run the selected compact shortcut.                                                                                    |
| Fresh ↑ from the first ordinary result | Select the widgets. Holding ↑ stops at the first ordinary result.                                                                                        |
| ← and → on a widget                    | Select adjacent cards and stop at the ends.                                                                                                              |
| ↓ on a widget                          | Select the first ordinary result.                                                                                                                        |
| Return and ⌘K                          | Run the selected card’s primary action or search its actions. Right-click selects a card and opens its actions.                                          |
| ⇧⌘↑ and ⇧⌘↓                            | Move through the selected card’s pages. Hover over the dots and click the upper or lower arrow to go back or forward. Scrolling moves the launcher list. |
| ⌘+ or ⌘= and ⌘−                        | Change width when the selected card has a larger or smaller size available.                                                                              |
| ⌘1 through ⌘0                          | Launch the existing favorite in that position.                                                                                                           |
| Typing or pasting                      | Keep input in Search. The first character, including a space, removes the widget row.                                                                    |

Marked text, the Actions search field and inline arguments keep their existing input handling.
Remove a widget explicitly in Settings or Actions. Delete chords never remove a widget.

## Sources and lifetimes

| Card             | Data and action                                                                                                                                                                                                                                          |
| ---------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Weather          | Type a city in Settings and click a suggestion or use ↑, ↓ and Return. Change City keeps the saved location until you choose a replacement. The city’s hourly forecast uses regional temperature units and the city’s clock. Return advances or retries. |
| Flight Tracker   | Enter one flight number. The card follows the nearest flight. Return opens the [flight details](#flight-tracker).                                                                                                                                        |
| Agenda           | The existing calendar agenda omits the occurrence already shown by Join Meeting. Open an event directly, or open My Schedule from a wider card.                                                                                                          |
| World Clocks     | Configure up to twelve named time zones. Times use the calculator’s clock format. Click a city to copy its time. The footer identifies the city Return copies.                                                                                           |
| Notes            | Open a recent note or Search Notes. The card shows any loaded summaries while it lists Markdown files off the main actor. It refreshes on each appearance and every 30 seconds while visible, without creating a folder or changing the editor.          |
| AI Usage         | The [plan monitor](ai.md#plan-usage-in-the-menu-bar) supplies Claude and ChatGPT windows. Up to four readings use gauges. Larger sets use rows. Hover for reset times and refresh status. Return refreshes without enabling an icon or alerts.           |
| AI Chat Sessions | Open a recent chat or the history list. A speech bubble with dots indicates an active reply.                                                                                                                                                             |
| Now Playing      | Follow the current macOS media session, including browser players. Wider cards show progress and supported transport actions. Return toggles playback or opens the source if it offers no toggle.                                                        |
| Network          | Download above and upload below a common baseline, in bytes per second. Match 64-bit counters by interface on `en*` links. Virtual tunnels are excluded to avoid double counting.                                                                        |
| Memory Usage     | Estimate used physical memory from internal pages less purgeable pages, plus wired and compressed pages. Scale by physical memory.                                                                                                                       |
| CPU Usage        | Compare host ticks across all cores. User time includes nice ticks. The range is always 0–100%.                                                                                                                                                          |

Now Playing checks the local session about every three seconds while visible. After a command
it checks again briefly if the player still reports the previous state. The bundled
`NowPlaying.js` runs with macOS JavaScript for Automation. It reads MediaRemote, a private system
framework whose availability can change with macOS. Tinycast publishes the track and its small
cover together. If the player supplies an artwork identifier before the first cover arrives,
the card shows the source icon and retries once on the next poll.
Play and pause reuse the same cover. If the artwork changes on the same recording, its current
cover stays visible until the replacement arrives.

Closing the palette stops polling and keeps one track with its cover in memory. Reopening shows
that pair while checking the current session. Hiding widgets, removing Now Playing or receiving
an idle session clears it. No browser tabs are inspected. No track data goes to an external
service or a disk cache.

System transport actions use the same media keys as [System Actions](launcher.md#system-actions) after
checking the player, item, playback state and supported commands again. If the system has no
readable session, Tinycast checks running Music and Spotify through Apple events. Only **Connect**
requests Automation access. With existing app control access, Music’s mini player can also supply
a Store preview that has no scriptable track. Preview actions target its own controls.

The visible graphs share a sampling task. It reads the requested counters off the main actor, takes
a second sample after 350 ms and then samples about once per second. A history holds at most 61
samples over 60 seconds. New baselines, missing counters and long gaps break the path. Graphs open
Activity Monitor. Switching screens, typing, hiding the launcher, scrolling the row out of view or
sleeping stops widget work. Returning starts a fresh measurement.

Weather uses Apple Maps for city suggestions and resolves the location you choose. It sends the
chosen coordinates rounded to three decimals to
[MET Norway Locationforecast](https://api.met.no/weatherapi/locationforecast/2.0/documentation).
The service also sees the requesting IP address. The widget formats and rounds the data under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The bundled [notices](../../NOTICE.md#weather-data)
include the source and license. The private ephemeral session disables
the URL cache. A single per-channel cache file holds the last forecast. Successful responses wait
at least three hours and respect the server expiry. Revalidation uses the last modification time.
A failed request retries after five minutes or on demand. Readings expire after six hours.

### Extension lists

[Load Hello](../development.md#developer-mode-for-extensions), then add **Browse Sample Tasks**
under **Settings → Widgets** in the Debug build. The gallery reads each installed command’s title
and shows sample text without launching the extension. The launcher displays up to three rows
per column and four pages. Hover for the update time. Click the card or press Return to open it.
Use ⌘K for **Refresh** or **Retry**. Sign in and grant access from the command.

A view command declares one optional list. The extension ID and command name identify the card
across moves, changes to the display title and relaunches. Each refresh runs once with background
permissions and a 30-second limit. The host validates at most twelve rows of plain text.
A row carries no action or launch arguments. The foreground command fetches its live targets
and handles any confirmation.

Only visible cards refresh. The host cancels pending work when a card leaves the screen and keeps
the latest result in memory between visits. A failed refresh clears the rows. Changing accounts
or preferences, hiding or removing the card, disabling Extensions and uninstalling the package
discard the display. Missing commands take no space. Disabling Extensions preserves placement.
Uninstalling an extension removes its cards.

### Flight Tracker

In **Settings → Widgets**, enter a number such as `BA282`. Spaces and case are normalized on
save. An invalid edit leaves the saved number intact. Clear the field to stop tracking.
The widget sends only the configured number to `https://tinycast.dev/api/v1/flights/{designator}`.
The opt-in settings file includes the number. Backups and iCloud Sync exclude it.

Narrow cards prioritize the route and status. At eight tracks or wider, departure and arrival
sit at opposite ends of the card. Times follow each airport’s clock, with UTC marked when the
airport time zone is missing. Revised times take precedence. The progress bar estimates elapsed
time. When both airport coordinates are available, the details page uses Apple Maps and marks
an estimated aircraft position if the feed has none. Return copies the flight code, ⇧⌘C copies
the arrival time with date and time zone, and ⌘R refreshes the lookup.

The visible card updates every 30 seconds. The details page checks on open and every minute
while airborne. Both use the same in-memory cache of up to 128 flight numbers. A match lasts
five minutes and a confirmed miss lasts 24 hours. Refresh bypasses the local cache. Errors
are never cached as misses. HTTP 429 pauses new requests across numbers for `Retry-After`.
The private ephemeral session has no URL cache. Search text never triggers a flight lookup.

## Verification

`ExtensionWidgetTests` and `ExtensionSessionTests` cover widget lifetimes, malformed frames,
late results and the packed Hello list. `WidgetTests` covers ordering, layout validation,
settings, selection, counters, forecast parsing,
system media metadata, transport capabilities, progress and usage lifetime. `FlightTests` covers
flight numbers, lookup responses, timing, route geometry, cache expiry and cancellation. `FormInputTests`
checks that the nonactivating panels opt into AppKit help tags. For the signed app sweep, use
scratch content.

1. Try Weather, Agenda and World Clocks at 25/50/25. Move from the first result to the row, type,
   clear, and let a meeting enter its join window while a favorite is selected. Confirm Return
   still targets the favorite. Let another meeting become due while the expanded launcher is
   closed. After Pop to Root, reopening should select Join Meeting. Repeat with a file in slot
   one and verify ⌃X on a card leaves it untouched. Check marked text and inline arguments.
2. Try Notes, AI Usage, AI Chat Sessions and Now Playing. Toggle title privacy, change folders,
   disconnect a provider and close a player while its menu is open. Exercise denied and granted
   Automation access, progress, pause and track changes. Switch from Music to a browser and back.
   Check a wide video thumbnail, a live stream, playback at a higher speed and a Store preview.
   Reopen the launcher on the same track and toggle playback. The cover should stay visible
   throughout. Switch to a different track and check that its title and cover change together.
   Hover the transport control and inspect the rendered **Pause** tag, including the final “e”.
   Click, move away and return to check **Play**. Repeat using Return. Inspect the tag itself
   because the accessibility label can be correct even when displayed text is clipped.
3. Try all three graphs. Compare rates and memory with Activity Monitor over the same interval.
   Verify idle work stops while hidden, including after sleep. Check the gap on resuming.
4. Check the row and gallery in Light and Dark at all interface sizes. At 25% width, check
   that the status clears the corner icon and hover to read the full text. Replace a fourth card,
   undo, hide and restore the row, then relaunch. Hover over the first and last cards near a
   display edge. Check that labels stay on screen, including long track names and multi-line
   details. Move between controls and dismiss the launcher. Check for lingering tags and repeat
   with Extensions disabled.
5. Add Flight Tracker, click **Add a Flight** and enter `ba 282`. Check the 25% and 100%
   layouts. Open details, check the map and airport times, refresh, and use Escape to go
   back. Change the flight while a lookup is pending, then clear it and confirm setup returns.
