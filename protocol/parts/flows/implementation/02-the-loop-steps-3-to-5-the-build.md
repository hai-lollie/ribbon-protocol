## The loop, steps 3 to 5: the build

3. **Contract.** The architect cuts the design into one plan (one deliverable, one
   branch) and its cards (one green commit each), in dependency order, never while an
   ADR they rest on is unaccepted or has a pending open question; the senior architect validates
   the plan. The design and contract steps happen on the story's contract branch, merged into
   `main` at validation ("The branches").
4. **Execute.** Fresh coders run the plan, one card each, inside each card's scope, and
   each leaves evidence on disk for its card. Under the Herdr overlay, several visible coders
   may execute independent cards in parallel only with exclusive file ownership.
5. **Verify.** The gate runs outside the coder's control; the reviewer reads the commit
   range against the plan and the cards; the senior architect reads verdicts, not diffs.
   The plan is done by the five of "Done, and when the loop stops" above, never by a
   round that finds nothing.

