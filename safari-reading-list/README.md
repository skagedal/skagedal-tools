# safari-reading-list

Lists and removes the items in Safari's Reading List from the terminal.

```sh
safari-reading-list                  # added<TAB>url<TAB>title, newest first
safari-reading-list list --json      # every field, the preview text included
safari-reading-list remove URL...    # Safari must be quit first
safari-reading-list remove --dry-run URL...
safari-reading-list authorize        # open the Full Disk Access settings
```

Dates are ISO 8601 in local time. `remove` takes URLs exactly as `list`
prints them, and changes nothing unless every one of them is in the list.
It prints what it removed.

## Why this needs an app

Safari keeps the Reading List in `~/Library/Safari/Bookmarks.plist`, and
only a process with Full Disk Access may read it. Rather than granting
that to the terminal, `install` wraps the binary in
`safari-reading-list.app`, as for [wifi-info](../wifi-info/), and the
grant goes to the app alone.

Full Disk Access is checked against the *responsible* process, which
from a terminal is the terminal. So the binary, run directly, relaunches
itself through `open`, where the app is responsible for itself, and
relays its output and exit status. That costs about 0.2 s.

macOS never asks for Full Disk Access. `safari-reading-list authorize`
opens the settings pane and shows the app in Finder; add it there, by
dragging it into the list or with +. Like any ad-hoc signed app, the grant
belongs to the exact binary, so a rebuild needs it granted again;
`install` leaves an unchanged build alone.

`--path FILE` reads another bookmarks file directly, without the app,
which is how the tests and a backup can be read.

## Removing

Safari holds the bookmarks in memory and writes them back when it changes
anything, so `remove` refuses while Safari is running. Before it writes,
it copies the file to
`~/.local/state/skagedal-tools/safari-reading-list/backups/`, then writes
the new file beside the old one and swaps it in. Everything in the file
other than the removed entries is kept as it was.

What Safari's iCloud sync makes of an entry removed this way is not
established: whether the removal reaches other devices, or the entry comes
back from iCloud. Try it on one entry and look on the phone before relying
on it.
