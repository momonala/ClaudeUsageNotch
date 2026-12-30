# Security Policy

## Reporting a Vulnerability

If you believe you've found a security issue in ClaudeUsageNotch, please **do not**
open a public issue. Instead, email the maintainers (see GitHub profile) with:

- Reproduction steps
- Affected version(s)
- Suggested mitigation, if known

We'll acknowledge within 72 hours and aim to ship a patched release within 14 days
for anything that risks exposing user credentials or data.

## Threat Model

ClaudeUsageNotch is a macOS app that reads Claude Code's own OAuth token, from
`~/.claude/.credentials.json` or the Keychain, and never stores or refreshes it. It
calls `api.anthropic.com` and `status.anthropic.com` over HTTPS and accepts no inbound
traffic. When a sync server address is set, it also sends that server token counts,
model names, working directories, git branches and quota percentages, never prompts or
responses, along with an optional Cloudflare Access token kept in the Keychain.

The primary risks we care about:

1. **Credential leakage**: tokens must never be written to UserDefaults,
   stdout/stderr, log files, or pasteboard history.
2. **Schema injection**: untrusted JSON from a provider must be parsed safely
   and never `eval`'d.
3. **Update channel hijack**: any future auto-update channel must be HTTPS-only
   and signed.

## Supported Versions

Only the latest minor release receives security fixes.
