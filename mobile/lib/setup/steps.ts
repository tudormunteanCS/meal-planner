import type { Href } from 'expo-router';

/**
 * Pașii configurării planului, în ordine. Un pas nou = o intrare aici + un fișier în app/setup/.
 * Bara de progres, numărătoarea, butonul înapoi și eticheta butonului principal se iau de aici.
 */
export const SETUP_STEPS = [
  { key: 'store', label: 'Magazin', href: '/setup/store' },
  { key: 'portions', label: 'Porții', href: '/setup/portions' },
  { key: 'recipes', label: 'Săptămâna', href: '/setup/recipes' },
  { key: 'budget', label: 'Buget', href: '/setup/budget' },
] as const satisfies readonly { key: string; label: string; href: Href }[];

export type SetupStepKey = (typeof SETUP_STEPS)[number]['key'];

export const FIRST_SETUP_STEP = SETUP_STEPS[0].href;

export function setupStepIndex(key: SetupStepKey): number {
  return SETUP_STEPS.findIndex((step) => step.key === key);
}
