---
paths:
  - "docs/architecture.md"
  - "docs/data-model.md"
  - "docs/data-quality.md"
  - "docs/observability.md"
  - "docs/observability-runbooks.md"
---

# Rules for the documents that describe the system

They add to `general.md`. The reader is an engineer new to the project who reads each section once, in order. `docs/data-quality.md` is the reference.

- **Say what it is first.** A document, a section and a table each open with a sentence that says what they hold and why it matters. No term appears before it is introduced.
- **Explain first, detail after** (Diátaxis). The main text gives the idea; exact conditions, exceptions and measurements go below it, in their own block.
- **One idea per sentence.** A condition or an exception gets its own sentence. A sentence over 25 words is split, unless it is a plain enumeration.
- **No facts buried in a paragraph.** Three or more parallel facts become a list; figures to compare become a table.
- **Clear without opening a link.** A term is explained in words where it is used. A table row or a list item has one link at most, to a definition or to more detail.
- **Decisions stay out of the text.** The reasons are linked once, in the introduction, to their ADR. Before a link to a decision is removed, check that the item can still be found from the design.
- **Say what happens, not only what must hold:** who acts, or what the visitor sees.
- **A TODO stays where the change will be made,** and says what happens until then if it affects the reader.

## Example

Before:

> For each station and day, the stock movements' arrivals minus departures shall equal the sum, over the pairs of consecutive real-time counts whose later count falls on that day, of each rise in the vehicles at the station with `is_returning` true in both counts and each drop, as a negative, with `is_renting` true in both.

After:

> The stock movements match a separate calculation made from `station_stock`. For each station and day, arrivals minus departures equal the sum of the changes in vehicles between consecutive real-time counts. A rise counts only if `is_returning` is true in both counts, and a drop only if `is_renting` is. Each change belongs to the day of its later count.
