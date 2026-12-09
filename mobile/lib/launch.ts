import { useState, useSyncExternalStore } from 'react';

/**
 * Semnal unic pe sesiune: ecranul de lansare (L–D) a început să iasă.
 *
 * Primul ecran se montează sub overlay-ul de lansare; dacă și-ar rula intrarea imediat, ar termina-o
 * nevăzut. Așa că o amână până la acest semnal, iar cele două mișcări se suprapun: săptămâna se stinge,
 * conținutul urcă.
 */
let launched = false;
const listeners = new Set<() => void>();

export function markLaunchDone(): void {
  if (launched) return;
  launched = true;
  listeners.forEach((listener) => listener());
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

const getSnapshot = () => launched;

export function useLaunchDone(): boolean {
  return useSyncExternalStore(subscribe, getSnapshot, getSnapshot);
}

/**
 * - `hidden`: ecranul e încă sub overlay-ul de lansare.
 * - `revealing`: overlay-ul pleacă acum; rulează intrarea.
 * - `static`: ecranul s-a deschis după lansare; tranziția nativă a stivei e deja mișcarea lui.
 */
export type RevealPhase = 'hidden' | 'revealing' | 'static';

export function useRevealPhase(): RevealPhase {
  // Decis o singură dată, la montare.
  const [underLaunch] = useState(() => !launched);
  const done = useLaunchDone();
  if (!underLaunch) return 'static';
  return done ? 'revealing' : 'hidden';
}
