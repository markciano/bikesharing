---
paths:
  - "web/**"
---

# Web page code and testing rules (TypeScript)

General comment rules are in `general.md` and general testing principles in `testing.md`; reasons and detail in the [testing strategy](../../../docs/testing-strategy.md) (web page section). How the page looks and behaves is in the [web style guide](../../../docs/web-style-guide.md).

## Code comments

- Each file starts with one or two sentences that state its responsibility.
- An exported function, constant or type has a TSDoc comment only when its name and its types do not say enough, such as a unit, a value that can be missing or a reason. A comment that repeats the code is left out, as Google's TypeScript style guide sets.

## Structure

- Each part that the visitor sees has its own folder in `web/src/`, with its code and its styles. A new part is a new folder.
- **Calculation apart from drawing:** in each folder, the files that decide what to show are apart from those that draw it, whose entry is `view.ts`. The first ones receive everything as parameters, the current time included, and never use the page (`document`, `window`), the network or the clock (ADR-0046).
- **One state:** what the visitor does and the data that arrives change `state.ts` through its actions, and each part redraws itself from the new state. A part never calls another to change it, nor keeps its own copy of what the state holds.
- **Texts:** every text that the visitor reads or a screen reader says is in `texts/`, never in the code of a part.
- **Colours, sizes and typeface:** they are defined in `tokens.ts`, and the styles use them as CSS variables. A value that the web style guide sets is never written by hand in a part, except the limits of the windows (800 and 500 px), since CSS accepts no variables in its media queries: each place that repeats one names the others in a comment.
- **Data files:** each one has its types and its check in `data/`, and reaches the state only after passing the check. The check ignores a field it does not know, so that a later task can add one without breaking the published page.
- No library is added for what a small file of our own solves (ADR-0058).

## Security

- Texts of the feeds are written with `textContent`, or as text of a map layer, never as HTML (`innerHTML`, `insertAdjacentHTML`, MapLibre's `setHTML`).
- The page connects only to the servers that the Content Security Policy in `web/public/_headers` allows. Code that needs another one changes the policy in the same commit, and the owner approves it first.
- No code or style is written inside the HTML (`<script>` with content, `style` or `onclick` attributes), since the policy forbids it.
- The values that the build receives are read only in `build-values.ts`. The real ones are never written in the code, the tests or the documents, and `web/dist/`, which can hold them, is never read.

## Tools

- `vite` builds the page, `typescript` checks the types in strict mode, `vitest` runs the unit and contract tests in Node, and `@playwright/test` runs the browser tests in Chromium.
- `bash web/scripts/check-web.sh` runs every check, as CI does: types, unit and contract tests, build and browser tests.
- `npm test --prefix web` runs the unit and contract tests, `npm test --prefix web -- <test path>` one file.

## Unit tests

- They cover the files that decide what to show, with no browser and no simulation of one. If a test needs one, the calculation moves out of the file that draws.

## Contract tests

- Consumer side: they read the shared cases in `contracts/` by relative path and check that the page accepts the valid ones and rejects the invalid ones.
- The only exception is a case that is invalid for having a field outside the contract: the page accepts it, and the test says why.

## Browser tests

- They cover the main journeys of the visitor, on the built page; a new screen adds one or two. What a unit test can verify does not go here.
- Every request to the data and the base map is answered with a file of `test/fixtures/`, or made to fail. A request to any other server, or a violation of the security policy, fails the test.
- A test waits for something to appear, such as a text or the mark `stations-visible`, never for a fixed time.
- Elements are found by their role or text, never by their CSS class or position. The map is a drawing with no elements inside, so a click on it uses the known points of the sample stations.

## Not covered by tests

- The look, the smoothness and Safari on the iPhone are checked by the owner. Screenshots are not compared.

## Files and names

- Files and folders in `web/` are in kebab-case.
- `test/unit/` repeats the path of the file under `src/`, e.g. `test/unit/data/age.test.ts`, with `test/unit/scripts/` for the calculations of the scripts; `test/contract/<contract>.test.ts`; `test/e2e/<name>.spec.ts`.
- Test names are plain sentences.
