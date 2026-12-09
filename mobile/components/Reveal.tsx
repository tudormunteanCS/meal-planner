import type { ReactNode } from 'react';
import type { StyleProp, ViewStyle } from 'react-native';
import Animated, { css, useReducedMotion } from 'react-native-reanimated';

import { useRevealPhase } from '@/lib/launch';
import { EASE_OUT } from '@/lib/motion';

const RISE = css.keyframes({
  from: { opacity: 0, transform: [{ translateY: 12 }] },
  to: { opacity: 1, transform: [{ translateY: 0 }] },
});
const FADE = css.keyframes({ from: { opacity: 0 }, to: { opacity: 1 } });

// Overlay-ul de lansare se stinge în 250 ms; pornim la scurt timp după, ca mișcările să se suprapună.
const BASE_DELAY_MS = 60;
// Decalaj scurt: ecranul „curge” în sus, nu se încarcă bucată cu bucată.
const STEP_MS = 40;
const MAX_INDEX = 6;

const HIDDEN = { opacity: 0 };

type Props = {
  /** Ordinea în cascadă: 0 = primul. Peste MAX_INDEX intră toate odată. */
  index?: number;
  style?: StyleProp<ViewStyle>;
  children: ReactNode;
};

/**
 * Intrarea primului ecran după lansare: opacitate + 12 px în sus, 320 ms, ease-out, pe UI thread.
 * O dată pe sesiune, deci intră în bugetul de „încântare”. Pe ecranele deschise mai târziu nu face
 * nimic: tranziția nativă a stivei e deja mișcarea lor. Cu „Reduce Motion” rămâne doar fade-ul.
 */
export function Reveal({ index = 0, style, children }: Props) {
  const phase = useRevealPhase();
  const reduced = useReducedMotion();

  // Keyframes și easing-ul sunt aceleași referințe la fiecare randare, deci animația nu repornește.
  return (
    <Animated.View
      style={[
        style,
        phase === 'hidden' && HIDDEN,
        phase === 'revealing' && {
          animationName: reduced ? FADE : RISE,
          animationDuration: reduced ? '200ms' : '320ms',
          animationDelay: `${BASE_DELAY_MS + (reduced ? 0 : Math.min(index, MAX_INDEX) * STEP_MS)}ms`,
          animationTimingFunction: EASE_OUT,
          animationFillMode: 'both',
        },
      ]}
    >
      {children}
    </Animated.View>
  );
}
