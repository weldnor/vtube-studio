# AGENTS.md

An overview of the application and the structure of the repository are in [`README.md`](README.md).

## Language

Everything in the repository is in English: the interface of the application (names of nodes and parameters, buttons, hints,
error messages, the output and `--help` of commands), comments, docstrings, logs and package descriptions in the code,
the README and the backlog. Commit messages and pull requests are in English too.

## Backlog

Ideas, bugs and technical debt found along the way go to `.backlog/` through the
[`backlog`](https://github.com/weldnor/backlog) CLI
(`go install github.com/weldnor/backlog@latest`), not to comments or the conversation.
Record them without being asked, with the `backlog-capture` skill, mention the new
task in one line of the answer and go on with the current work.

- Do not record what you fix in the same change, what is already in an open
  task, or problems of your own session.
- Run `backlog search` before `add`, to avoid duplicates.
- Task files are never edited by hand, only through the CLI; after edits
  `backlog validate --strict` is clean.
- Titles and descriptions are in English.
- The backlog is an inbox, not a plan.
