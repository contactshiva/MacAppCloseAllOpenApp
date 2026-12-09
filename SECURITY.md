# Security Policy

## Supported Versions

Only the latest release of Mac Assistant (formerly CloseAll) receives active security updates and patches.

| Version | Supported          |
| ------- | ------------------ |
| 1.0.x   | :white_check_mark: |
| < 1.0.0 | :x:                |

---

## Reporting a Vulnerability

Mac Assistant quits user-space applications and cleans up files. Every delete goes through an allow-list (`PathGuard`) that refuses system locations, files are moved to the Trash by default, and every change is logged to `~/Library/Logs/MacAssistant/operations.log`. The app makes no network requests.

If you discover a security vulnerability (such as unintended process termination, deleting files outside the allowed cleanup locations, or privilege escalation issues):

1. Please **do not** open a public issue.
2. Email details of the vulnerability privately to: **contactshiva@users.noreply.github.com** or open a private GitHub security advisory.
3. Include steps to reproduce, affected macOS versions, and potential impact.

You will receive an initial response within 48 hours, followed by updates as a patch is prepared and released.
