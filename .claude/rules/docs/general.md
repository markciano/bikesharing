---
paths: # mirrors the lint scope (globs) in .markdownlint-cli2.yaml; keep both in sync
  - "*.md"
  - "docs/**"
  - ".claude/**/*.md"
  - "spikes/**/*.md"
---

# Documentation rules

- **Documents** record decisions, not discussion.
- **Working documents** (spike reports and designs): each section filled from the template takes the form that reads best for its content: paragraphs for reasoning, lists for parallel items, tables for items compared on the same attributes. Catalogs and other documents keep the format set when they were defined.
- **Catalogs** (documents of citable entries, such as `docs/data-quality.md`) open, before their entries, for a reader new to the project: what the catalog holds and what for, how to read an entry, and one worked example that follows an entry through the system.
- **Diagrams (Mermaid)** only where a picture explains more than the text: a flow that branches or has several actors, or a structure with several related parts, such as a data model; the text is authoritative.
- **Markdown lint** (scope and rules in `.markdownlint-cli2.yaml`; how it runs in `docs/testing-strategy.md`): a hook fixes cosmetic issues and reports the rest after every edit, and the CI job `docs` fails the PR on them; never run the lint by hand, the hook output is the result. Write these right the first time:
  - fenced code blocks state their language (`text` if it is not code);
  - URLs go between `<>` or as a link;
  - a title is a heading (`##`), not a bold line; levels go up one at a time;
  - placeholders such as `<name>` go in backticks;
  - an ordered list is changed in one Edit, since the hook renumbers it after each one; then check the references to its items (e.g. `Do 3`) in the same document only, since other documents cite headings or IDs, never list positions.
- **Heading depth:** at most `####`; deeper detail goes in nested lists.
- **Numbers and units:** SI symbols, with a space before the symbol (`4 GB`, `60 s`, `2 min`, `3 h`), not `sec` or `mins`. Running text may spell the unit out (`a 10-minute cadence`).
  - Sizes are in decimal units (MB, GB). Binary units (MiB, GiB) only where the provider measures in them, such as Modal's memory; never mix both for one quantity.
  - Point as the decimal separator and comma for thousands (`4,320`, `0.4%`), as usual in English and in code.
  - Currency symbol before the figure, with no space (`$30`, `€4`).

## References

- **Link, don't copy:** cite a source when the reader needs it to verify or act, or when one item changes another; a fact is defined in one place; other places sum it up in a sentence and link to it. A mere mention is not a reason to link. A citation claims only what its source shows.
- **IDs:** citable items carry an ID with a type prefix (e.g. `Q1` question, `F12` finding, `R3` requirement, `#22` decision, `T036` task); decisions outside a working document are cited by task ID or ADR, never by informal labels.
- **Citable item:** an item of more than one line (e.g. a finding, a probe, a step) is a heading (`###` or `####`) that starts with its ID, e.g. `### F12. Partition pruning on R2`; its text is not renamed once cited: the anchor is generated from it, so a rename silently breaks the links to it. One-line items (questions, requirements, decisions) stay in their list or table and are cited by ID; from another document, the link targets their section.
- **Same document:** the ID in plain text (`#22`, `F12`); link only when naming a section or a citable item, e.g. `[Probe A](#probe-a)`.
- **Other document:** name the document and, after `›`, the section or the items; the target is the section's anchor when there is one, the file otherwise. E.g. `[s010 › #22, F12](spikes/s010-storage-table-format.md#23-decision-log)`, `[d002 › Guiding questions](designs/d002-requirements.md#guiding-questions)`. A task is cited by its ID alone, e.g. `T036`, with no link.
- **ADR:** by number, linking to the file, e.g. `[ADR-0018](decisions/0018-medallion-architecture.md)`.
- **Identifiers:** a name written as it exists in the system, such as a file or path, a command, a code element, a setting, an environment variable, a table, a column or an event, goes in backticks, as the code font of Google's developer documentation style guide sets.
- **Tables, views, seeds and feeds:** named by their physical name (`fct_system_capture`, `station_status`), never by a business name, and said what they are (table, view, seed, feed) where the context does not make it obvious. `docs/lakehouse.md` › Tables lists every table of the lakehouse.
  - A business process of the data model keeps its name ([data-model › Business processes](../../../docs/data-model.md#business-processes)), since Kimball tells a process from its fact table: the physical name is used only where the text means the table.
  - A table not built yet keeps its business name until the task that builds it names it.

## Tone & writing style guidelines

- **Professional & Accessible:** Maintain a rigorous, technical, yet clear and approachable tone. Avoid complex phrasing, or pretentious vocabulary.
- **Clarity First:** Prioritize practical understanding over formal complexity.
- **Direct & Action-Oriented:** Use active voice and concise sentences.
- **Plain Technical English:** Use precise industry terms (e.g., *idempotency, schema evolution, pipeline latency*) without unnecessary buzzwords or fluff.
- **Neutral:** neutral wording about vendors and tools (e.g. "not exact", not "incoherent").
- **System, not workflow:** `docs/` describe the system and its processes, not how Claude and the owner work (sessions, approvals on the diff); tools that are part of the system, such as the Claude Code lint hook, are named like any other tool.
