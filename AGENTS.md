# AGENTS.md

Instructions for AI coding agents working on `setup-temzunari`.

- Never write comments in code or workflow files, except required `#!` shebang lines and `pinact` `# vX.Y.Z` SHA version comments.
- Run `pinact run -u` whenever adding or editing `action.yml` or `.github/workflows/*.yml`.
- Scan staged changes with `betterleaks stdin --git-diff --redact` immediately before every `git commit`.
