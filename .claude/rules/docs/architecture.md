---
paths:
  - "docs/architecture.md"
---

# Architecture document rules

`docs/architecture.md` follows arc42 and is the curated summary of the project's architecture; detail lives in its sources (designs, ADRs, source cards).

- **Current state only:** it states what holds today, with no history or review notes. A task that takes or changes a decision updates the affected sections in the same commit.
- **Section purpose:** each section holds only what its arc42 purpose asks for; anything else goes to the section it belongs to, or stays in its source.
- **Summarise, don't copy:** the idea of each requirement, goal or decision; its detail stays in its source.
- **Tables before prose** wherever items share the same attributes.
- **A link's place depends on its purpose:**
  - **Why it is so** (an ADR, a spike, a design's decision): in the last sentence of the introduction of the smallest titled section it applies to.
  - **To understand or go deeper** (a definition, a catalog, another system document): in the text, where the term appears, one per item at most.
  - **Which requirement it meets:** a `Requirement` column with the ID and no link, in the tables of goals and scenarios; the section's introduction links once to d002.
  - Never at the end of a bullet or a table row. A link with none of these purposes is removed, once its content is confirmed to be reachable from its design or ADR.
- **Link format:** as in `general.md` › References, e.g. `[d002 › Requirements](designs/d002-requirements.md#requirements)`.
