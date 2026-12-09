import { cubicBezier } from 'react-native-reanimated';

/**
 * Aceleași curbe ca în theme.ts, în forma pe care o cer animațiile/tranzițiile CSS din Reanimated.
 * Rulează pe UI thread, deci nu sacadează când JS-ul e ocupat.
 */
// Obiect, nu șir: pe native Reanimated acceptă ca șir doar numele predefinite (ease-out, linear...).
export const EASE_OUT = cubicBezier(0.23, 1, 0.32, 1);

export const ms = {
  press: '120ms', // feedback la apăsare: sub 150 ms, simțit, nu văzut
  state: '180ms', // selecție, bifă, schimbare de culoare
  fill: '300ms', // bara de progres
} as const;
