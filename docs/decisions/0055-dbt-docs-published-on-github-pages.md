---
status: Accepted
date: 2026-12-11
---

# dbt docs published on GitHub Pages from a workflow on main

## Context and problem statement

The pipeline's SQL is a dbt project ([ADR-0047](0047-dbt-builds-and-audits-the-pipeline-sql.md)). The dependencies between its models can be read only in their `ref()` and `source()` calls and in the prose of the pipeline's design, and the description, columns and tests of a model sit in YAML files apart from its SQL. [ADR-0043](0043-lineage-at-four-levels.md) leaves table-level lineage to the model's documentation, which has no browsable form.

- **Reader:** the project is a public portfolio. Its main reader opens a link and does not clone the repository or set up the pipeline's environment.
- **Security:** any public site of the project follows the baseline of the public page ([d002 › R25, R26, R30–R33](../designs/d002-requirements.md#requirements)): a publishing credential of its own and limited to publishing, never in the repository; two-factor authentication on the accounts that can publish; published only from `main`, tagged with its commit ([ADR-0044](0044-deployments-tagged-with-their-commit.md)); only the files on an explicit list.
- **Cost:** no added cost, and no path for abuse of the traffic to bill ([d002 › R4](../designs/d002-requirements.md#requirements)).
- **Freshness:** documentation that is not regenerated when the models change goes stale; regenerating it must not need access to production.
- **Earlier decision:** [ADR-0007](0007-repository-presentation-to-externals.md) rejected a documentation site for the Markdown documents in `docs/`, which GitHub already renders. Generated model documentation has no rendering on GitHub.

## Considered Options

### 1. A hand-drawn lineage diagram in the pipeline's design

A Mermaid diagram of the models and their dependencies, maintained by hand.

- Pros:
  - Rendered by GitHub, with no tooling or deployment.
- Cons:
  - Goes stale with every new or changed model.
  - Shows lineage only, not the columns, tests or SQL of each model.

### 2. dbt docs, generated locally only

Whoever works on the pipeline runs `dbt docs generate` and `dbt docs serve`.

- Pros:
  - Generated from the project, so always current; no deployment.
- Cons:
  - Out of reach of a reader who does not set up the environment.

### 3. dbt docs published by the public page's Worker

The generated site ships as another path of the public page, in each of its deployments.

- Pros:
  - No new host or credential.
- Cons:
  - The page is deployed with each data refresh ([ADR-0033](0033-data-published-by-redeploying-static-assets.md)), so the documentation of the code would ship inside an audited deployment unrelated to it.

### 4. dbt docs on a Cloudflare Worker of its own

A CI job deploys the generated site as the static assets of its own Worker.

- Pros:
  - One provider and one product for everything public; a custom domain shares its zone with the page.
- Cons:
  - Stores a long-lived Cloudflare token in GitHub; limiting it to one Worker is not documented for static asset deployments, so it may reach every Worker in the account.
  - Adds a secret, a Wrangler configuration and a Worker created beforehand by an account Admin.

### 5. dbt docs on GitHub Pages, from a workflow on main

A GitHub Actions workflow regenerates the site on every merge to `main` and deploys it to GitHub Pages.

- Pros:
  - Its credential is the workflow's own token, limited to the repository and valid only for the job: no secret is stored.
  - No new account or secret: only the workflow and two repository settings (the Pages source and the branch allowed to deploy).
- Cons:
  - GitHub Pages as a host and deployments from Actions are new to the project.

## Decision Outcome

**Chosen option:** 5. dbt docs on GitHub Pages, from a workflow on main

Rationale: dbt docs is the standard way to document a dbt project and applies docs as code: the site is generated from the models, so it stays current with no content of its own to maintain. Published, it reaches the reader who does not clone the repository. GitHub Pages meets the security baseline with the narrowest credential, a short-lived token limited to this repository, and with the fewest pieces to maintain; it is free for a public repository and takes a custom domain through a CNAME record. The workflow generates the site over the bronze test fixtures, as CI already does, so it needs no access to production. Option 5 wins a weighted decision matrix against option 4, 33 to 26 out of 40 ([s022 › D3](../spikes/s022-dbt-docs.md#d3-where-the-site-is-published-and-how-it-is-kept-current)).

Why not the others:

- 1: it shows less than dbt docs and goes stale.
- 2: it leaves the documentation out of reach of the project's main reader.
- 3: it couples the documentation of the code to the publication of the data.
- 4: it stores a long-lived secret whose reach cannot be limited to the site.

**Scope:** the documentation generated from the pipeline's dbt project. It does not apply to the Markdown documents in `docs/`, which stay on GitHub ([ADR-0007](0007-repository-presentation-to-externals.md)), nor to the public page, which stays on Cloudflare ([ADR-0032](0032-static-web-page-for-visualization.md)).

### Consequences

#### Positive

- **Browsable lineage:** a reviewer opens a link and follows the models from bronze to gold, with each model's description, columns, tests and compiled SQL.
- **No stored secret:** a leak of the publishing credential cannot reach any other component or outlive the job.
- **No new content:** the SQL rules already require a description for every model, source and column.

#### Negative

- **A second public host:** the project's public surface spans Cloudflare and GitHub Pages, each with its own settings to review.
- **Fixture paths shown:** the compiled SQL of the sources shows the temporary folder of the test fixtures instead of the production layout.
- **Tied to dbt's site generator:** a major dbt version that changes how the site is generated requires reviewing the workflow and its list of published files.

## More information

- Decision, matrix and the site's configuration (overview page, one self-contained file): [s022 › Decided at framing](../spikes/s022-dbt-docs.md#12-decided-at-framing).
- Reopened if GitHub Pages stops being free for a public repository or restricts this use; the fallback is option 4.
