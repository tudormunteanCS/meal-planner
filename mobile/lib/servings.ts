/**
 * Porții alese pe rețetă, aplicate doar în aplicație.
 *
 * API-ul întoarce rețetele la porțiile planului (filtrul `servings` = persoane × mese dintr-o rețetă).
 * Utilizatorul poate schimba porțiile unei rețete din pagina ei (plan.recipeServings); de aici:
 *   - scaleRecipe: rețeta la alte porții (cantități, costuri), aplicată în `select`-ul cererii de rețete,
 *     deci Planul, cardurile, pagina rețetei și nutriția o primesc fără cereri noi;
 *   - servingsGroups + mergeShoppingLists: lista de cumpărături se cere pe grupuri de rețete cu aceleași
 *     porții (GET /shopping-list?recipes=…&servings=…, parametri existenți) și se combină aici.
 *
 * Fără import-uri de runtime: se poate verifica direct cu node (type stripping).
 */

import type { NeededItem, Recipe, ShoppingItem, ShoppingList } from './types';

const round2 = (value: number) => Math.round(value * 100) / 100;

/**
 * Rețeta la `servings` porții. Cantitățile și costurile sunt liniare în porții, ca în backend
 * (queries._SCALE); costul și nutriția pe porție rămân. display_text („2 linguri”) e scris pentru
 * cantitatea din bază, deci la alt număr de porții dispare și se afișează cantitatea scalată.
 */
export function scaleRecipe(recipe: Recipe, servings: number): Recipe {
  if (servings === recipe.servings || recipe.servings <= 0) return recipe;
  const k = servings / recipe.servings;
  const scale = (value: number | null) => (value == null ? null : round2(value * k));
  return {
    ...recipe,
    servings,
    estimated_cost_ron: scale(recipe.estimated_cost_ron),
    ingredients: recipe.ingredients.map((ing) => ({
      ...ing,
      quantity: round2(ing.quantity * k),
      estimated_cost_ron: scale(ing.estimated_cost_ron),
      display_text: null,
    })),
  };
}

/** Rețetele grupate după porții, pentru câte o cerere de listă de cumpărături pe grup. */
export function servingsGroups(recipes: readonly Recipe[]): { servings: number; recipes: string[] }[] {
  const bySize = new Map<number, string[]>();
  for (const r of recipes) bySize.set(r.servings, [...(bySize.get(r.servings) ?? []), r.slug]);
  return [...bySize.entries()]
    .sort(([a], [b]) => a - b)
    .map(([servings, slugs]) => ({ servings, recipes: [...slugs].sort() }));
}

const union = (lists: string[][]) => [...new Set(lists.flat())].sort();

function sumNeeded(items: readonly { needed_quantity: number | null }[]): number | null {
  if (items.some((i) => i.needed_quantity == null)) return null;
  return items.reduce((sum, i) => sum + (i.needed_quantity ?? 0), 0);
}

/**
 * Ce se cumpără pentru `needed` cu produsul ales într-una din listele parțiale. Pachetul și prețul lui
 * se deduc din cumpărătura de acolo (buy_quantity / packs, cost / packs); ca backend/app/units.py:
 * pachete întregi (cel puțin unul), iar produsele la kilogram la cantitatea exactă.
 */
function repurchase(item: ShoppingItem, needed: number): ShoppingItem {
  if (item.packs != null && item.packs > 0) {
    const packSize = item.buy_quantity / item.packs;
    const packPrice = item.cost_ron / item.packs;
    const packs = Math.max(1, Math.ceil(needed / packSize - 1e-4));
    return { ...item, packs, buy_quantity: packs * packSize, cost_ron: round2(packs * packPrice) };
  }
  const unitPrice = item.buy_quantity > 0 ? item.cost_ron / item.buy_quantity : 0;
  return { ...item, packs: null, buy_quantity: needed, cost_ron: round2(needed * unitPrice) };
}

type Bought = { item: ShoppingItem; category: string };

/**
 * Un ingredient cumpărat în mai multe liste parțiale: cantitatea totală, cumpărată cu cel mai ieftin
 * dintre produsele alese de backend în ele sau în lista de referință (`extra`). Restul produselor
 * magazinului nu se văd de aici, de aceea referința: aceleași rețete la porțiile cele mai mari, unde
 * backend-ul alege ambalajele potrivite pentru cantități mari (ex. usturoi 250 g, nu 2 × 150 g).
 */
function mergeBought(entries: Bought[], extra: Bought[]): Bought {
  const needed = entries.reduce((sum, e) => sum + e.item.needed_quantity, 0);
  const usedIn = union(entries.map((e) => e.item.used_in));
  const options = [...entries, ...extra].map((e) => ({
    category: e.category,
    item: { ...repurchase(e.item, needed), needed_quantity: needed, used_in: usedIn },
  }));
  return options.reduce((best, o) =>
    o.item.cost_ron < best.item.cost_ron ||
    (o.item.cost_ron === best.item.cost_ron && o.item.buy_quantity < best.item.buy_quantity)
      ? o
      : best,
  );
}

function mergeNeeded(lists: NeededItem[][]): NeededItem[] {
  const bySlug = new Map<string, NeededItem[]>();
  for (const item of lists.flat()) bySlug.set(item.ingredient_slug, [...(bySlug.get(item.ingredient_slug) ?? []), item]);
  return [...bySlug.values()]
    .map((items) => ({ ...items[0], needed_quantity: sumNeeded(items), used_in: union(items.map((i) => i.used_in)) }))
    .sort((a, b) => a.name.localeCompare(b.name, 'ro'));
}

function boughtBySlug(lists: readonly ShoppingList[]): Map<string, Bought[]> {
  const bought = new Map<string, Bought[]>();
  for (const list of lists)
    for (const group of list.groups)
      for (const item of group.items)
        bought.set(item.ingredient_slug, [...(bought.get(item.ingredient_slug) ?? []), { item, category: group.category }]);
  return bought;
}

/**
 * O singură listă din listele parțiale (câte una pe grup de porții), ca și cum ar fi venit din API.
 * `reference`: lista acelorași rețete la alte porții, folosită doar ca sursă de produse, nu de cantități.
 */
export function mergeShoppingLists(lists: readonly ShoppingList[], reference?: ShoppingList): ShoppingList {
  if (lists.length === 1) return lists[0];

  const bought = boughtBySlug(lists);
  const referenceProducts = boughtBySlug(reference ? [reference] : []);

  const byCategory = new Map<string, ShoppingItem[]>();
  for (const [slug, entries] of bought) {
    const { item, category } = mergeBought(entries, referenceProducts.get(slug) ?? []);
    byCategory.set(category, [...(byCategory.get(category) ?? []), item]);
  }
  const groups = [...byCategory.entries()]
    .sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0)) // ca sorted() din backend
    .map(([category, items]) => ({ category, items: items.sort((a, b) => a.name.localeCompare(b.name, 'ro')) }));

  return {
    recipes: union(lists.map((l) => l.recipes)),
    total_cost_ron: round2(groups.reduce((sum, g) => sum + g.items.reduce((s, i) => s + i.cost_ron, 0), 0)),
    groups,
    pantry: mergeNeeded(lists.map((l) => l.pantry)),
    unavailable: mergeNeeded(lists.map((l) => l.unavailable)),
  };
}
