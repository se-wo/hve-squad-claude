# Notice

This repository is an unofficial, community conversion of
[HVE Squad](https://github.com/microsoft/hve-squad) for Claude Code. It is not
published, endorsed or supported by Microsoft or by Anthropic. Report problems
with the port here, not upstream.

## What is licensed how

| Path | Origin | Licence |
|---|---|---|
| `Build-ClaudePlugin.ps1`, `adapter/`, `tests/`, repository files | this project | MIT, see `LICENSE` |
| `dist/plugins/hve-squad/` | generated; upstream content from microsoft/hve-squad and microsoft/hve-core, converted as listed in its `PORT-NOTICE.md` | mostly MIT, Copyright (c) Microsoft Corporation; some skills under other licences, see below |

The generated plugin keeps every upstream licence and notice file unchanged
(`LICENSE.TXT`, `NOTICE`, `third-party/`). Its `plugin.json` declares the SPDX
expression `MIT AND Apache-2.0 AND CC-BY-4.0 AND CC-BY-SA-3.0 AND CC-BY-SA-4.0 AND OGL-UK-3.0`.

Some HVE Core skills are not MIT: they draw on third-party publications (for
example by OWASP and NIST) under CC BY 4.0, CC BY-SA 3.0/4.0, Apache 2.0 or the
Open Government Licence v3.0. Each declares its licence in its `SKILL.md` and carries
its own attribution. The converter copies these skills **unchanged**, so this
port makes no adaptation of them; `PORT-NOTICE.md` in the plugin lists each one.

Version 0.23.1-claude.1 already shipped `code-review` (MIT AND CC-BY-4.0) but
declared plain MIT; 0.23.1-claude.2 corrects the declaration.

## Trademarks

Microsoft, GitHub Copilot and HVE are trademarks of Microsoft Corporation;
Claude and Claude Code are trademarks of Anthropic. They are used here only to
describe what this project converts and what it runs on.
