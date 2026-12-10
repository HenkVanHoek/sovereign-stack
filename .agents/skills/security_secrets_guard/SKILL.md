---
name: security-secrets-guard
description: Guidelines and checklists to prevent leaking sensitive information (passwords, tokens, keys) in the git repository and configuration files. Activate this skill before making commits, creating releases, or pushing to GitHub.
---

# Security & Secret Leak Prevention Guard

This skill outlines strict guidelines and checks to ensure no sensitive credentials, API keys, passwords, private keys, or personal identifiers are committed to the codebase or leaked to public/private code hosts.

## 1. Zero-Hardcoding Policy

All credentials must be parameterized and loaded from environment variables or the `.env` configuration file.
- **Docker Compose:** Use `ENV_VAR: ${ENV_VAR}` or dictionary format `KEY: VALUE` utilizing environment variables. Never put raw passwords in YAML files.
- **Bash Scripts:** Source the local `.env` file and reference variables. Never store passwords directly in scripts.

## 2. Pre-Commit / Pre-Push Secret Verification Checklist

Before staging changes, committing, or pushing code, the developer/AI agent must:

1. **Verify `.gitignore` & `.codeignore` exclusions:**
   Ensure files like `.env`, `all_databases.sql`, local backups, SSH private keys, and operational logs are ignored.

2. **Check the Git Diff:**
   Run a differential search on changes to detect potential secrets:
   ```bash
   git diff --cached | grep -iE "(password|secret|token|passwd|key|private|jwt)"
   ```
   Inspect each match to ensure it only references variables (e.g. `$DB_PASSWORD`) and not raw plaintext secrets.

3. **Verify High-Entropy Strings:**
   Check if any generated high-entropy strings (e.g. database keys, salt values, provisioner passwords) were mistakenly copy-pasted into code files.

## 3. Remediating Leak Incidents

If a secret is accidentally committed to Git:
1. **Rotate the Secret Immediately:**
   Change the password, token, or SSH key on all active servers. Do not rely on Git history deletion alone.
2. **Purge Git History:**
   Use tools like `git-filter-repo` or `BFG Repo-Cleaner` to completely remove the compromised file or text from the repository's history before pushing to remote hosts.
