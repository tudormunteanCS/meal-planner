import { useBudgetInfo } from '@/lib/queries';

import { weeklyServingsOf, type SetupPlan } from './SetupPlanProvider';

/**
 * Limitele sliderului de buget, în lei pe săptămână. Minimul e sub 100 lei pentru că datele
 * reale o cer: 7 cine × 2 porții costă ~98 lei la prețurile Lidl, deci un minim de 100 ar fi
 * pus cel mai des răspuns exact în capătul sliderului.
 */
export const BUDGET_MIN = 50;
export const BUDGET_MAX = 1500;
/** Cât arătăm până sosesc prețurile rețetelor (sau dacă API-ul nu răspunde). */
export const BUDGET_FALLBACK = 300;

const LOG_RATIO = Math.log(BUDGET_MAX / BUDGET_MIN);

/**
 * Scară logaritmică: bugetele obișnuite (100–400 lei) ocupă mijlocul sliderului, nu primul lui
 * sfert, iar pașii sunt fini jos și mari sus, unde 10 lei nu mai contează.
 * Funcțiile rulează și pe UI thread, în gestul sliderului.
 */
export const budgetScale = {
  toProgress(value: number): number {
    'worklet';
    return Math.log(value / BUDGET_MIN) / LOG_RATIO;
  },
  fromProgress(progress: number): number {
    'worklet';
    return BUDGET_MIN * Math.exp(progress * LOG_RATIO);
  },
  /** Pasul la o valoare: 5 lei sub 200, 10 sub 1.000, apoi 50. */
  step(value: number): number {
    'worklet';
    if (value < 200) return 5;
    if (value < 1000) return 10;
    return 50;
  },
  snap(value: number): number {
    'worklet';
    const step = value < 200 ? 5 : value < 1000 ? 10 : 50;
    return Math.min(BUDGET_MAX, Math.max(BUDGET_MIN, Math.round(value / step) * step));
  },
};

/**
 * Bugetul pentru planul descris până aici (GET /budget, pregătit din pasul anterior):
 * - estimate: cât costă planul obișnuit, rotunjit la 5 lei; null cât nu avem prețuri;
 * - minimum: cel mai mic buget în care încap `minimumRecipes` rețete (cele mai ieftine), în lei întregi.
 *
 * Nu mai vine din lista de rețete: aceea depinde acum de buget, iar estimarea trebuie să fie a planului
 * fără limită de buget.
 */
export function useBudgetEstimate(plan: SetupPlan) {
  const { data } = useBudgetInfo();
  const servings = weeklyServingsOf(plan);
  const estimated = data?.estimated_budget_ron ?? null;
  return {
    estimate: estimated == null ? null : Math.round(estimated / 5) * 5,
    perServing: estimated == null || servings === 0 ? null : estimated / servings,
    servings,
    minimum: data?.min_budget_lei ?? null,
    minimumRecipes: data?.recipes ?? 0,
  };
}
