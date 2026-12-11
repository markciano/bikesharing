# Spike: dbt docs for the pipeline

- **Task:** T087
- **ADRs:** [ADR-0018](../decisions/0018-medallion-architecture.md), [ADR-0033](../decisions/0033-data-published-by-redeploying-static-assets.md), [ADR-0044](../decisions/0044-deployments-tagged-with-their-commit.md)
- **Code:** none; the spike closed without a run.

## Status

- State: Concluded ✅
- Phase: [x] Questions · [x] Conclusion (no run: Method, Steps and Steps review do not apply)
- Started: — · Finished: 2026-12-11
- Current: —

## 1. Questions — what we need to know

### 1.1 Context

This spike decides whether the pipeline's dbt project adopts dbt docs (D1), whether the generated site is also published for readers outside the repository (D2), where it is published and how it is kept current (D3), and how the site is configured (D4). None of them depends on evidence: the providers' documentation and the files dbt already generates in CI settle every unknown, so the spike closes without a run. It builds on the pipeline's design ([d007](../designs/d007-pipeline-design.md), [d008](../designs/d008-pipeline-platform-and-walking-skeleton.md)) and on the security baseline of the public page ([d002 › R25–R33](../designs/d002-requirements.md#requirements)).

### 1.2 Decided at framing

#### D1. Adopt dbt docs

The pipeline's dbt project adopts dbt docs, the standard way to document a dbt project. It applies docs as code: the documentation is generated from the project and versioned with it.

- **What it adds:**
  - a browsable lineage graph, which the project lacks: today the dependencies between models are only readable in their `ref()` and `source()` calls and in the prose of d008;
  - per model, in one place: its description, its columns with their types and descriptions, its tests and its compiled SQL.
- **What it costs:**
  - no new dependency: it ships with `dbt-core`, already pinned in `pipeline/pyproject.toml`;
  - no new content: the SQL rules already require a `description` for every model, source and column.
- **What it decides:** adoption only. Who the site is for is D2; where it is published and how it is kept current, D3.
- **What reopens it:** nothing foreseeable. It is fully reversible: if it stops being useful, it is no longer generated and nothing else changes.
- **Rejected:**
  - a hand-drawn Mermaid lineage diagram in d008, which goes stale with every new model;
  - the current state, with no browsable view.

#### D2. Published, as well as local

dbt docs is generated locally by whoever works on the pipeline, and also published as a public static site. Teams using dbt usually deploy it this way, for readers without the project's environment.

- **Why:** the project is a public portfolio. Its main reader is a reviewer who opens a link and does not clone the repository; a published site lets them browse the lineage and the models in seconds.
- **What it exposes:** no new information, since the repository is already public. The generated files hold no storage location, bucket name, credential or home folder; the compiled SQL of the sources shows only the temporary folder and the names of the bronze fixtures it was generated from.
- **What reopens it:** something sensitive in a later version of the generated files that cannot be removed, or a site that costs more to keep current than it adds. The site is then taken down and dbt docs stays local, with nothing else to undo.
- **Rejected:** local only, which costs nothing to deploy but leaves the documentation out of reach of a reviewer who does not set up the environment.

#### D3. Where the site is published and how it is kept current

The site is published on GitHub Pages by a GitHub Actions workflow that regenerates it on every merge to `main`. Each host brings its own way to regenerate the site, so where and how are decided together.

- **Why:** it wins the weighted matrix below, 33 to 26 out of 40, on the two criteria that weigh most:
  - its credential is the workflow's own token, limited to this repository and valid only for the job, so no secret is stored;
  - it adds the fewest pieces to maintain: no account and no secret, only the workflow and two repository settings (the Pages source and the branch allowed to deploy).
- **What does not reopen it:** a custom domain chosen in T041, which GitHub Pages serves through a CNAME record.
- **What reopens it:** GitHub Pages no longer free for a public repository, or restricting this use. The fallback is B, with a token limited to that Worker.
- **Rejected:**
  - A, a path in the public page's own Worker: it fails a hard cut;
  - B, a Worker of its own on Workers Static Assets: it keeps a single provider for everything public, but stores a long-lived Cloudflare secret in GitHub.
- **Robustness:** B would reach only 32 even with the top score on C1, which it cannot get, since it always stores a long-lived secret.

**Needs.** The site follows the security baseline of the public page ([d002 › R30–R33](../designs/d002-requirements.md#requirements)), since it is another public site of the project.

| N | Need | Traced to |
|---|---|---|
| N1 | No added cost, and no path for abuse of the traffic to bill | [d002 › R4](../designs/d002-requirements.md#requirements); [ADR-0033](../decisions/0033-data-published-by-redeploying-static-assets.md), budget force |
| N2 | A publishing credential of its own, limited to publishing, never in the repository | [d002 › R30, R25](../designs/d002-requirements.md#requirements) |
| N3 | Two-factor authentication on the accounts that can publish | [d002 › R31](../designs/d002-requirements.md#requirements) |
| N4 | Published only from a commit on `main`, tagged with that commit | [d002 › R26](../designs/d002-requirements.md#requirements); [ADR-0044](../decisions/0044-deployments-tagged-with-their-commit.md) |
| N5 | Only the files on an explicit list are published | [d002 › R32](../designs/d002-requirements.md#requirements) |
| N6 | Regenerated automatically when the dbt project changes on `main`, with no access to production | D2; generation needs only the bronze fixtures, as `check-pipeline.sh` runs it |
| N7 | A stable public URL that admits a custom domain later without rework | D2; the custom domain is decided in T041 |

**Hard cuts.**

| Cut | Need | A. Page's Worker | B. Own Worker | C. GitHub Pages |
|---|---|---|---|---|
| No added cost and no billing from abuse | N1 | Pass | Pass: static asset requests are free and unlimited | Pass: free for a public repository |
| Published only from `main`, with an explicit file list | N4, N5 | Pass | Pass | Pass |
| Regenerated automatically when the dbt project changes, with no access to production | N6 | Fail: the site would ship in every data refresh, inside an audited deployment unrelated to it | Pass: a CI job | Pass: an Actions workflow |

A is dropped: it couples the documentation of the code to the publication of the data.

**Criteria.**

| C | Criterion | Weight | Need |
|---|---|---|---|
| C1 | Reach of the publishing credential: what else it could change if leaked | 3 | N2 |
| C2 | Pieces to set up and maintain: accounts, secrets, scripts, configuration | 2 | N2, N3, N6 |
| C3 | Fit with the current stack: same provider and deployment mechanism as a component in production | 2 | — |
| C4 | Presentation in the portfolio: how the URL reads and how it fits the page's custom domain | 1 | N7 |

**Anchors.** A 2 or a 4 lies between two anchors.

| C | 1 | 3 | 5 |
|---|---|---|---|
| C1 | A long-lived secret that can also change other production components (capture, page) | A long-lived secret limited to this site | A short-lived credential issued per deployment and limited to this site; no stored secret |
| C2 | A new account, secrets and a deploy script of its own | One new secret or configuration file, besides the workflow | No new account or secret; only the workflow |
| C3 | Provider and deployment mechanism both new to the project | One of the two already in production | Provider and deployment mechanism both already in production |
| C4 | A URL unrelated to the project, with no custom domain possible | A readable URL, with a custom domain set up apart from the page | A URL that names the project and can share a domain with the page |

**Scores.** Facts gathered on 2026-12-11 from the providers' documentation (Sources).

| C | Weight | B. Own Worker | C. GitHub Pages |
|---|---|---|---|
| C1 | 3 | 3 at best: a long-lived token stored as a GitHub secret. Cloudflare can limit a token to one Worker (Editor role, since 2026-09), but its use to deploy static assets is not documented; without it the token reaches every Worker in the account, capture included, which scores 1. Workers Builds does not narrow it: its default token covers the whole account. | 5: the workflow's `GITHUB_TOKEN`, limited to the repository and expiring with the job; no stored secret. The `github-pages` environment restricts deployments to `main`, and a pull request from a fork gets a read-only token. |
| C2 | 2 | 2: a secret (token and account ID), the Wrangler configuration and the workflow, plus the Worker created beforehand by an Admin, since a token limited to one Worker cannot create it. | 5: no new account or secret; the workflow and two repository settings. |
| C3 | 2 | 4: the same provider and product as the public page, Workers Static Assets; deploying from CI is new. | 2: GitHub already hosts the repository and CI, but Pages as a host and deploying from Actions are new. |
| C4 | 1 | 5: `<name>.<account-subdomain>.workers.dev`; a custom domain shares its zone with the page. | 4: `<owner>.github.io/<repo>`, next to the repository; a custom domain is shared through a CNAME record set up in another provider. |
| **Total** | 40 | **26** (20 if the token reaches the whole account) | **33** |

#### D4. Configuration of the generated site

The site takes three of dbt's standard documentation features, chosen for a single project of seven models whose main reader is new to it.

| # | Item | Decision | Why |
|---|---|---|---|
| 1 | Overview page (`__overview__` docs block in `models/`) | Adopted | It replaces dbt's generic home page with what a new reader needs first: what the pipeline does, which layer each folder holds (bronze sources, `silver/` with its staging models and what derives from them, `gold/`), how to read the lineage graph, and links to the repository and `docs/architecture.md`. |
| 2 | One self-contained file (`dbt docs generate --static`, since dbt-core 1.7) | Adopted | It embeds the manifest and the catalog in `static_index.html`, so the explicit list of published files (N5) holds a single file. |
| 3 | Fixture paths in the compiled SQL of the sources | Kept, and stated on the overview page | The site is generated over the bronze fixtures (D3, N6), so the sources show a temporary folder instead of the production layout. Showing other paths would change how `check-pipeline.sh` prepares dbt, a cost out of proportion to a cosmetic detail. |
| 4 | `url` of the existing exposure `latest_station_count_file` | Adopted once the public page has its public URL (T041) | It links the page from the lineage graph, where the exposure already shows it as the consumer of `latest_station_count`. |
| 5 | Groups, reusable docs blocks, hidden nodes | Not adopted | Groups govern access between dbt projects; reusable blocks pay off with repeated descriptions; hiding nodes declutters a large graph. None applies to one project of seven models. |
| 6 | Folders by dbt Labs' structure (`staging/`, `intermediate/`, `marts/`) | Out of scope | It changes the pipeline's design, which follows the medallion layers ([ADR-0018](../decisions/0018-medallion-architecture.md)). |

- **What reopens it:** an upgrade to dbt v2, whose documentation site has a different layout and is generated differently; T086, which revisits dbt v2, reviews D3's file list and this configuration.

**→ [d015 › D4](../designs/d015-dbt-docs-site.md#d4-colours-and-tags-tell-the-layers-and-the-quality-checks-apart)**

### 1.5 Out of scope

- A custom domain for the public page and the documentation site — T041

## 5. Conclusion

### 5.3 Verdict

The pipeline adopts dbt docs and publishes it as a public site on GitHub Pages (D1, D2, D3). On every merge to `main`, a GitHub Actions workflow regenerates it from the bronze fixtures as one self-contained file with an overview page (D4). It adds no cost, no account and no stored secret. Every decision rests on documented facts, so the spike closed without a run.

### 5.5 Production inputs

| P | Input | Origin | Destination |
|---|---|---|---|
| P1 | The exposure `latest_station_count_file` gets the public page's URL in its `url` | D4 #4 | Discarded: the exposure's `url` is a standard dbt field, filled in when the public page has its URL, with no marker needed |
| P2 | An upgrade to dbt v2 reviews the list of published files and the site's configuration | D3, D4 | `TODO(T086)` in the publishing workflow, added by the task that builds it |

### 5.6 Records

| Output | From | Destination | Commit |
|---|---|---|---|
| ADR: the dbt project's documentation is generated with dbt docs and published as a public site on GitHub Pages by a workflow on `main` | D1, D2, D3 | [ADR-0055](../decisions/0055-dbt-docs-published-on-github-pages.md) | Done |
| Task: build the publishing workflow, the overview page and the one-file generation | D3, D4, P2 | T088 | Done |

## 6. Sources

Read on 2026-12-11.

- Cloudflare Workers: [limits](https://developers.cloudflare.com/workers/platform/limits/), [static assets billing](https://developers.cloudflare.com/workers/static-assets/billing-and-limitations/), [workers.dev](https://developers.cloudflare.com/workers/configuration/routing/workers-dev/), [custom domains](https://developers.cloudflare.com/workers/configuration/routing/custom-domains/).
- Cloudflare credentials: [GitHub Actions deployment](https://developers.cloudflare.com/workers/ci-cd/external-cicd/github-actions/), [Worker authorization](https://developers.cloudflare.com/workers/authorization/), [granular Worker permissions](https://developers.cloudflare.com/changelog/post/2026-09-15-granular-worker-permissions/), [Workers Builds configuration](https://developers.cloudflare.com/workers/ci-cd/builds/configuration/).
- GitHub Pages: [limits](https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits), [custom workflows](https://docs.github.com/en/pages/getting-started-with-github-pages/using-custom-workflows-with-github-pages), [`GITHUB_TOKEN`](https://docs.github.com/en/actions/concepts/security/github_token), [deployment environments](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments), [custom domains](https://docs.github.com/en/pages/configuring-a-custom-domain-for-your-github-pages-site/about-custom-domains-and-github-pages).
- dbt: [`dbt docs` command](https://raw.githubusercontent.com/dbt-labs/docs.getdbt.com/current/website/docs/reference/commands/cmd-docs.md) (the `--static` option, since dbt-core 1.7).
