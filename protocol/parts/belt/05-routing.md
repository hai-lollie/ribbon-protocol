- The architect and the reviewer of one plan are different models, from different
  vendors when possible, and the reviewer is none of the plan's coders' models either;
  they may swap roles between plans, and every plan names both.
- Route by size, task class and risk, never by price: a card's `size` chooses its seat
  once, before its first dispatch: a card of at most 459 lines, 51 percent of a card's
  900-line cap (docs/tasks/README.md), goes to the entry-level coder, and one of 460 to
  900 lines to the general coder. A card with no `size`, a legacy card included, does not
  dispatch until a revision gives it one; any later revision keeps the card's seat and its
  count, and only the hand-over below changes a seat. A legacy card that ran before it
  had a size keeps its seat and its count when its sizing revision allows that seat;
  when the size points to the other seat, it does not run again until the architect's
  disposition, written in the card. Ambiguous correctness or risky architecture stays
  with the architect, before any code.
