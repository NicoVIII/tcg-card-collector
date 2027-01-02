import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import inventory_planning/domain/bulk_spec
import inventory_planning/domain/card_attributes.{type PlannedCard} as attrs
import inventory_planning/domain/card_predicate
import inventory_planning/domain/copy_selector
import inventory_planning/domain/location_ref
import inventory_planning/domain/location_target
import inventory_planning/domain/managed_location
import inventory_planning/domain/rule_cascade.{
  type CascadeRule, type RuleCascade, CascadeRule, RuleCascade,
}
import inventory_planning/domain/set_index.{SetMeta}
import inventory_planning/domain/sort_section
import inventory_planning/domain/sort_spec
import shared/domain/card_key
import shared/domain/copy_key
import shared/domain/finish
import shared/domain/language
import shared/domain/oracle_id
import shared/domain/rarity
import shared/domain/release_date

// "" means unknown (None); anything else must be a valid ISO date.
fn date(raw: String) -> option.Option(release_date.ReleaseDate) {
  case raw {
    "" -> None
    _ -> {
      let assert Ok(parsed) = release_date.parse(raw)
      Some(parsed)
    }
  }
}

// A SetIndex of root sets (no parents) with the given release dates.
fn set_dates(entries: List(#(String, String))) -> set_index.SetIndex {
  entries
  |> list.map(fn(entry) {
    let #(code, raw_date) = entry
    #(code, SetMeta(released_at: date(raw_date), parent_set_code: None))
  })
  |> dict.from_list
}

// A SetIndex with explicit parent links: #(code, released_at, parent).
fn build_index(
  entries: List(#(String, String, option.Option(String))),
) -> set_index.SetIndex {
  entries
  |> list.map(fn(entry) {
    let #(code, raw_date, parent) = entry
    #(code, SetMeta(released_at: date(raw_date), parent_set_code: parent))
  })
  |> dict.from_list
}

fn card(
  set_code: String,
  collector_number: String,
  name: String,
  quantity: Int,
  released_at: String,
  oracle: String,
  rarity_value: rarity.Rarity,
  colors: String,
) -> PlannedCard {
  let assert Ok(key) = card_key.from_user_input(set_code:, collector_number:)
  let assert Ok(color_identity) = attrs.parse_color_identity(colors)
  attrs.PlannedCard(
    key:,
    name:,
    quantity:,
    finish: finish.Nonfoil,
    language: language.En,
    released_at: date(released_at),
    set_released_at: None,
    oracle_id: option.from_result(oracle_id.new(oracle)),
    rarity: Some(rarity_value),
    color_identity: Some(color_identity),
    card_type: Some(attrs.Creature),
    supertypes: Some([]),
    cmc: None,
    is_token: None,
  )
}

fn rule(
  id: String,
  position: Int,
  selector: copy_selector.CopySelector,
  predicate_src: String,
  target_src: String,
) -> CascadeRule {
  sorted_rule(id, position, selector, predicate_src, target_src, [])
}

fn sorted_rule(
  id: String,
  position: Int,
  selector: copy_selector.CopySelector,
  predicate_src: String,
  target_src: String,
  sort_keys: List(sort_spec.SortKey),
) -> CascadeRule {
  let assert Ok(predicate) = card_predicate.parse(predicate_src)
  CascadeRule(
    id:,
    position:,
    selector:,
    predicate:,
    target: location_target.parse(target_src),
    sort_keys:,
  )
}

// The owner's four-tier waterfall: set binders, then rare color binders, then
// common/uncommon color boxes, then bulk.
fn owner_cascade() -> RuleCascade {
  RuleCascade(
    managed: [],
    rules: [
      rule(
        "r1",
        1,
        copy_selector.FirstCopyPerPrinting,
        "set_code in (grn)",
        "set binder {set_code}",
      ),
      rule(
        "r2",
        2,
        copy_selector.FirstCopyPerOracle,
        "rarity >= rare",
        "binder {color_identity}",
      ),
      rule(
        "r3",
        3,
        copy_selector.FirstCopyPerOracle,
        "rarity in (common, uncommon)",
        "box {color_identity}",
      ),
    ],
    bulk: bulk_spec.BulkSpec("Bulk", [
      sort_spec.ByColorIdentity,
      sort_spec.ByCardType,
      sort_spec.ByName,
    ]),
  )
}

fn find_bucket(
  buckets: List(rule_cascade.LocationBucket),
  name: String,
) -> rule_cascade.LocationBucket {
  let assert Ok(bucket) = list.find(buckets, fn(b) { b.location_name == name })
  bucket
}

fn conservation_holds(cards: List(PlannedCard)) -> Bool {
  let buckets = rule_cascade.project(owner_cascade(), cards, dict.new())
  let placed = list.fold(buckets, 0, fn(sum, b) { sum + b.total_quantity })
  let owned = list.fold(cards, 0, fn(sum, c) { sum + c.quantity })
  placed == owned
}

// A single 4-of rare from a set binder set splits 1 / 1 / 2 across the set
// binder, the color binder, and bulk.
pub fn four_of_rare_splits_across_tiers_test() {
  let cards = [
    card("grn", "173", "Guildmage", 4, "2018-10-05", "o1", rarity.Rare, "R"),
  ]
  let buckets = rule_cascade.project(owner_cascade(), cards, dict.new())

  assert list.length(buckets) == 3

  let set_binder = find_bucket(buckets, "set binder grn")
  assert set_binder.total_quantity == 1
  assert set_binder.rule_id == Some("r1")

  let color_binder = find_bucket(buckets, "binder R")
  assert color_binder.total_quantity == 1
  assert color_binder.rule_id == Some("r2")

  let bulk = find_bucket(buckets, "Bulk")
  assert bulk.total_quantity == 2
  assert bulk.rule_id == None
}

// Buckets appear in rule-position order, bulk last.
pub fn buckets_ordered_by_position_then_bulk_test() {
  let cards = [
    card("grn", "173", "Guildmage", 4, "2018-10-05", "o1", rarity.Rare, "R"),
  ]
  let names =
    rule_cascade.project(owner_cascade(), cards, dict.new())
    |> list.map(fn(b) { b.location_name })
  assert names == ["set binder grn", "binder R", "Bulk"]
}

// Quantity is conserved: every owned copy lands in exactly one bucket.
pub fn quantity_conserved_test() {
  let cards = [
    card("grn", "173", "Guildmage", 4, "2018-10-05", "o1", rarity.Rare, "R"),
    card("m19", "5", "Common Card", 3, "2018-07-13", "o2", rarity.Common, "U"),
    card(
      "mh1",
      "42",
      "Uncommon Card",
      2,
      "2019-06-14",
      "o3",
      rarity.Uncommon,
      "",
    ),
    card("war", "99", "Mythic Card", 1, "2019-05-03", "o4", rarity.Mythic, "WB"),
  ]
  assert conservation_holds(cards)
}

// A first-copy-per-oracle rule claims at most one copy per oracle identity, even
// across multiple printings of that oracle.
pub fn first_copy_per_oracle_dedupes_printings_test() {
  // Two printings of the same rare oracle, neither in a set-binder set, so the
  // set-binder rule doesn't fire. The color-binder rule (per oracle) takes one.
  let cards = [
    card("a", "1", "Reprint Old", 2, "2010-01-01", "same", rarity.Rare, "G"),
    card("b", "2", "Reprint New", 2, "2020-01-01", "same", rarity.Rare, "G"),
  ]
  let buckets = rule_cascade.project(owner_cascade(), cards, dict.new())

  let color_binder = find_bucket(buckets, "binder G")
  assert color_binder.total_quantity == 1

  // Both copies are nonfoil-en, so release date decides: set "a" is claimed.
  let assert [assignment] = color_binder.cards
  assert card_key.set_code_string(assignment.card.key) == "a"

  // The other 3 copies fall through to bulk.
  let bulk = find_bucket(buckets, "Bulk")
  assert bulk.total_quantity == 3
}

// A first_per_printing rule over a printing owned as nonfoil-en and foil-de
// claims the nonfoil-en copy — on language alone (ADR 0013), since en decides
// before finish is consulted. Kept as the combined case; the per-step tests
// below are what actually pin the order.
pub fn first_per_printing_prefers_nonfoil_en_among_kinds_of_copy_test() {
  let nonfoil_en =
    card("a", "1", "Bolt", 1, "2010-01-01", "o1", rarity.Rare, "R")
  let foil_de =
    attrs.PlannedCard(
      ..card("a", "1", "Bolt", 1, "2010-01-01", "o1", rarity.Rare, "R"),
      finish: finish.Foil,
      language: language.De,
    )
  let cascade =
    RuleCascade(
      managed: [],
      rules: [
        rule(
          "r1",
          0,
          copy_selector.FirstCopyPerPrinting,
          "rarity >= rare",
          "Binder",
        ),
      ],
      bulk: bulk_spec.BulkSpec(location_name: "Bulk", sort_keys: []),
    )
  let buckets = rule_cascade.project(cascade, [nonfoil_en, foil_de], dict.new())

  let binder = find_bucket(buckets, "Binder")
  let assert [claimed] = binder.cards
  assert claimed.card.finish == finish.Nonfoil
  assert claimed.card.language == language.En

  // The foil-de copy is a distinct kind of the same printing, still unclaimed.
  let bulk = find_bucket(buckets, "Bulk")
  assert bulk.total_quantity == 1
  let assert [leftover] = bulk.cards
  assert leftover.card.finish == finish.Foil
  assert leftover.card.language == language.De
}

// The tests below isolate one claim-order step each. The test above varies
// finish and language together, so it passes under orderings that rank those two
// steps very differently — it can't pin either on its own.

fn copy_of(
  base: PlannedCard,
  finish_value: finish.Finish,
  language_value: language.Language,
) -> PlannedCard {
  attrs.PlannedCard(..base, finish: finish_value, language: language_value)
}

// The single copy a first-copy rule claims out of `cards`. Input order is
// deliberately not canonical order in the callers, so a test that passes is
// evidence the comparator did the work rather than the list order.
fn claimed_copy(
  cards: List(PlannedCard),
  selector: copy_selector.CopySelector,
) -> PlannedCard {
  let cascade =
    RuleCascade(
      managed: [],
      rules: [rule("r1", 0, selector, "rarity >= rare", "Binder")],
      bulk: bulk_spec.BulkSpec(location_name: "Bulk", sort_keys: []),
    )
  let buckets = rule_cascade.project(cascade, cards, dict.new())
  let assert [claimed] = find_bucket(buckets, "Binder").cards
  claimed.card
}

fn bolt(set_code: String, released_at: String) -> PlannedCard {
  card(set_code, "1", "Bolt", 1, released_at, "same", rarity.Rare, "R")
}

// Finish alone, within one printing: etched beats foil beats nonfoil.
pub fn first_per_printing_prefers_etched_over_foil_and_nonfoil_test() {
  let base = bolt("a", "2010-01-01")
  let claimed =
    claimed_copy(
      [
        copy_of(base, finish.Etched, language.En),
        copy_of(base, finish.Foil, language.En),
        copy_of(base, finish.Nonfoil, language.En),
      ],
      copy_selector.FirstCopyPerPrinting,
    )

  assert claimed.finish == finish.Etched
}

// Language alone, within one printing: English wins.
pub fn first_per_printing_prefers_en_over_other_languages_test() {
  let base = bolt("a", "2010-01-01")
  let claimed =
    claimed_copy(
      [
        copy_of(base, finish.Nonfoil, language.De),
        copy_of(base, finish.Nonfoil, language.En),
      ],
      copy_selector.FirstCopyPerPrinting,
    )

  assert claimed.language == language.En
}

// Across printings of one card, finish outranks release date: the newer foil is
// claimed even though an older printing is owned as a nonfoil.
pub fn first_per_oracle_finish_outranks_release_date_test() {
  let claimed =
    claimed_copy(
      [
        copy_of(bolt("b", "2010-01-01"), finish.Foil, language.En),
        copy_of(bolt("a", "1993-08-05"), finish.Nonfoil, language.En),
      ],
      copy_selector.FirstCopyPerOracle,
    )

  assert card_key.set_code_string(claimed.key) == "b"
  assert claimed.finish == finish.Foil
}

// Same for language, which outranks finish in turn: the newer English copy beats
// the older German one.
pub fn first_per_oracle_language_outranks_release_date_test() {
  let claimed =
    claimed_copy(
      [
        copy_of(bolt("b", "2010-01-01"), finish.Nonfoil, language.En),
        copy_of(bolt("a", "1993-08-05"), finish.Nonfoil, language.De),
      ],
      copy_selector.FirstCopyPerOracle,
    )

  assert card_key.set_code_string(claimed.key) == "b"
  assert claimed.language == language.En
}

// The deterministic tail: two printings alike in every earlier step fall back to
// set code, so the claimed copy doesn't depend on input order.
pub fn first_per_oracle_same_date_breaks_tie_on_set_code_test() {
  let claimed =
    claimed_copy(
      [bolt("b", "2010-01-01"), bolt("a", "2010-01-01")],
      copy_selector.FirstCopyPerOracle,
    )

  assert card_key.set_code_string(claimed.key) == "a"
}

// A card whose printing isn't in the catalog (no attributes) fails every
// attribute predicate and lands wholly in bulk.
pub fn catalog_unknown_card_falls_to_bulk_test() {
  let assert Ok(key) =
    card_key.from_user_input(set_code: "pxyz", collector_number: "1")
  let unknown =
    attrs.PlannedCard(
      key:,
      name: "Mystery Promo",
      quantity: 3,
      finish: finish.Nonfoil,
      language: language.En,
      released_at: None,
      set_released_at: None,
      oracle_id: None,
      rarity: None,
      color_identity: None,
      card_type: None,
      supertypes: None,
      cmc: None,
      is_token: None,
    )
  let buckets = rule_cascade.project(owner_cascade(), [unknown], dict.new())
  assert list.length(buckets) == 1
  let bulk = find_bucket(buckets, "Bulk")
  assert bulk.total_quantity == 3
}

// Empty collection -> no buckets.
pub fn empty_collection_yields_no_buckets_test() {
  assert rule_cascade.project(owner_cascade(), [], dict.new()) == []
}

// Conservation still holds when quantities and rarities vary widely.
pub fn conservation_across_generated_cases_test() {
  let quantities = [1, 2, 3, 4, 7, 12]
  let cases =
    list.map(quantities, fn(q) {
      [
        card("grn", "1", "A", q, "2018-10-05", "o1", rarity.Rare, "R"),
        card("dom", "2", "B", q, "2018-04-27", "o2", rarity.Common, "W"),
        card("grn", "3", "C", q, "2018-10-05", "o1", rarity.Rare, "R"),
      ]
    })
  assert list.all(cases, conservation_holds)
}

// Duplicate printing keys in the input pool their quantities: nothing is
// overwritten on intake and the remainder drains into bulk exactly once.
pub fn duplicate_printing_keys_conserve_quantity_test() {
  let cards = [
    card("grn", "173", "Guildmage", 2, "2018-10-05", "o1", rarity.Rare, "R"),
    card("grn", "173", "Guildmage", 3, "2018-10-05", "o1", rarity.Rare, "R"),
  ]
  assert conservation_holds(cards)

  // 5 copies: 1 to the set binder, 1 to the color binder, 3 to bulk.
  let buckets = rule_cascade.project(owner_cascade(), cards, dict.new())
  let bulk = find_bucket(buckets, "Bulk")
  assert bulk.total_quantity == 3
}

// A single all-copies rule claiming every card into one fixed location, laid
// out by the rule's sort keys.
fn shelf_cascade(sort_keys: List(sort_spec.SortKey)) -> RuleCascade {
  RuleCascade(
    managed: [],
    rules: [
      sorted_rule(
        "shelf",
        1,
        copy_selector.AllCopies,
        "rarity >= common",
        "Shelf",
        sort_keys,
      ),
    ],
    bulk: bulk_spec.BulkSpec("Bulk", []),
  )
}

// A rule laying its bucket out by name reorders cards away from the canonical
// (release-date) order they were claimed in.
pub fn rule_bucket_sorted_by_name_differs_from_canonical_test() {
  let cards = [
    card("aaa", "1", "Zebra", 1, "2000-01-01", "o1", rarity.Common, "R"),
    card("bbb", "2", "Apple", 1, "2001-01-01", "o2", rarity.Common, "R"),
  ]
  let shelf =
    find_bucket(
      rule_cascade.project(shelf_cascade([sort_spec.ByName]), cards, dict.new()),
      "Shelf",
    )
  assert list.map(shelf.cards, fn(a) { a.card.name }) == ["Apple", "Zebra"]
}

// Empty sort keys leave the canonical order (release date asc) untouched.
pub fn rule_bucket_empty_sort_keys_keep_canonical_order_test() {
  let cards = [
    card("aaa", "1", "Zebra", 1, "2000-01-01", "o1", rarity.Common, "R"),
    card("bbb", "2", "Apple", 1, "2001-01-01", "o2", rarity.Common, "R"),
  ]
  let shelf =
    find_bucket(
      rule_cascade.project(shelf_cascade([]), cards, dict.new()),
      "Shelf",
    )
  assert list.map(shelf.cards, fn(a) { a.card.name }) == ["Zebra", "Apple"]
}

// A template rule sorts each fanned-out bucket independently.
pub fn template_fan_out_buckets_sorted_independently_test() {
  let cascade =
    RuleCascade(
      managed: [],
      rules: [
        sorted_rule(
          "binders",
          1,
          copy_selector.AllCopies,
          "rarity >= common",
          "Binder {color_identity}",
          [sort_spec.ByName],
        ),
      ],
      bulk: bulk_spec.BulkSpec("Bulk", []),
    )
  let cards = [
    card("aaa", "1", "Zebra", 1, "2000-01-01", "o1", rarity.Common, "R"),
    card("bbb", "2", "Apple", 1, "2001-01-01", "o2", rarity.Common, "R"),
    card("ccc", "3", "Yak", 1, "2000-01-01", "o3", rarity.Common, "G"),
    card("ddd", "4", "Bear", 1, "2001-01-01", "o4", rarity.Common, "G"),
  ]
  let buckets = rule_cascade.project(cascade, cards, dict.new())
  let red = find_bucket(buckets, "Binder R")
  let green = find_bucket(buckets, "Binder G")
  assert list.map(red.cards, fn(a) { a.card.name }) == ["Apple", "Zebra"]
  assert list.map(green.cards, fn(a) { a.card.name }) == ["Bear", "Yak"]
}

// --- Semantic fan-out ordering -------------------------------------------

fn set_binder_cascade() -> RuleCascade {
  RuleCascade(
    managed: [],
    rules: [
      sorted_rule(
        "binders",
        1,
        copy_selector.AllCopies,
        "rarity >= common",
        "Binder {set_code}",
        [],
      ),
    ],
    bulk: bulk_spec.BulkSpec("Bulk", []),
  )
}

fn color_binder_cascade() -> RuleCascade {
  RuleCascade(
    managed: [],
    rules: [
      sorted_rule(
        "binders",
        1,
        copy_selector.AllCopies,
        "rarity >= common",
        "Binder {color_identity}",
        [],
      ),
    ],
    bulk: bulk_spec.BulkSpec("Bulk", []),
  )
}

fn type_binder_cascade() -> RuleCascade {
  RuleCascade(
    managed: [],
    rules: [
      sorted_rule(
        "binders",
        1,
        copy_selector.AllCopies,
        "rarity >= common",
        "Shelf {type}",
        [],
      ),
    ],
    bulk: bulk_spec.BulkSpec("Bulk", []),
  )
}

// {set_code} fan-out ordered by dict release date, not alphabetically.
// "zzz" (2000) precedes "aaa" (2010) by date even though "aaa" < "zzz" lexically.
pub fn set_fan_out_ordered_by_release_date_test() {
  let dates = set_dates([#("zzz", "2000-01-01"), #("aaa", "2010-01-01")])
  let cards = [
    card("zzz", "1", "Old Card", 1, "2000-01-01", "o1", rarity.Common, "R"),
    card("aaa", "2", "New Card", 1, "2010-01-01", "o2", rarity.Common, "R"),
  ]
  let buckets = rule_cascade.project(set_binder_cascade(), cards, dates)
  let names = list.map(buckets, fn(b) { b.location_name })
  assert names == ["Binder zzz", "Binder aaa"]
}

// When no dict entry exists, falls back to card's released_at.
pub fn set_fan_out_card_date_fallback_test() {
  let cards = [
    card("zzz", "1", "Old Card", 1, "2000-01-01", "o1", rarity.Common, "R"),
    card("aaa", "2", "New Card", 1, "2010-01-01", "o2", rarity.Common, "R"),
  ]
  // Empty dict → fallback to card.released_at (2000 < 2010 → zzz before aaa)
  let buckets = rule_cascade.project(set_binder_cascade(), cards, dict.new())
  let names = list.map(buckets, fn(b) { b.location_name })
  assert names == ["Binder zzz", "Binder aaa"]
}

// Dict takes priority over card.released_at when present and non-empty.
pub fn set_fan_out_dict_overrides_card_date_test() {
  // Card dates say zzz(2000) < aaa(2010), but dict reverses: zzz→2020, aaa→1990
  let dates = set_dates([#("zzz", "2020-01-01"), #("aaa", "1990-01-01")])
  let cards = [
    card("zzz", "1", "Old Card", 1, "2000-01-01", "o1", rarity.Common, "R"),
    card("aaa", "2", "New Card", 1, "2010-01-01", "o2", rarity.Common, "R"),
  ]
  let buckets = rule_cascade.project(set_binder_cascade(), cards, dates)
  let names = list.map(buckets, fn(b) { b.location_name })
  // aaa (1990) now precedes zzz (2020)
  assert names == ["Binder aaa", "Binder zzz"]
}

// The card-date fallback takes the minimum non-empty released_at among the
// bucket's cards — a date-less card (which is canonically first and would be
// the bucket witness) must not drag the bucket's date down to "unknown".
pub fn set_fan_out_fallback_skips_empty_card_dates_test() {
  let cards = [
    // "zzz" bucket: one date-less card + one dated 2015 → bucket date 2015
    card("zzz", "1", "Dateless", 1, "", "o1", rarity.Common, "R"),
    card("zzz", "2", "Dated Late", 1, "2015-01-01", "o2", rarity.Common, "R"),
    card("aaa", "3", "Dated Early", 1, "2010-01-01", "o3", rarity.Common, "R"),
  ]
  let buckets = rule_cascade.project(set_binder_cascade(), cards, dict.new())
  let names = list.map(buckets, fn(b) { b.location_name })
  // aaa (2010) before zzz (2015); witness-date semantics would put zzz ("")
  // first instead.
  assert names == ["Binder aaa", "Binder zzz"]
}

// Mixed sources compare against each other: one set's date from the dict, the
// other falling back to its card date.
pub fn set_fan_out_mixed_dict_and_fallback_test() {
  // "zzz" only in the dict (2005) — its card date is empty, so the dict is the
  // sole source; "aaa" absent from the dict → card date (2010).
  let dates = set_dates([#("zzz", "2005-01-01")])
  let cards = [
    card("zzz", "1", "Dict Card", 1, "", "o1", rarity.Common, "R"),
    card("aaa", "2", "Fallback Card", 1, "2010-01-01", "o2", rarity.Common, "R"),
  ]
  let buckets = rule_cascade.project(set_binder_cascade(), cards, dates)
  let names = list.map(buckets, fn(b) { b.location_name })
  assert names == ["Binder zzz", "Binder aaa"]
}

// Same date → alphabetical set_code tie-break.
pub fn set_fan_out_same_date_alphabetical_tiebreak_test() {
  let dates = set_dates([#("bbb", "2000-01-01"), #("aaa", "2000-01-01")])
  let cards = [
    card("bbb", "1", "B Card", 1, "2000-01-01", "o1", rarity.Common, "R"),
    card("aaa", "2", "A Card", 1, "2000-01-01", "o2", rarity.Common, "R"),
  ]
  let buckets = rule_cascade.project(set_binder_cascade(), cards, dates)
  let names = list.map(buckets, fn(b) { b.location_name })
  assert names == ["Binder aaa", "Binder bbb"]
}

// {color_identity} fan-out: WUBRG then multicolor then colorless.
// Colorless ("") would sort first alphabetically but last by WUBRG rank.
pub fn color_fan_out_wubrg_order_test() {
  let cards = [
    card("a", "1", "Card W", 1, "2000-01-01", "o1", rarity.Common, "W"),
    card("b", "2", "Card B", 1, "2000-01-01", "o2", rarity.Common, "B"),
    card("c", "3", "Card G", 1, "2000-01-01", "o3", rarity.Common, "G"),
    card("d", "4", "Card R", 1, "2000-01-01", "o4", rarity.Common, "R"),
    card("e", "5", "Card U", 1, "2000-01-01", "o5", rarity.Common, "U"),
    card("f", "6", "Colorless", 1, "2000-01-01", "o6", rarity.Common, ""),
  ]
  let buckets = rule_cascade.project(color_binder_cascade(), cards, dict.new())
  let names = list.map(buckets, fn(b) { b.location_name })
  // W < U < B < R < G (single colors); Colorless last.
  // Alphabetically "Binder Colorless" would sort before all (C < G, R, U, W, B)
  // which shows the WUBRG ordering differs from alphabetical.
  assert names
    == [
      "Binder W",
      "Binder U",
      "Binder B",
      "Binder R",
      "Binder G",
      "Binder Colorless",
    ]
}

// {type} fan-out: type rank order, not alphabetical.
// Land (rank 0) sorts before Artifact (rank 2), but alphabetically
// "artifact" < "land" — so rank ordering reverses the alphabetical default.
pub fn type_fan_out_rank_order_test() {
  let make_typed = fn(set_code, cn, card_type) {
    let assert Ok(key) =
      card_key.from_user_input(set_code:, collector_number: cn)
    attrs.PlannedCard(
      key:,
      name: set_code,
      quantity: 1,
      finish: finish.Nonfoil,
      language: language.En,
      released_at: date("2000-01-01"),
      set_released_at: None,
      oracle_id: option.from_result(oracle_id.new("o-" <> set_code)),
      rarity: Some(rarity.Common),
      color_identity: None,
      card_type: Some(card_type),
      supertypes: Some([]),
      cmc: None,
      is_token: None,
    )
  }
  let land = make_typed("aaa", "1", attrs.Land)
  let artifact = make_typed("bbb", "2", attrs.Artifact)
  let buckets =
    rule_cascade.project(type_binder_cascade(), [land, artifact], dict.new())
  let names = list.map(buckets, fn(b) { b.location_name })
  // Rank: land (0) < artifact (2) → "Shelf land" first.
  // Alphabetical would give "Shelf artifact" first (a < l).
  assert names == ["Shelf land", "Shelf artifact"]
}

// No bucket ever carries a negative total.
pub fn no_negative_totals_test() {
  let cards = [
    card("grn", "173", "Guildmage", 4, "2018-10-05", "o1", rarity.Rare, "R"),
    card("m19", "5", "Common Card", 3, "2018-07-13", "o2", rarity.Common, "U"),
  ]
  let buckets = rule_cascade.project(owner_cascade(), cards, dict.new())
  assert list.all(buckets, fn(b) { b.total_quantity >= 0 })
  assert list.all(buckets, fn(b) { list.all(b.cards, fn(a) { a.quantity > 0 }) })
}

// --- Set-family fan-out ---------------------------------------------------

fn family_binder_cascade(sort_keys: List(sort_spec.SortKey)) -> RuleCascade {
  RuleCascade(
    managed: [],
    rules: [
      sorted_rule(
        "binders",
        1,
        copy_selector.AllCopies,
        "rarity >= common",
        "Binder {set_family}",
        sort_keys,
      ),
    ],
    bulk: bulk_spec.BulkSpec("Bulk", []),
  )
}

// A parent set and its child (token) set collapse into one family bucket, named
// for the root, with the root card first and the child card after.
pub fn family_parent_and_child_merge_into_one_bucket_test() {
  let sets =
    build_index([
      #("grn", "2018-10-05", None),
      #("tgrn", "2018-10-05", Some("grn")),
    ])
  let cards = [
    card("grn", "173", "Guildmage", 1, "2018-10-05", "o1", rarity.Common, "R"),
    card("tgrn", "1", "Saproling", 1, "2018-10-05", "o2", rarity.Common, "G"),
  ]
  let buckets = rule_cascade.project(family_binder_cascade([]), cards, sets)
  assert list.length(buckets) == 1
  let bucket = find_bucket(buckets, "Binder grn")
  assert bucket.total_quantity == 2
  assert list.map(bucket.cards, fn(a) { card_key.set_code_string(a.card.key) })
    == ["grn", "tgrn"]
}

// Root-set cards stay first even when the rule's sort keys would interleave the
// child ahead of the root (root name sorts after the token name).
pub fn family_root_first_beats_sort_keys_test() {
  let sets =
    build_index([
      #("grn", "2018-10-05", None),
      #("tgrn", "2018-10-05", Some("grn")),
    ])
  let cards = [
    card("grn", "173", "Zzz Root", 1, "2018-10-05", "o1", rarity.Common, "R"),
    card("tgrn", "1", "Aaa Token", 1, "2018-10-05", "o2", rarity.Common, "G"),
  ]
  let buckets =
    rule_cascade.project(family_binder_cascade([sort_spec.ByName]), cards, sets)
  let bucket = find_bucket(buckets, "Binder grn")
  // Name sort alone would put "Aaa Token" first; family segregation keeps the
  // root ("Zzz Root") ahead.
  assert list.map(bucket.cards, fn(a) { a.card.name })
    == ["Zzz Root", "Aaa Token"]
}

// Two child sets within a family order by their own release date, then set code,
// after the root card.
pub fn family_children_order_by_date_then_code_test() {
  let sets =
    build_index([
      #("grn", "2018-10-05", None),
      #("pgrn", "2018-11-01", Some("grn")),
      #("tgrn", "2018-09-01", Some("grn")),
    ])
  let cards = [
    card("grn", "173", "Root", 1, "2018-10-05", "o0", rarity.Common, "R"),
    card("pgrn", "1", "Promo", 1, "2018-11-01", "o1", rarity.Common, "R"),
    card("tgrn", "1", "Token", 1, "2018-09-01", "o2", rarity.Common, "G"),
  ]
  let buckets = rule_cascade.project(family_binder_cascade([]), cards, sets)
  let bucket = find_bucket(buckets, "Binder grn")
  // Root first, then children oldest-first: tgrn (2018-09) before pgrn (2018-11).
  assert list.map(bucket.cards, fn(a) { card_key.set_code_string(a.card.key) })
    == ["grn", "tgrn", "pgrn"]
}

// Two family buckets cross-sort by their root's release date from the index —
// even when no root-set card is owned and the owned tokens' dates disagree.
pub fn family_buckets_cross_sort_by_root_date_test() {
  let sets =
    build_index([
      #("old", "2000-01-01", None),
      // Token dates deliberately reverse the root order, to prove the bucket
      // dates off the root via the index, not off the owned token cards.
      #("told", "2011-01-01", Some("old")),
      #("new", "2010-01-01", None),
      #("tnew", "2001-01-01", Some("new")),
    ])
  let cards = [
    card("tnew", "1", "New Token", 1, "2001-01-01", "o1", rarity.Common, "R"),
    card("told", "2", "Old Token", 1, "2011-01-01", "o2", rarity.Common, "R"),
  ]
  let buckets = rule_cascade.project(family_binder_cascade([]), cards, sets)
  let names = list.map(buckets, fn(b) { b.location_name })
  assert names == ["Binder old", "Binder new"]
}

// `copies` of a card in Guilds of Ravnica ("grn") or its token set ("tgrn").
fn guilds_card(
  set_code: String,
  collector_number: String,
  name: String,
  copies: Int,
) -> PlannedCard {
  card(
    set_code,
    collector_number,
    name,
    copies,
    "2018-10-05",
    "o-" <> set_code <> collector_number,
    rarity.Common,
    "R",
  )
}

fn guilds_family() -> set_index.SetIndex {
  build_index([
    #("grn", "2018-10-05", None),
    #("tgrn", "2018-10-05", Some("grn")),
  ])
}

fn set_part(code: String) -> sort_section.SectionPart {
  sort_section.SectionPart(sort_spec.BySetCode, code, code)
}

fn name_part(first: String, last: String) -> sort_section.SectionPart {
  sort_section.SectionPart(sort_spec.ByName, first, last)
}

// #211: a family binder is sorted by set before the rule's own keys, so its
// names restart in every set. Without the set in the label the same divider
// appears once per set.
pub fn family_sections_name_their_set_test() {
  // Arrange
  let cards = [
    guilds_card("grn", "1", "Assassin", 20),
    guilds_card("grn", "2", "Zealot", 20),
    guilds_card("tgrn", "1", "Angel", 20),
    guilds_card("tgrn", "2", "Zombie", 20),
  ]

  // Act
  let buckets =
    rule_cascade.project(
      family_binder_cascade([sort_spec.ByName]),
      cards,
      guilds_family(),
    )

  // Assert
  assert find_bucket(buckets, "Binder grn").sections
    == [
      sort_section.Section([set_part("grn"), name_part("A", "A")], 20),
      sort_section.Section([set_part("grn"), name_part("Z", "Z")], 20),
      sort_section.Section([set_part("tgrn"), name_part("A", "A")], 20),
      sort_section.Section([set_part("tgrn"), name_part("Z", "Z")], 20),
    ]
}

// Merging a small set into the next one would bring the restarted names back,
// so it stays a section of its own however few copies it has.
pub fn family_set_too_small_for_a_section_still_gets_its_own_test() {
  // Arrange
  let cards = [
    guilds_card("grn", "1", "Assassin", 2),
    guilds_card("grn", "2", "Zealot", 2),
    guilds_card("tgrn", "1", "Angel", 3),
  ]

  // Act
  let buckets =
    rule_cascade.project(
      family_binder_cascade([sort_spec.ByName]),
      cards,
      guilds_family(),
    )

  // Assert
  assert find_bucket(buckets, "Binder grn").sections
    == [
      sort_section.Section([set_part("grn")], 4),
      sort_section.Section([set_part("tgrn")], 3),
    ]
}

// The set tells nothing apart while the binder holds only one.
pub fn family_sections_leave_out_the_only_set_test() {
  // Arrange
  let cards = [
    guilds_card("grn", "1", "Assassin", 20),
    guilds_card("grn", "2", "Zealot", 20),
  ]

  // Act
  let buckets =
    rule_cascade.project(
      family_binder_cascade([sort_spec.ByName]),
      cards,
      guilds_family(),
    )

  // Assert
  assert find_bucket(buckets, "Binder grn").sections
    == [
      sort_section.Section([name_part("A", "A")], 20),
      sort_section.Section([name_part("Z", "Z")], 20),
    ]
}

// A set absent from the index is its own family, landing in its own bucket.
pub fn family_unknown_set_is_own_bucket_test() {
  let cards = [
    card("xyz", "1", "Mystery", 1, "2005-01-01", "o1", rarity.Common, "R"),
  ]
  let buckets =
    rule_cascade.project(family_binder_cascade([]), cards, dict.new())
  let bucket = find_bucket(buckets, "Binder xyz")
  assert bucket.total_quantity == 1
}

// --- Language clause (#112) ------------------------------------------------

// A `language != en` rule claims every non-English copy into its own
// location, leaving bulk with none of them — the issue's acceptance case for
// routing non-English copies to a dedicated binder.
// `type = land and supertype = basic` / `type = land and supertype != basic`
// partition every land into exactly one of the two buckets, none in bulk —
// the issue's headline acceptance case (#115).
pub fn supertype_basic_and_nonbasic_partition_lands_test() {
  let cascade =
    RuleCascade(
      managed: [],
      rules: [
        rule(
          "r1",
          1,
          copy_selector.AllCopies,
          "type = land and supertype = basic",
          "Basics",
        ),
        rule(
          "r2",
          2,
          copy_selector.AllCopies,
          "type = land and supertype != basic",
          "Nonbasic lands",
        ),
      ],
      bulk: bulk_spec.BulkSpec("Bulk", []),
    )
  // Distinct printings (the remaining-copies pool is keyed on printing +
  // finish + language, ADR 0010) — a shared key here would merge these
  // quantities before the predicate ever runs.
  let plains =
    attrs.PlannedCard(
      ..card("x", "1", "Plains", 1, "2010-01-01", "o1", rarity.Common, "R"),
      card_type: Some(attrs.Land),
      supertypes: Some([attrs.Basic]),
    )
  let snow_wastes =
    attrs.PlannedCard(
      ..card("x", "2", "Snow Wastes", 1, "2010-01-01", "o2", rarity.Common, "R"),
      card_type: Some(attrs.Land),
      supertypes: Some([attrs.Basic, attrs.Snow]),
    )
  let gate =
    attrs.PlannedCard(
      ..card("x", "3", "Gate", 1, "2010-01-01", "o3", rarity.Common, "R"),
      card_type: Some(attrs.Land),
      supertypes: Some([]),
    )
  let creature =
    attrs.PlannedCard(
      ..card("x", "4", "Bear", 1, "2010-01-01", "o4", rarity.Common, "R"),
      card_type: Some(attrs.Creature),
      supertypes: Some([]),
    )
  let cards = [plains, snow_wastes, gate, creature]
  let buckets = rule_cascade.project(cascade, cards, dict.new())

  let basics = find_bucket(buckets, "Basics")
  assert basics.total_quantity == 2

  let nonbasic_lands = find_bucket(buckets, "Nonbasic lands")
  assert nonbasic_lands.total_quantity == 1

  let bulk = find_bucket(buckets, "Bulk")
  assert bulk.total_quantity == 1
  assert list.all(bulk.cards, fn(a) { a.card.card_type == Some(attrs.Creature) })
}

pub fn language_not_eq_claims_every_non_english_copy_test() {
  let cascade =
    RuleCascade(
      managed: [],
      rules: [
        rule(
          "r1",
          1,
          copy_selector.AllCopies,
          "language != en",
          "Other languages",
        ),
      ],
      bulk: bulk_spec.BulkSpec("Bulk", []),
    )
  let cards = [
    card("a", "1", "Bolt", 1, "2010-01-01", "o1", rarity.Common, "R"),
    copy_of(bolt("b", "2010-01-01"), finish.Nonfoil, language.De),
    copy_of(bolt("c", "2010-01-01"), finish.Nonfoil, language.Ja),
  ]
  let buckets = rule_cascade.project(cascade, cards, dict.new())

  let other_languages = find_bucket(buckets, "Other languages")
  assert other_languages.total_quantity == 2
  assert list.all(other_languages.cards, fn(a) {
    a.card.language != language.En
  })

  let bulk = find_bucket(buckets, "Bulk")
  assert bulk.total_quantity == 1
  assert list.all(bulk.cards, fn(a) { a.card.language == language.En })
}

// A rule bucket's sections come from the rule's own sort_keys, not the
// bulk spec's (#138).
pub fn rule_bucket_sections_use_rule_sort_keys_test() {
  let cards = [
    card("aaa", "1", "Counterspell", 20, "2000-01-01", "o1", rarity.Common, "U"),
    card("bbb", "2", "Shock", 20, "2000-01-01", "o2", rarity.Common, "R"),
  ]
  let shelf =
    find_bucket(
      rule_cascade.project(
        shelf_cascade([sort_spec.ByColorIdentity]),
        cards,
        dict.new(),
      ),
      "Shelf",
    )
  assert list.map(shelf.sections, fn(s) { s.parts })
    == [
      [sort_section.SectionPart(sort_spec.ByColorIdentity, "U", "U")],
      [sort_section.SectionPart(sort_spec.ByColorIdentity, "R", "R")],
    ]
  assert list.map(shelf.sections, fn(s) { s.card_count }) == [20, 20]
}

// The bulk bucket's sections come from the bulk spec's sort_keys, distinct
// from any rule's (#138) — here a rule that claims nothing, so every card
// falls through to bulk.
pub fn bulk_bucket_sections_use_bulk_sort_keys_test() {
  let cascade =
    RuleCascade(
      managed: [],
      rules: [
        rule("r1", 1, copy_selector.AllCopies, "rarity in (mythic)", "Vault"),
      ],
      bulk: bulk_spec.BulkSpec("Bulk", [sort_spec.ByCardType]),
    )
  let cards = [
    card("aaa", "1", "Shock", 20, "2000-01-01", "o1", rarity.Common, "R"),
    attrs.PlannedCard(
      ..card("bbb", "2", "Forest", 20, "2000-01-01", "o2", rarity.Common, "G"),
      card_type: Some(attrs.Land),
    ),
  ]
  let bulk =
    find_bucket(rule_cascade.project(cascade, cards, dict.new()), "Bulk")
  assert list.map(bulk.sections, fn(s) { s.parts })
    == [
      [sort_section.SectionPart(sort_spec.ByCardType, "land", "land")],
      [sort_section.SectionPart(sort_spec.ByCardType, "creature", "creature")],
    ]
  assert list.map(bulk.sections, fn(s) { s.card_count }) == [20, 20]
}

// --- Managed locations (#122, ADR 0022) -----------------------------------

fn copy_key_of(card: PlannedCard) -> copy_key.CopyKey {
  copy_key.from_parts(
    card_key: card.key,
    finish: card.finish,
    language: card.language,
  )
}

fn deck_of(
  id: String,
  name: String,
  members: List(#(copy_key.CopyKey, Int)),
) -> managed_location.ManagedLocation {
  managed_location.ManagedLocation(
    id:,
    name:,
    kind: managed_location.Deck,
    members: dict.from_list(members),
  )
}

fn lea_binder_cascade(
  managed: List(managed_location.ManagedLocation),
) -> RuleCascade {
  RuleCascade(
    managed:,
    rules: [rule("r1", 0, copy_selector.AllCopies, "set_code = lea", "Binder")],
    bulk: bulk_spec.BulkSpec(location_name: "Bulk", sort_keys: []),
  )
}

fn red_card(quantity: Int) -> PlannedCard {
  card(
    "lea",
    "161",
    "Lightning Bolt",
    quantity,
    "1993-08-05",
    "",
    rarity.Common,
    "R",
  )
}

fn summary(
  buckets: List(rule_cascade.LocationBucket),
) -> List(#(String, Int, List(#(copy_key.CopyKey, Int)))) {
  list.map(buckets, fn(bucket) {
    #(bucket.location_name, bucket.total_quantity, bucket.shortfall)
  })
}

pub fn a_deck_takes_its_copies_before_any_rule_test() {
  let cards = [red_card(3)]
  let cascade =
    lea_binder_cascade([
      deck_of("d1", "Mono-Red", [#(copy_key_of(red_card(0)), 2)]),
    ])

  let buckets = rule_cascade.project(cascade, cards, set_dates([]))

  assert summary(buckets) == [#("Mono-Red", 2, []), #("Binder", 1, [])]
  let assert [deck_bucket, ..] = buckets
  assert deck_bucket.location == location_ref.Managed("d1")
  assert deck_bucket.rule_id == None
}

// Quantity conservation holds with a deck in play: every owned copy lands in
// exactly one location, and a shortfall is never counted as a placed copy.
pub fn quantity_is_conserved_with_a_deck_in_play_test() {
  let cards = [
    red_card(3),
    card("m11", "1", "Other", 2, "", "", rarity.Common, "W"),
  ]
  let cascade =
    lea_binder_cascade([
      deck_of("d1", "Mono-Red", [#(copy_key_of(red_card(0)), 5)]),
    ])

  let buckets = rule_cascade.project(cascade, cards, set_dates([]))
  let placed = list.fold(buckets, 0, fn(sum, b) { sum + b.total_quantity })

  assert placed == 5
}

pub fn a_deck_owning_fewer_than_its_membership_reports_a_shortfall_test() {
  let cards = [red_card(1)]
  let key = copy_key_of(red_card(0))
  let cascade = lea_binder_cascade([deck_of("d1", "Mono-Red", [#(key, 3)])])

  let buckets = rule_cascade.project(cascade, cards, set_dates([]))

  assert summary(buckets) == [#("Mono-Red", 1, [#(key, 2)])]
}

pub fn a_member_the_collection_doesnt_own_at_all_is_all_shortfall_test() {
  let key = copy_key_of(red_card(0))
  let cascade = lea_binder_cascade([deck_of("d1", "Mono-Red", [#(key, 1)])])

  let buckets = rule_cascade.project(cascade, [], set_dates([]))

  assert summary(buckets) == [#("Mono-Red", 0, [#(key, 1)])]
}

// ADR 0022's tie-break: the deck whose name sorts first gets a scarce copy,
// regardless of the order the locations arrive in.
pub fn a_scarce_copy_goes_to_the_deck_whose_name_sorts_first_test() {
  let key = copy_key_of(red_card(0))
  let cascade =
    lea_binder_cascade([
      deck_of("d2", "Burn", [#(key, 1)]),
      deck_of("d1", "Aggro", [#(key, 1)]),
    ])

  let buckets = rule_cascade.project(cascade, [red_card(1)], set_dates([]))

  assert summary(buckets) == [#("Aggro", 1, []), #("Burn", 0, [#(key, 1)])]
}

pub fn an_empty_deck_still_gets_a_bucket_test() {
  let cascade = lea_binder_cascade([deck_of("d1", "Mono-Red", [])])

  let buckets = rule_cascade.project(cascade, [red_card(2)], set_dates([]))

  assert summary(buckets) == [#("Mono-Red", 0, []), #("Binder", 2, [])]
}
