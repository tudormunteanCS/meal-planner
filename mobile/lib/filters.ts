import * as z from 'zod';

import {
  DAYS_IN_WEEK,
  MAX_MEALS_PER_RECIPE,
  MAX_PEOPLE,
  MEALS_PER_DAY,
  recipesPerWeekOf,
  servingsPerRecipeOf,
  type SetupPlan,
} from './setup/SetupPlanProvider';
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

/**
 * Câte rețete poate avea planul: toată săptămâna la o masă dintr-o rețetă, 7 × 2 = 14. E și maximul
 * pasului „Săptămâna” (app/setup/recipes.tsx) și MAX_RECIPES_PER_PLAN din backend/app/filters.py.
 */
export const MAX_RECIPES_PER_PLAN = DAYS_IN_WEEK * MEALS_PER_DAY;

/** Câte rețete în plan: întreg, 1–MAX_RECIPES_PER_PLAN (backend: RecipeCount). */
export const recipeCountSchema = z
  .number()
  .int('Numărul de rețete trebuie să fie întreg.')
  .min(1, 'Planul are cel puțin o rețetă.')
  .max(MAX_RECIPES_PER_PLAN, `Planul are cel mult ${MAX_RECIPES_PER_PLAN} rețete.`);

/**
 * Câte porții poate avea o rețetă: persoane × mese dintr-o rețetă, la maximul pasului „Porții”, 10 × 10.
 * Același maxim ca MAX_SERVINGS_PER_RECIPE din backend/app/filters.py.
 */
export const MAX_SERVINGS_PER_RECIPE = MAX_PEOPLE * MAX_MEALS_PER_RECIPE;

/** Câte porții din fiecare rețetă: întreg, 1–MAX_SERVINGS_PER_RECIPE (backend: ServingsCount). */
export const servingsCountSchema = z
  .number()
  .int('Numărul de porții trebuie să fie întreg.')
  .min(1, 'O rețetă are cel puțin o porție.')
  .max(MAX_SERVINGS_PER_RECIPE, `O rețetă are cel mult ${MAX_SERVINGS_PER_RECIPE} porții.`);

/**
 * Bugetul săptămânal acceptat de API, în lei întregi. Sliderul merge până la 1.500 lei, dar bugetul minim
 * al unui plan mare îl poate depăși („Folosește bugetul minim”). Ca MAX_WEEKLY_BUDGET_RON din backend.
 */
export const MAX_WEEKLY_BUDGET_RON = 20_000;

/** Lei pe săptămână: întreg, 1–MAX_WEEKLY_BUDGET_RON (backend: WeeklyBudget). */
export const weeklyBudgetSchema = z
  .number()
  .int('Bugetul e în lei întregi.')
  .min(1, 'Bugetul trebuie să fie de cel puțin 1 leu.')
  .max(MAX_WEEKLY_BUDGET_RON, `Bugetul e de cel mult ${MAX_WEEKLY_BUDGET_RON} lei.`);

/**
 * Cerințele planului (GET /budget): fără buget, fiindcă bugetul minim se calculează din ele.
 * strictObject: o cheie necunoscută e o greșeală (backend-ul o refuză și el, extra="forbid").
 */
export const planFiltersSchema = z.strictObject({
  store: storeCodeSchema,
  /** Lipsă = toate rețetele active. Aplicația îl trimite mereu, din pasul 3 al configurării. */
  limit: recipeCountSchema.optional(),
  /**
   * Lipsă = porțiile din bază ale rețetei. Aplicația îl trimite mereu, din pasul 2: cantitățile, costul
   * și lista de cumpărături vin scalate la atâtea porții.
   */
  servings: servingsCountSchema.optional(),
});

export const recipeFiltersSchema = z.strictObject({
  ...planFiltersSchema.shape,
  /**
   * Lipsă = fără limită de buget. Aplicația îl trimite doar după ce utilizatorul mută sliderul de la pasul 4;
   * până atunci planul e cel obișnuit, care costă cât estimarea.
   */
  budget: weeklyBudgetSchema.optional(),
});

export const shoppingListFiltersSchema = z
  .strictObject({
    ...recipeFiltersSchema.shape,
    recipes: z.array(recipeSlugSchema).min(1).max(MAX_RECIPES_PER_REQUEST).optional(),
    include_pantry: z.boolean().optional(),
  })
  // Ca în backend: `limit` și `budget` aleg rețetele planului, `recipes` le numește; împreună ar fi ambiguu.
  .refine((f) => (f.limit === undefined && f.budget === undefined) || f.recipes === undefined, {
    path: ['recipes'],
    message: 'Nu se folosește împreună cu limit sau budget: trimite fie rețetele, fie criteriile planului.',
  });

export type PlanFilters = z.infer<typeof planFiltersSchema>;
export type RecipeFilters = z.infer<typeof recipeFiltersSchema>;
export type ShoppingListFilters = z.infer<typeof shoppingListFiltersSchema>;

type QueryParams = Record<string, string | number | boolean | undefined>;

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

/** Validează și transformă în query string pentru GET /budget. */
export function budgetQueryParams(filters: PlanFilters): QueryParams {
  return validate(planFiltersSchema, filters);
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

/**
 * Cerințele planului din configurare: magazinul (pasul 1), câte porții din fiecare rețetă (pasul 2)
 * și câte rețete în plan (pasul 3).
 */
export function planFiltersFor(plan: SetupPlan): PlanFilters {
  return {
    store: catalogStoreCode(plan.store),
    limit: recipesPerWeekOf(plan),
    servings: servingsPerRecipeOf(plan),
  };
}

/** Filtrele de rețete: cerințele planului plus bugetul ales la pasul 4 (doar dacă l-a ales). */
export function recipeFiltersFor(plan: SetupPlan): RecipeFilters {
  return { ...planFiltersFor(plan), budget: plan.weeklyBudget ?? undefined };
}
