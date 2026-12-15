# Notice

This repository is an unofficial, community conversion of
[HVE Squad](https://github.com/microsoft/hve-squad) for Claude Code. It is not
published, endorsed or supported by Microsoft or by Anthropic. Report problems
with the port here, not upstream.

## What is licensed how

| Path | Origin | Licence |
|---|---|---|
| `Build-ClaudePlugin.ps1`, `adapter/`, `tests/`, repository files | this project | MIT, see `LICENSE` |
| `dist/plugins/hve-squad/` | generated; mostly upstream content from microsoft/hve-squad and microsoft/hve-core, converted and patched as listed in its `PORT-NOTICE.md` | MIT, Copyright (c) Microsoft Corporation; see `dist/plugins/hve-squad/LICENSE.TXT`, `NOTICE` and `third-party/` |

The generated plugin keeps every upstream licence and notice file unchanged.
The upstream NOTICE also mentions HVE Core skills under CC BY-SA 4.0; none of
them is included in this port.

## Trademarks

Microsoft, GitHub Copilot and HVE are trademarks of Microsoft Corporation;
Claude and Claude Code are trademarks of Anthropic. They are used here only to
describe what this project converts and what it runs on.
