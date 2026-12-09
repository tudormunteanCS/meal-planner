import * as z from 'zod';

import { storeById, type StoreId } from './stores';

/**
 * Filtrele trimise API-ului, validate cu Zod înainte de request. Aceleași reguli ca
 * backend/app/filters.py (Pydantic): o valoare care pică aici ar primi oricum 422 de la server,
 * dar așa eroarea se vede local, cu câmpul vinovat, fără drum până la backend.
 */

/** catalog.store_chain.code: `lidl_ro`. */
export const storeCodeSchema = z
  .string()
  .trim()
  .min(2)
  .max(32)
  .regex(/^[a-z][a-z0-9_]*$/, 'Codul magazinului are doar litere mici, cifre și „_”.');

/** planner.recipe.slug: `ciorba-de-perisoare`. */
export const recipeSlugSchema = z
  .string()
  .trim()
  .min(1)
  .max(80)
  .regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/, 'Slug de rețetă invalid.');

export const MAX_RECIPES_PER_REQUEST = 50;

/** strictObject: o cheie necunoscută e o greșeală (backend-ul o refuză și el, extra="forbid"). */
export const recipeFiltersSchema = z.strictObject({
  store: storeCodeSchema,
});

export const shoppingListFiltersSchema = z.strictObject({
  ...recipeFiltersSchema.shape,
  recipes: z.array(recipeSlugSchema).min(1).max(MAX_RECIPES_PER_REQUEST).optional(),
  include_pantry: z.boolean().optional(),
});

export type RecipeFilters = z.infer<typeof recipeFiltersSchema>;
export type ShoppingListFilters = z.infer<typeof shoppingListFiltersSchema>;

type QueryParams = Record<string, string | boolean | undefined>;

/** Filtrele au picat validarea: o greșeală în aplicație, nu în rețea (vezi ErrorState). */
export class InvalidFiltersError extends Error {
  readonly issues: z.core.$ZodIssue[];

  constructor(issues: z.core.$ZodIssue[]) {
    super(`Filtre invalide: ${z.prettifyError(new z.ZodError(issues))}`);
    this.name = 'InvalidFiltersError';
    this.issues = issues;
  }
}

function validate<T>(schema: z.ZodType<T>, value: unknown): T {
  const result = schema.safeParse(value);
  if (!result.success) throw new InvalidFiltersError(result.error.issues);
  return result.data;
}

/** Validează și transformă în query string pentru GET /recipes. */
export function recipesQueryParams(filters: RecipeFilters): QueryParams {
  return validate(recipeFiltersSchema, filters);
}

/** Validează și transformă în query string pentru GET /shopping-list (rețetele ca `a,b`). */
export function shoppingListQueryParams(filters: ShoppingListFilters): QueryParams {
  const { recipes, ...rest } = validate(shoppingListFiltersSchema, filters);
  return { ...rest, recipes: recipes?.join(',') };
}

/**
 * Lanțurile cu catalog importat în bază (catalog.store_chain). Deocamdată doar Lidl: pentru ORICE
 * magazin ales (și înainte de alegere, la lansare) cerem rețetele și prețurile Lidl. Când se importă
 * alt lanț, codul lui intră aici și magazinul ales începe să conteze, fără alte schimbări.
 */
const CHAINS_WITH_CATALOG: readonly string[] = ['lidl_ro'];
const FALLBACK_CHAIN = 'lidl_ro';

export function catalogStoreCode(store: StoreId | null): string {
  const chain = storeById(store)?.chainCode;
  return chain && CHAINS_WITH_CATALOG.includes(chain) ? chain : FALLBACK_CHAIN;
}

/** Filtrele de rețete care decurg din alegerile utilizatorului în configurare. */
export function recipeFiltersFor(store: StoreId | null): RecipeFilters {
  return { store: catalogStoreCode(store) };
}
