# Steps review

Your goal: find what would make /implement build the wrong thing, stop to ask, or take a design decision itself.

## Precondition

Phase shows Steps checked and Steps review unchecked. Otherwise stop and tell the owner.

## Read

- The design doc `docs/designs/dNNN-*.md`: Status, Spec, Plan and Steps.
- For each step under review, its Reads and the existing code it changes or calls.
- Anything else only when a finding needs confirming or a fact needs verifying for check 6; announce it in one line.

## Blocks

A long design is reviewed in blocks of consecutive steps, one session per block, so that each step gets a full dry run. A short one is a single block.

1. In the first session, propose the blocks and the reason for each cut; the owner adjusts them. Cut where the work changes (a component, a slice, a PR), with fewer steps where they are dense or touch much existing code, and more where they are simple or alike. Write the blocks in Current.
2. Each session reviews one block with the whole checklist, then marks it as reviewed in Current and tells the owner to run `/design dNNN review-steps` again in a new session.
3. The session of the last block ends with a pass over all the steps for checks 2 and 3, which cross blocks.

## Checklist

1. **Dry run.** For each step in order, act as `/implement` with only the step and its Reads, against the code as it is and as the earlier steps leave it: could you write every file and run its Check without asking a question or taking a design decision? Every point where you could not is a finding, and so is a step that assumes something the code contradicts.
2. **Traceability.** Every requirement is covered by at least one step, by the method its Test plan row sets: the step that writes its test, or the step that inspects, analyses or demonstrates it. Every step names its requirements (R), and they match the Test plan rows its tests verify. No step adds scope the Plan does not contain.
3. **Order.** No step, its Check included, uses something created in a later step.
4. **Shape.** Each step touches at most 2–3 files, all in File layout, and contradicts no decision in Decided at framing or Decision summary; an Owner step follows the order and the controls those decisions and the threat table set. A code step includes its tests. The last step verifies the deliverable end to end. Commit follows the Git conventions in CLAUDE.md. Pending items follow the conventions in CLAUDE.md.
5. **Review points.** Every step sets Review; each review closes a reviewable unit, and the last code step has at least `code`.
6. **External facts.** Every fact the Steps rely on and do not decide, such as how a library call behaves or a figure measured elsewhere, cites its source, or is verified before the review closes.
7. **Records.** Every step whose result cannot be obtained again later, such as a measure on production or the output of an owner's run, sets Records, naming each measure with its threshold, window and source; no step records a result that can be obtained again, such as a test run.

## Severity

- **Blocking:** `/implement` would build the wrong thing or could not proceed.
- **Important:** it would cause rework or a deviation during implementation.
- **Minor:** clarity or wording only.

## Close

Once every block is reviewed, in the same change: check Steps review in Phase, clear the blocks from Current, set the design's State to Ready for implementation 🎬. Tell the owner the design is ready for `/implement dNNN`.
