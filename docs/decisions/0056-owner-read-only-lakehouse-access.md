---
status: Accepted
date: 2026-12-23
---

# Owner's read-only access to the lakehouse

## Context and problem statement

The owner needs to query the lakehouse tables with SQL from their own computer, to analyse gold and to trace a figure back to its detail in silver. The storage security baseline ([ADR-0023](0023-storage-security-baseline.md)) does not allow it: its access table gives the owner no access to the lakehouse bucket. Without a decision, the only way in is to borrow a component's token, which breaks the rule of one token per component.

- **Least privilege:** each user of the storage has its own token, with only the access it needs, so a leak reaches only that ([d002 › R15](../designs/d002-requirements.md#requirements)).
- **Token reach:** R2 tokens scope to whole buckets, and silver and gold share one.
- **Secrets:** the baseline keeps them in `.env`, never in code. The repository is public.
- **Client:** the queries run from a desktop SQL client. Opened from the desktop, it does not load the variables of `.env`.

## Considered Options

Both options use a token of the owner's own, limited to reading the lakehouse bucket. They differ in where its key lives, and are judged on who can read the key, the risk of it reaching the repository, and the effort of each use.

### 1. Key in `.env`

The key is kept with the project's other secrets, and the client reads it from its environment.

- Pros:
  - One place for every secret, as the baseline sets.
  - Git ignores the file.
- Cons:
  - The client must be opened every time from a terminal with the variables loaded.
  - Plain text on the owner's disk, inside the repository's folder.

### 2. Key in the query engine's own secret store

The key is registered once in the engine's store, in the owner's home folder, and every client of that engine finds it there.

- Pros:
  - Registered once; the client opens as any desktop application.
  - Outside the repository's folder, in a file readable only by its user.
- Cons:
  - Plain text on the owner's disk.
  - A second place where a secret lives.

## Decision Outcome

**Chosen option:** 2. Key in the query engine's own secret store

Rationale: a read-only token of its own meets least privilege: it gives the owner what the queries need, and neither a mistaken query nor a leaked key can change data. The engine's store protects the key as well as `.env` does, since both are plain text on the same disk, and it is the one a desktop client can read.

Why not the other:

- 1: it adds a manual step to every use, with no gain in protection.

Rules:

- The owner's access MUST use its own token, with read-only access to the lakehouse bucket and to no other. It can then be revoked without stopping any component.
- The key MUST live in the query engine's secret store, and MUST NOT appear in a committed file.

They add two exceptions to [ADR-0023](0023-storage-security-baseline.md), whose other rules stay in force:

| Baseline | This access |
|---|---|
| The owner has no access to the lakehouse bucket | Read |
| Secrets live in `.env` | This key lives in the query engine's secret store |

**Scope:** the owner's SQL queries to the lakehouse from their own computer. It does not apply to the bronze bucket, to the tokens of the components, whose secrets stay where the baseline sets, or to access by anyone else.

### Consequences

#### Positive

- **Bounded damage:** a leaked key can read the lakehouse and spend requests, but not change or delete data.
- **Independent of the components:** the token is revoked or replaced without touching the pipeline or the public page.

#### Negative

- **One more token to manage:** the owner creates, rotates and revokes it.
- **Secrets in two places:** a review or a rotation must also cover the engine's store, which `.env.example` does not list.
- **Plain text on disk:** anyone with access to the owner's user account can read the key.
- **No limit per layer:** the token reads every table in the bucket, since tokens do not scope to prefixes.

## More information

- Decision and threats (STRIDE): [s023 › D2](../spikes/s023-lakehouse-sql-access.md#d2-credentials-a-read-only-token-kept-as-a-duckdb-persistent-secret).
- The engine is DuckDB and its store is the persistent secrets folder, `~/.duckdb/stored_secrets`; the client is DBeaver ([s023 › D1, D5](../spikes/s023-lakehouse-sql-access.md#12-decided-at-framing)).
