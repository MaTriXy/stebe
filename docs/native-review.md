<!-- Written by AI on 2027.01.01 by model gpt-6.3-astra. -->

# Reviewing a native host

A Stebe view can live in an app whose navigation belongs to Swift. Open
**Coverage** to see which views have no enclosing Stebe screen, the events
they expose and what Stebe can say about the application. An empty screen
graph has unknown coverage. An app with declared screens keeps its usual
App Tree, component inspection and layout tools.

**Recordings** shows states reached in an actual run of the host. Open a
frame to step through the run. Turn on **Taps** to see which native controls
were used. Selecting a highlighted control follows the recorded transition.
A scroll or external change may have no control. Use **Compare** to put
frames from different runs side by side and step each independently.
**Copy link** preserves the selection. Select the image outside a control
to inspect the original pixels.

Recordings are observations. They can show that a person has to leave a
screen to make a decision, or that a title clips. They cannot establish
that every control works, every route has been visited or that a user will
find the same path. A host capture never raises compiler coverage.

## Capturing a run

Use an isolated example account or local data. Record the app as someone
would use it. If using Xcode, attach the original screenshots as PNGs
and one JSON attachment describing the run. Both belong to the same test
result. A recorder should get the label and bounds from the control before
acting, then capture the resulting state after the UI settles.

For a recording named `library`, name the metadata attachment
`review-library` and the images `review-library-001`, `review-library-002`,
and so on. Supply attachment names without extensions. Use a unique
recording name made of ASCII letters, digits, hyphens or underscores.

```json
{
  "journey": "library",
  "scenario": "borrowed",
  "frames": [
    {"id": "review-library-001", "title": "Loans", "action": "Launch"},
    {
      "id": "review-library-002", "title": "Book details",
      "action": "Open the book", "from": "review-library-001",
      "control": {"x": 0.04, "y": 0.2, "width": 0.92, "height": 0.09}
    }
  ]
}
```

The optional control rectangle is a fraction of the **source** screen,
measured from the upper left. Omit it if the bounds were not observed.
A frame without a predecessor starts a path. Unrelated attachments are
ignored. Xcode identifiers and raw test logs stay out of the bundle.

## Opening the board

Use the same revision and data for the graph and recordings. From the
checkout containing the canvas, with the Stebe CLI on PATH, run the
following commands. Substitute your project, result and output locations.

```sh
stebe build Views --library --out build
mkdir -p board
cp build/canvas_graph.json board/
xcrun xcresulttool export attachments --path Run.xcresult --output-path exported
swift tools/native-tests/import-review.swift --artifacts board exported
stebe serve Views --artifacts board --read-only
```

Include the matching renders and layout audit if the graph references them.
To compare runs, pass all the export directories in the same import.
Each import replaces the previous recording set. Reload the page after
importing. This is a snapshot of the run, so repeat the capture after
changing host code. Inspect the files before sharing. All files under the
served directory are readable by anyone who can reach the listener.
