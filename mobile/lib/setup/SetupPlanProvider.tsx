import { createContext, use, useCallback, useMemo, useState, type ReactNode } from 'react';

import type { StoreId } from '@/lib/stores';

/** Ce alege utilizatorul în configurare. Fiecare pas nou își adaugă aici câmpul. */
export type SetupPlan = {
  store: StoreId | null;
  /** Câți oameni mănâncă de obicei: 1–10. */
  people: number;
  /** Din câte mese ajunge o rețetă (1 = se gătește pentru fiecare masă): 1–10. */
  mealsPerRecipe: number;
  /** Câte rețete în planul săptămânii. null = încă neatins: urmează sugestia din suggestedRecipesPerWeek. */
  recipesPerWeek: number | null;
  /** Lei pe săptămână. null = încă neatins: urmează estimarea (vezi lib/setup/budget.ts). */
  weeklyBudget: number | null;
  /**
   * Porțiile alese de utilizator pentru o anumită rețetă (contorul din pagina rețetei), după slug.
   * Doar abaterile de la servingsPerRecipeOf: o rețetă care lipsește de aici are porțiile planului.
   * Se aplică doar în aplicație (lib/servings.ts), fără să schimbe cererile de rețete.
   */
  recipeServings: Readonly<Record<string, number>>;
};

export const DAYS_IN_WEEK = 7;
/** Limitele pasului „Porții”: până la 10 persoane, până la 10 mese dintr-o rețetă. */
export const MAX_PEOPLE = 10;
export const MAX_MEALS_PER_RECIPE = 10;
/** Câte mese gătite mănâncă o persoană pe zi (prânz și cină). Fix deocamdată. */
export const MEALS_PER_DAY = 2;
const MEALS_PER_WEEK = DAYS_IN_WEEK * MEALS_PER_DAY;

/** Câte rețete acoperă toată săptămâna, la MEALS_PER_DAY mese pe zi: 14 la o masă pe rețetă, 7 la două. */
export function suggestedRecipesPerWeek(plan: SetupPlan): number {
  return Math.ceil(MEALS_PER_WEEK / plan.mealsPerRecipe);
}

/** Valoarea aleasă sau, până o atinge utilizatorul, sugestia (care urmează „mese dintr-o rețetă”). */
export function recipesPerWeekOf(plan: SetupPlan): number {
  return plan.recipesPerWeek ?? suggestedRecipesPerWeek(plan);
}

/** Câte porții are fiecare rețetă din plan: oameni × mese dintr-o rețetă (filtrul `servings`). */
export function servingsPerRecipeOf(plan: SetupPlan): number {
  return plan.people * plan.mealsPerRecipe;
}

/** Câte porții gătește planul într-o săptămână: porții dintr-o rețetă × rețete. */
export function weeklyServingsOf(plan: SetupPlan): number {
  return servingsPerRecipeOf(plan) * recipesPerWeekOf(plan);
}

/** Câte mese gătite are fiecare persoană în săptămână: rețete × mese dintr-o rețetă. */
export function mealsPerPersonOf(plan: SetupPlan): number {
  return plan.mealsPerRecipe * recipesPerWeekOf(plan);
}

/**
 * Câte zile acoperă mâncarea gătită, la MEALS_PER_DAY mese pe zi. Nu depinde de câți oameni sunt:
 * fiecare are porția lui. Ex.: 1 persoană × 2 mese × 1 rețetă = 2 porții = 1 zi. Poate fi 1,5.
 */
export function daysCoveredOf(plan: SetupPlan): number {
  return mealsPerPersonOf(plan) / MEALS_PER_DAY;
}

/** Porțiile unei rețete din plan: cele alese pentru ea sau, altfel, ale planului. */
export function recipeServingsOf(plan: SetupPlan, slug: string): number {
  return plan.recipeServings[slug] ?? servingsPerRecipeOf(plan);
}

type SetupPlanContextValue = {
  plan: SetupPlan;
  update: (patch: Partial<SetupPlan>) => void;
  /** Porțiile unei rețete; valoarea planului (sau null) șterge abaterea. */
  setRecipeServings: (slug: string, servings: number | null) => void;
  /** true după ultimul pas: abia atunci se deschide aplicația (vezi Stack.Protected din app/_layout). */
  completed: boolean;
  complete: () => void;
};

const SetupPlanContext = createContext<SetupPlanContextValue | null>(null);

// 2 × 1 = 2 porții pe rețetă, cât au acum rețetele din plan.
const EMPTY_PLAN: SetupPlan = {
  store: null,
  people: 2,
  mealsPerRecipe: 1,
  recipesPerWeek: null,
  weeklyBudget: null,
  recipeServings: {},
};

/** Ține alegerile în memorie, pe durata sesiunii. */
export function SetupPlanProvider({ children }: { children: ReactNode }) {
  const [plan, setPlan] = useState<SetupPlan>(EMPTY_PLAN);
  const [completed, setCompleted] = useState(false);

  const update = useCallback((patch: Partial<SetupPlan>) => setPlan((prev) => ({ ...prev, ...patch })), []);
  const complete = useCallback(() => setCompleted(true), []);
  const setRecipeServings = useCallback(
    (slug: string, servings: number | null) =>
      setPlan((prev) => {
        // Egal cu porțiile planului = fără abatere: așa rețeta urmează planul dacă acesta se schimbă.
        const { [slug]: _previous, ...rest } = prev.recipeServings;
        const recipeServings =
          servings == null || servings === servingsPerRecipeOf(prev) ? rest : { ...rest, [slug]: servings };
        return { ...prev, recipeServings };
      }),
    [],
  );

  const value = useMemo(
    () => ({ plan, update, setRecipeServings, completed, complete }),
    [plan, update, setRecipeServings, completed, complete],
  );

  return <SetupPlanContext value={value}>{children}</SetupPlanContext>;
}

export function useSetupPlan(): SetupPlanContextValue {
  const value = use(SetupPlanContext);
  if (!value) throw new Error('useSetupPlan trebuie folosit în <SetupPlanProvider>.');
  return value;
}
