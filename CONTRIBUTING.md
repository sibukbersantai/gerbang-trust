# Contributing to Gerbang Trust

Thanks for helping. Small, focused pull requests are the easiest to review.

## Run the tests

```bash
swift test                        # core and server, on macOS or Linux (Swift 6)
docker build -t gerbang-server .  # the server image
```

The iOS app needs a Mac with Xcode 16: `brew install xcodegen && cd App && xcodegen`, then run the `GerbangTrust` scheme.
The UI journeys (`App/UITests`) run in CI on every push and save a screenshot of each step.

## What a good change looks like

- **Rules go in `GerbangTrustCore`**, with a test. The app and the server should only collect inputs and act on decisions.
- **The wire protocol is shared.** If you change a type in `WireProtocol.swift`, update [docs/API.md](docs/API.md) in the same pull request.
- **Words people read follow [docs/COPY_GUIDE.md](docs/COPY_GUIDE.md):** short, plain, and say what to do next. Add the Japanese translation to `App/Sources/Localizable.xcstrings`, or say in the pull request that it needs one.
- **No new dependency** without a reason in the pull request. The server has three on purpose.
- **Security-sensitive changes** (signing, tokens, the session guard, the browser guard) need a test that shows the attack being refused.

## Pull requests

Describe what a person would see before and after, and how you tested it. CI must pass. By contributing you agree that your work is licensed under the Apache License 2.0.

## Conduct

Be kind and assume good intent. See [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
