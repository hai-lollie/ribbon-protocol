# xUnit test patterns

Source: Gerard Meszaros, *xUnit Test Patterns: Refactoring Test Code* (xunitpatterns.com). Test code
is production code: it gets the same refactor discipline.

## Four-phase test structure

1. **Setup**: establish the fixture.
2. **Exercise**: invoke the system under test.
3. **Verify**: assert the outcome.
4. **Teardown**: release resources (often implicit).

**BDD adaptation:** Given–When–Then maps to Setup–Exercise–Verify. `describe`/`it`, `context`
blocks, `testing` blocks and test classes all satisfy the structure. Flag a *missing* phase, not an
unconventional name.

## Test naming

- Intention-revealing, in the shape of a specification sentence: `test_widget_rejects_negative`,
  `it "returns 401 when the token expired"`, `flush-beats-straight`.
- Pattern: `<unit>_<scenario>_<expected_outcome>`, or BDD's `<context>, <action>, <outcome>`.
- Bad: `test_1`, `it works`, `verify_stuff`.

## One behaviour per test

Several asserts are fine *only if* they verify the same behaviour (for example, several fields of
one response). Otherwise split the test. Smell: **Assertion Roulette**.

## Fixture discipline

- **Inline Setup** for test-specific values.
- **Implicit Setup** (the framework's set-up hook or fixture) for shared fixtures.
- **Creation Method, Object Mother or Test Data Builder** for complex fixtures: one named call
  instead of twelve lines of literals.
- Prefer plain data and small creation functions over builder classes when the language allows it:
  a literal map, record or hash at the top of a test is often the clearest fixture.
- Smell: **Mystery Guest**, a test that depends on data it did not create.

## Verification

- **State verification** is the default: assert on the return value or the final state.
- **Behaviour verification** (mock interactions) only when the side effect *is* the contract.
- **Matchers over boolean comparisons:** where the language has a matcher library, validate a
  structure with matchers (partial matches, predicates on fields) instead of comparing booleans or
  whole values. A matcher states which part matters and gives a readable failure; an
  `assert x == y` on a large structure breaks on benign additions and hides the difference.
- Smell: **Overspecified Software**, mock-heavy tests that lock the implementation, so a refactor
  breaks them with no change of behaviour.

## Test doubles (Meszaros taxonomy)

- **Dummy**: passed but unused. **Stub**: canned answers. **Spy**: records calls. **Mock**:
  expectations set beforehand; fails on an unexpected call. **Fake**: a working implementation with
  a shortcut (an in-memory database).
- Use the lightest one that does the job. Prefer passing a test version of a dependency over
  replacing a global; when a global must be replaced, do it around the smallest possible block.

## Acceptance, end-to-end and integration tests

Write them primarily with the language's own tools for that end: rspec for Ruby, state-flow for
Clojure, pytest for Python, bats for shell scripts. Such a tool threads the system's state through
the steps, so a multi-step test reads top to bottom as Given, When, Then. Name each step as a
sentence. A test with three or more sequential side effects deserves that tool over a chain of
local variables. Unit tests of pure functions and single-step tests do not need it.

## Common test smells

- **Conditional Test Logic** (`if` around assertions): split the test.
- **Test Code Duplication**: extract a Creation Method.
- **Obscure Test**: too much setup, hidden state.
- **Fragile Test**: breaks on unrelated changes (usually Overspecified Software or a Mystery Guest).
- **Erratic Test**: flaky; coupled to order, time or shared state.
- **Slow Test**: slower than its tier allows.

## Refactor checklist (after GREEN, before the commit)

Walk this list whenever test files are in scope:

1. **Phase visibility**: are Setup, Exercise and Verify readable in order (or their BDD equivalent)?
2. **Test name**: does it describe behaviour, not mechanics?
3. **Single behaviour**: would you rename the test if you split its asserts? If yes, split it.
4. **Fixture clarity**: is every value visible in the test, or behind a named Creation Method?
5. **No conditional logic** controls an assertion.
6. **No Assertion Roulette**: the asserts share one behaviour, or each has its own message.
7. **The right double**: mocks only where the interaction is the contract.
8. **No Mystery Guest**: every fixture is defined in the test or in a named function.
9. **Idiomatic for the framework**: its own grouping blocks, fixtures and test classes.
10. **Not testing the language or the library**: no test of `2 + 2`.
11. **Data over builders**: plain data and creation functions where the language allows them.
12. **Matchers over boolean comparisons** for structures, where a matcher library exists.
13. **Minimal replacement**: a replaced global covers the smallest possible block.
14. **The language's acceptance tool** for a multi-step integration test, with steps named as
    sentences.
