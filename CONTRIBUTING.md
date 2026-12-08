# Contributing to Night Reader

Thanks for helping make PDFs easier on the eyes! 🌙

## Getting started

1. Fork the repository and clone your fork.
2. Install the Xcode Command Line Tools if you haven't already: `xcode-select --install`
3. Build and run with `./build.sh`

You can also open the `Sources` folder in Xcode or any editor with Swift support.

## Making changes

- Create a branch from `main`, for example `feature/outline-sidebar` or `fix/search-crash`.
- Keep pull requests focused. One feature or fix per PR is easiest to review.
- Follow the existing style: SwiftUI views and small, well-named types, with a brief comment where the *why* isn't obvious.
- If you change behaviour users will notice, add a line under **Unreleased** in [CHANGELOG.md](CHANGELOG.md).
- Before opening a PR, check that `./build.sh --universal` succeeds and test the app with a few real PDFs, including one with images and one that's password-protected.

## Reporting bugs and requesting features

Use the [issue templates](https://github.com/sachinth19/NightReader/issues/new/choose). For rendering problems, please include your macOS version, the reading mode, and if possible a screenshot or a sample PDF.

## Releasing (maintainers)

1. Update `CHANGELOG.md` and the version in `Resources/Info.plist`.
2. Commit and push to `main`, then wait for the **Build** check to go green.
3. Create a GitHub Release with a tag like `v1.2.0`. CI builds the universal app, stamps the version from the tag, and attaches `NightReader.zip`.
