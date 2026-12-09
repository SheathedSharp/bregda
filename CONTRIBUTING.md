# Contributing to Bregda

Contributions, bug reports, and support for additional browsers are welcome.

## Development setup

Bregda builds with Swift 6 Command Line Tools on macOS 15 or newer. Xcode is not required.

```bash
# Run the Swift Testing suite
./Scripts/test.sh

# Build a debug or release bundle at dist/Bregda.app
./Scripts/build-app.sh --debug
./Scripts/build-app.sh

# Preview the HUD directly without changing your default browser
dist/Bregda.app/Contents/MacOS/Bregda \
  --url "https://github.com/SheathedSharp/bregda" \
  --demo-profiles
```

## Architecture boundaries

- `Sources/BregdaCore/` holds pure domain logic: browser discovery, Chromium `Local State` parsing, launch strategy planning, URL display formatting, preferences, and the keyboard state machine (`PickerReducer`). Keep AppKit windowing out of `BregdaCore` so every rule stays unit-testable.
- `Sources/BregdaApp/` holds the AppKit floating `NSPanel`, native `NSGlassEffectView` host, IME-safe keycode translator, SwiftUI picker UI, and preferences window.
- `Tests/BregdaCoreTests/` uses Swift Testing (`import Testing`). Add tests for any change to discovery, profile parsing, launch planning, or keyboard transitions.

## Pull requests

Keep pull requests focused on one change and confirm `./Scripts/test.sh` and `./Scripts/build-app.sh` both pass before opening a PR.
