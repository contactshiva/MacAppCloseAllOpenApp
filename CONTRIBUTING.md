# Contributing to CloseAll

Thank you for your interest in contributing to **CloseAll**! We welcome bug reports, feature suggestions, and code contributions to make macOS application management faster and safer.

---

## 🛠️ Development Setup

CloseAll is built with pure **Swift 6** and **SwiftUI** with zero external dependencies:

```bash
# Clone repository
git clone https://github.com/contactshiva/MacAppCloseAllOpenApp.git
cd MacAppCloseAllOpenApp

# Build native binary
./scripts/build.sh

# Run locally
./build/CloseAll.app/Contents/MacOS/CloseAll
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

We welcome ideas for improving CloseAll!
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
