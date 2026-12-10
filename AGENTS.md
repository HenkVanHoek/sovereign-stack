# Project Guidelines for AI Assistants

## Language Requirements
- **All code comments**: English only
- **All documentation (README, MD files)**: English only  
- **All logs and error messages**: English only
- **Variable names and commit messages**: English only

## Code File Header Required
Every new code file must include this header:

```python
# File: <filename>
# Part of the sovereign-stack project.
# Version: See version.py

# Copyright (C) 2026 Henk van Hoek
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see https://www.gnu.org/licenses.
```

## Docker Compose Standards
- Use dictionary-style `KEY: VALUE` for environment variables (not `KEY=VALUE`)
- Always use double quotes for passwords/secrets in YAML/JSON
- Every service must use `${TZ}` for timezone
- Core services must have `watchtower.enable=false` label

## Frontend & UI Standards (when modifying web UIs)
- **Standard Lazy AJAX & Flicker-Free DOM Mandate** (per `ui-ux-design-rules` section 5 and `cmmi-level-5`): All new UI actions, forms, filters, modals, and hidden tabs must use `fetch(..., { credentials: "same-origin" })` + JSON endpoints + flicker-free in-place DOM updates (CSP-safe via `data-*` attributes and external `.js` files, avoiding `location.reload()` or blocking form-POST redirects, except true route navigation, OIDC/SAML redirects, or file downloads). Any legacy code touched during a subsequent change or code generation must be migrated immediately and verified locally with JSON contract tests, CSP/guardrail tests, and E2E tests where applicable.

## Versioning
- Single source of truth: version.py (manual version increment by owner)

## Closed-Loop GitHub QC Mandate (CMMI Level 5)
- Before every `git push`, verify all modified scripts/configurations locally.
- Immediately after every `git push`, ALWAYS run `~/.gemini/config/skills/github-qc/scripts/fetch_github_qc.py --wait --fail-on-alert`.
- If any CI workflow or CodeQL/Dependabot/Secret Scanning alert fails, autonomously inspect the logs, fix the root cause, commit & push the repair, and wait until the GitHub QC gate is 100% green (`✅`) before finishing the turn.

