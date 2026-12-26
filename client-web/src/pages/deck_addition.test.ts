import { describe, expect, it } from "vitest";
import {
  type AdditionCalls,
  type AdditionMode,
  describeOutcome,
  modeAfter,
  runAddition,
} from "./deck_addition";
import type { EntryInput } from "./remove_cards_staging";

function bolts(quantity: number): EntryInput {
  return { setCode: "m11", collectorNumber: "146", finish: "nonfoil", language: "en", quantity };
}

type Fault = "none" | "fails" | "answer lost";

// A working stand-in for the server, holding one kind of copy and one deck.
// It keeps the real rule that a deck may only claim free copies (ADR 0022).
class Shelf {
  owned: number;
  inDeck = 0;
  collectionFault: Fault = "none";
  deckFault: Fault = "none";

  constructor(owned: number) {
    this.owned = owned;
  }

  calls: AdditionCalls = {
    addToCollection: async (entry) => {
      this.#write(this.collectionFault, () => {
        this.owned += entry.quantity;
      });
    },
    addToDeck: async (entry) => {
      if (entry.quantity > this.owned - this.inDeck) {
        throw new Error("HTTP status 400: not enough free copies");
      }
      this.#write(this.deckFault, () => {
        this.inDeck += entry.quantity;
      });
    },
  };

  #write(fault: Fault, apply: () => void) {
    if (fault === "fails") {
      throw new Error("the server is down");
    }
    apply();
    if (fault === "answer lost") {
      throw new Error("the connection dropped");
    }
  }
}

// Submits and returns the mode the form is left in, as the page does.
async function submit(shelf: Shelf, mode: AdditionMode, entry: EntryInput) {
  const outcome = await runAddition(mode, entry, shelf.calls);
  return { outcome, nextMode: modeAfter(mode, outcome) };
}

describe("adding new cards to a deck", () => {
  it("puts them in the collection and the deck", async () => {
    const shelf = new Shelf(0);

    const { outcome, nextMode } = await submit(shelf, "new", bolts(3));

    expect(outcome).toEqual({ kind: "added", collectionGrewBy: 3 });
    expect([shelf.owned, shelf.inDeck]).toEqual([3, 3]);
    expect(nextMode).toBe("new");
  });

  it("grows the collection even when a free copy is already owned", async () => {
    const shelf = new Shelf(1);

    await submit(shelf, "new", bolts(1));

    expect([shelf.owned, shelf.inDeck]).toEqual([2, 1]);
  });

  it("leaves the deck alone when the collection can't be changed", async () => {
    // One free copy, so the deck would accept the entry if it were asked.
    const shelf = new Shelf(1);
    shelf.collectionFault = "fails";

    const { outcome, nextMode } = await submit(shelf, "new", bolts(1));

    expect(outcome).toEqual({
      kind: "collection_failed",
      cause: new Error("the server is down"),
    });
    expect([shelf.owned, shelf.inDeck]).toEqual([1, 0]);
    expect(nextMode).toBe("new");
  });

  it("finishes on the next submit without counting twice when the deck failed", async () => {
    const shelf = new Shelf(0);
    shelf.deckFault = "fails";

    const first = await submit(shelf, "new", bolts(2));

    expect(first.outcome).toEqual({
      kind: "deck_failed",
      cause: new Error("the server is down"),
      collectionGrewBy: 2,
    });
    expect([shelf.owned, shelf.inDeck]).toEqual([2, 0]);

    shelf.deckFault = "none";
    const second = await submit(shelf, first.nextMode, bolts(2));

    expect(second.outcome).toEqual({ kind: "added", collectionGrewBy: 0 });
    expect([shelf.owned, shelf.inDeck]).toEqual([2, 2]);
  });

  it("doesn't count twice when only the deck's answer was lost", async () => {
    const shelf = new Shelf(0);
    shelf.deckFault = "answer lost";

    const first = await submit(shelf, "new", bolts(1));
    shelf.deckFault = "none";
    const second = await submit(shelf, first.nextMode, bolts(1));

    expect(second.outcome.kind).toBe("deck_failed");
    expect([shelf.owned, shelf.inDeck]).toEqual([1, 1]);
  });
});

describe("adding owned cards to a deck", () => {
  it("leaves the collection as it is", async () => {
    const shelf = new Shelf(2);

    const { outcome, nextMode } = await submit(shelf, "owned", bolts(1));

    expect(outcome).toEqual({ kind: "added", collectionGrewBy: 0 });
    expect([shelf.owned, shelf.inDeck]).toEqual([2, 1]);
    expect(nextMode).toBe("owned");
  });

  it("changes nothing when the deck refuses", async () => {
    const shelf = new Shelf(0);

    const { outcome, nextMode } = await submit(shelf, "owned", bolts(1));

    expect(outcome).toMatchObject({ kind: "deck_failed", collectionGrewBy: 0 });
    expect([shelf.owned, shelf.inDeck]).toEqual([0, 0]);
    expect(nextMode).toBe("owned");
  });
});

describe("describeOutcome", () => {
  it("says by how much the collection grew", () => {
    expect(describeOutcome(bolts(2), { kind: "added", collectionGrewBy: 2 })).toContain(
      "collection grew by 2",
    );
  });

  it("doesn't mention the collection when it didn't change", () => {
    expect(describeOutcome(bolts(2), { kind: "added", collectionGrewBy: 0 })).not.toContain(
      "collection",
    );
  });

  it("says what is already done when only the deck failed", () => {
    const message = describeOutcome(bolts(2), {
      kind: "deck_failed",
      cause: new Error("the server is down"),
      collectionGrewBy: 2,
    });

    expect(message).toContain("collection grew by 2");
    expect(message).toContain("the server is down");
  });
});
