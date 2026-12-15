---
name: hve-rules
description: HVE Core rules that GitHub Copilot applies automatically by file path, such as Markdown and writing style, Python, C#, Rust, Bicep, Terraform and the .copilot-tracking artifact formats. A hook names the matching rules when a file is read or changed; use this skill to look rules up ahead of time.
license: MIT
---

# HVE Core rules

GitHub Copilot loads these rules on its own when a file that matches a rule's
`applyTo` glob is being read or written. In this port the `hve-rules-gate`
hook does the same job: the first time you read or change a matching file, it
names the rules to read, and it turns away changes until you have read them
(at most three times per rule and agent). Use this table to look rules up ahead of time. "on request" rules apply
when a task or another rule names them. The rule files are in `${CLAUDE_SKILL_DIR}/rules/`.

| Rule | Applies to | Purpose |
|---|---|---|
| [accessibility-identity](rules/accessibility-identity.md) | `**/.copilot-tracking/accessibility/**` | Identity and orchestration instructions for the Accessibility Planner agent. Contains six-phase workflow, state.json schema reference, session recovery, and question cadence. |
| [accessibility-license-posture](rules/accessibility-license-posture.md) | `**/skills/accessibility/**`, `**/.copilot-tracking/accessibility/**` | Accessibility-specific overlay mapping accessibility standards onto the repository licensing posture |
| [adr-byo-template](rules/adr-byo-template.md) | `**/.copilot-tracking/adr-plans/**`, `**/docs/planning/adrs/**/.adr-config.yml`, `**/docs/planning/adrs/**` | BYO ADR template contract: 2-layer config resolution, .adr-config.yml schema, template frontmatter contract, and adopt-template lifecycle for the ADR Creator |
| [adr-handoff](rules/adr-handoff.md) | `**/.copilot-tracking/adr-plans/**`, `**/docs/planning/adrs/**` | ADR Creator Govern-phase handoff protocol: compact summary template, peer-agent routing heuristics, and dual-format (ADO + GitHub) work item templates |
| [adr-standards](rules/adr-standards.md) | `**/.copilot-tracking/adr-plans/**`, `**/docs/planning/adrs/**` | Embedded ADR standards: MADR v4.0.0 template (CC0), Y-Statement formula, status taxonomy, naming rules, ASR trigger schema, and Microsoft-attributed paraphrases for ADR Creator sessions |
| [backlog-guardrails](rules/backlog-guardrails.md) | `**/.copilot-tracking/workitems/**`, `**/.copilot-tracking/github-issues/**`, `**/.copilot-tracking/jira-issues/**` | Require the backlog-management destination, authorization, sanitization, and review controls before a tracker-bound mutation from a backlog tracking root |
| [bash](rules/bash.md) | `**/*.sh` | Bash script authoring conventions |
| [bicep](rules/bicep.md) | `**/*.bicep`, `**/*.bicepparam`, `**/bicep/**` | Bicep infrastructure-as-code authoring conventions |
| [coaching-patterns](rules/coaching-patterns.md) | `**/.copilot-tracking/rai-plans/**`, `**/.copilot-tracking/security-plans/**`, `**/.copilot-tracking/sssc-plans/**`, `**/.copilot-tracking/privacy-plans/**` | Shared exploration-first coaching patterns for planning agents (RAI, security, SSSC, Privacy) adapted from Design Thinking research methods |
| [code-review-telemetry](rules/code-review-telemetry.md) | `**/.copilot-tracking/reviews/code-reviews/**` | Check telemetry evidence in code-review reports |
| [content-policy-citation](rules/content-policy-citation.md) | `**/*.agent.md`, `**/*.prompt.md`, `**/*.instructions.md`, `**/SKILL.md`, `**/.github/workflows/*.md`, `**/.github/workflows/**/*.md`, `**/.github/hooks/**` | Content-policy and terms-of-service guardrails for public output and eval stimuli |
| [copilot-tracking](rules/copilot-tracking.md) | `.copilot-tracking/research/**`, `.copilot-tracking/plans/**`, `.copilot-tracking/changes/**`, `.copilot-tracking/reviews/**`, `.copilot-tracking/rpi-sessions/**`, `.copilot-tracking/challenges/**`, `.copilot-tracking/prompts/**`, `.copilot-tracking/walkthroughs/**`, `.copilot-tracking/hve-builder/**`, `.copilot-tracking/proposal-responses/**` | Shared .copilot-tracking conventions for RPI, HVE Builder, proposal response, and compatibility workflow evidence |
| [copilot-tracking-location](rules/copilot-tracking-location.md) | `**/.copilot-tracking/**` | Where .copilot-tracking/ lives (codebase root, not a host session folder) and how to find its gitignored files. Use when creating, finding, listing, or reading tracking files or storing intermediate files. |
| [csharp](rules/csharp.md) | `**/*.cs` | C# (CSharp) code authoring conventions |
| [csharp-tests](rules/csharp-tests.md) | `**/*.cs` | C# (CSharp) test code authoring conventions |
| [dt-coach-telemetry](rules/dt-coach-telemetry.md) | `**/.copilot-tracking/dt/**` | Applies Design Thinking telemetry expectations to DT session artifacts |
| [experiment-designer](rules/experiment-designer.md) | `**/.copilot-tracking/mve/**` | MVE tracking-artifact conventions for session directories, artifact names, and file hygiene; routes MVE methodology to the experiment-design skill |
| [github-backlog-grooming](rules/github-backlog-grooming.md) | `**/.copilot-tracking/github-issues/backlog/**` | Reusable GitHub backlog grooming policy for evidence-backed assessment, advisory dispositions, and approved writeback |
| [hve-builder](rules/hve-builder.md) | `**/*.prompt.md`, `**/*.agent.md`, `**/*.instructions.md`, `**/SKILL.md` | Core authoring conventions for prompts, agents, subagents, instructions, and skills |
| [identity](rules/identity.md) | `**/.copilot-tracking/security-plans/**` | Security Planner identity, six-phase orchestration, state management, and session recovery protocols |
| [implementation-telemetry](rules/implementation-telemetry.md) | `**/.copilot-tracking/changes/**` | Check new telemetry emitters before completing an implementation step |
| [licensing-posture](rules/licensing-posture.md) | `**/skills/**`, `**/.copilot-tracking/**` | Repository posture for licensing, reproduction, and attribution of third-party standards in skills and tracking artifacts |
| [markdown](rules/markdown.md) | `**/*.md` | Markdown authoring conventions for all .md files |
| [pester](rules/pester.md) | `**/*.Tests.ps1` | Instructions for Pester testing conventions |
| [planning-telemetry](rules/planning-telemetry.md) | `**/.copilot-tracking/adr-plans/**`, `**/docs/planning/adrs/**`, `**/.copilot-tracking/prd-sessions/**` | Telemetry choices in architecture decisions and acceptance criteria in product requirements |
| [powershell](rules/powershell.md) | `**/*.ps1`, `**/*.psm1`, `**/*.psd1` | PowerShell scripting conventions |
| [privacy-telemetry](rules/privacy-telemetry.md) | `**/.copilot-tracking/privacy-plans/**`, `**/.copilot-tracking/privacy-reviews/**` | Auditable processing and consent signals in privacy plans and reviews |
| [python-script](rules/python-script.md) | `**/*.py` | Python scripting conventions |
| [python-tests](rules/python-tests.md) | `**/*.py` | Python test code authoring conventions |
| [rai-license-posture](rules/rai-license-posture.md) | `**/skills/rai**/**`, `**/skills/project-planning/rai-planner/**`, `**/.copilot-tracking/rai-plans/**`, `**/.copilot-tracking/rai-reviews/**` | RAI-specific overlay mapping RAI standards onto the repository licensing posture |
| [rai-telemetry](rules/rai-telemetry.md) | `**/.copilot-tracking/rai-plans/**` | Model-output telemetry evidence in RAI impact assessments |
| [rust](rules/rust.md) | `**/*.rs` | Rust code authoring conventions |
| [rust-tests](rules/rust-tests.md) | `**/*.rs` | Rust test code authoring conventions |
| [security-telemetry](rules/security-telemetry.md) | `**/.copilot-tracking/security-plans/**`, `**/.copilot-tracking/sssc-plans/**`, `**/.copilot-tracking/sssc-reviews/**` | Telemetry evidence for security plans, supply-chain plans, and supply-chain reviews |
| [sssc-planner](rules/sssc-planner.md) | `**/.copilot-tracking/sssc-plans/**` | SSSC Planner identity, six-phase orchestration, state schema, session recovery, and Phase 2-6 assessment protocols |
| [standards-mapping](rules/standards-mapping.md) | `**/.copilot-tracking/security-plans/**` | OWASP and NIST security standards references and evidence requirements for CIS, WAF, CAF, and other current mappings |
| [telemetry-overlay](rules/telemetry-overlay.md) | `**/.copilot-tracking/sssc-plans/**`, `**/.copilot-tracking/sssc-reviews/**`, `**/.copilot-tracking/rai-plans/**`, `**/.copilot-tracking/security-plans/**`, `**/.copilot-tracking/adr-plans/**`, `**/docs/planning/adrs/**`, `**/.copilot-tracking/prd-sessions/**`, `**/.copilot-tracking/accessibility/**`, `**/.copilot-tracking/privacy-plans/**`, `**/.copilot-tracking/privacy-reviews/**`, `**/.copilot-tracking/reviews/code-reviews/**`, `**/.copilot-tracking/changes/**` | Shared telemetry overlay applying telemetry-foundations vocabulary across planner, ADR, PRD, accessibility, code-review, and implementation artifacts |
| [terraform](rules/terraform.md) | `**/*.tf`, `**/*.tfvars`, `**/terraform/**` | Terraform infrastructure-as-code authoring conventions |
| [typescript-doc-comments](rules/typescript-doc-comments.md) | `**/*.ts`, `**/*.tsx`, `**/*.mts`, `**/*.cts` | Contract-focused TSDoc conventions for TypeScript. Use when adding or changing reusable functions, classes, types, components, hooks, props, callbacks, or test helpers |
| [uv-projects](rules/uv-projects.md) | `**/*.py`, `**/*.ipynb` | Create and manage Python virtual environments using uv commands |
| [vex-standards](rules/vex-standards.md) | `**/security/vex/**`, `**/.copilot-tracking/security/vex/**` | VEX document standards: canonical rule reference, licensing posture, author-of-record contract, and document mutation contract for OpenVEX management - Brought to you by microsoft/hve-core |
| [writing-style](rules/writing-style.md) | `**/*.md` | Writing style conventions for voice, tone, and language in markdown content |