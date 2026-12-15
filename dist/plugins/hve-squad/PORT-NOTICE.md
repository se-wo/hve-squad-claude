# Unofficial port

This plugin is an unofficial, automated conversion of HVE Squad 0.23.1
(https://github.com/microsoft/hve-squad, MIT) and its pinned HVE Core content
(https://github.com/microsoft/hve-core, MIT) for Claude Code. It is not published,
endorsed or supported by Microsoft. Upstream licences and notices are kept in
LICENSE.TXT, NOTICE and third-party/. NOTICE also describes HVE Core skills derived
from OWASP publications (CC BY-SA 4.0); none of those skills is part of this port,
which ships only MIT-licensed content.

Changes made by the conversion: agent frontmatter rewritten for Claude Code
(kebab-case names, model aliases, tool names) with the original values kept in
squad-name and squad-model; a "Claude Code Host Adapter" section appended to each
agent; SquadCoordinator.psm1, Write-SquadHandoff.ps1 and Resolve-SquadModelRoute.ps1
read squad-name/squad-model; three hook scripts are
wrapped by hooks/claude-adapter.sh; bin/squad-ps added. Only the default-profile
cast is included.

Built from microsoft/hve-squad v0.23.1 (commit e42d4800cffea68d8c8dde365dbe8557fbc15b97)
and microsoft/hve-core commit 35cda9b22393efe80333de26155ae32bba919536.