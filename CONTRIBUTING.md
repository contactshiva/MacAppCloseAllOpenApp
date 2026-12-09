# Contributing to Mac Assistant

Thank you for your interest in contributing to **Mac Assistant** (formerly CloseAll)! We welcome bug reports, feature suggestions, and code contributions that help keep Macs fast, tidy and safe.

---

## 🛠️ Development Setup

Mac Assistant is a Swift package built with **Swift** and **SwiftUI** with zero external dependencies:

```bash
# Clone repository
git clone https://github.com/contactshiva/MacAppCloseAllOpenApp.git
cd MacAppCloseAllOpenApp

# Run the unit tests
swift test

# Build the app bundle
./scripts/build.sh

# Run locally (opens the main window)
open "Mac Assistant.app"
```

---

## 📋 Reporting Bugs

Before creating an issue, please check existing issues to avoid duplicates.
When submitting a bug report, include:
1. Your macOS version (e.g. macOS Sonoma 14.5, Sequoia 15.0).
2. Mac model (Apple Silicon M1/M2/M3/M4 or Intel).
3. The specific application(s) that exhibited the problem.
4. Steps to reproduce and expected vs actual behavior.

---

## 💡 Suggesting Features

We welcome ideas for improving Mac Assistant! Any new cleanup category must delete only through `PathGuard` / `TrashService` and needs unit tests.
Please provide:
- A clear description of the problem the feature solves.
- Any suggested keyboard shortcuts or UI considerations.
- Why this would benefit the broader macOS user community.

---

## 🔀 Pull Request Guidelines

1. Fork the repository and create your branch from `main`:
   ```bash
   git checkout -b feature/my-feature
   ```
2. Keep code formatted and idiomatic Swift.
3. Ensure `./scripts/build.sh` and `./scripts/package.sh` complete without warnings or errors.
4. Open a Pull Request against `main` with a clear description of your changes.
