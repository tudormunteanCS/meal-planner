import * as SplashScreen from 'expo-splash-screen';
import { useEffect, useRef, useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';
import Animated, { css, cubicBezier, Easing, FadeOut, useReducedMotion } from 'react-native-reanimated';

import { WEEKDAYS } from '@/lib/format';
import { markLaunchDone } from '@/lib/launch';
import { useRecipes } from '@/lib/queries';
import { colors, space } from '@/lib/theme';

/**
 * Ecran de lansare: acoperă aplicația de la splash-ul nativ până când tabul Plan are date.
 *
 * - Fundalul e identic cu splash-ul nativ (app.json), deci predarea e invizibilă.
 * - Apare imediat și rămâne cel puțin MIN_VISIBLE_MS (de la primul cadru pictat), chiar dacă datele
 *   vin mai repede: așa se vede o săptămână întreagă umplându-se, nu un clipit. Apare o dată pe
 *   sesiune, deci intră în bugetul de „încântare”. Cu „Reduce Motion” nu mai așteptăm deloc.
 * - Cât se încarcă, cele 7 zile se „planifică” pe rând, apoi se golesc și o iau de la capăt.
 * - Totul rulează ca animații CSS Reanimated, pe UI thread: la pornire JS-ul e ocupat.
 */

const EASE_OUT = cubicBezier(0.23, 1, 0.32, 1);
const EXIT = FadeOut.duration(250).easing(Easing.bezier(0.23, 1, 0.32, 1));

// O trecere completă: ultima zi se umple la ~56% din ciclu (~900 ms), plus puțină pauză plină.
const MIN_VISIBLE_MS = 1200;
// Nu ținem niciodată utilizatorul captiv: după atât, Plan-ul își arată propriul schelet.
const MAX_VISIBLE_MS = 6000;

const CYCLE_MS = 1600;
const FIRST = 4; // % din ciclu la care pornește prima zi
const STEP = 7; // decalaj între zile (~112 ms)
const RISE = 10; // cât durează umplerea unei zile (~160 ms)
const HOLD_UNTIL = 80; // săptămâna stă plină…
const EMPTY_AT = 92; // …apoi se golește toată odată

function dayKeyframes(index: number, reduced: boolean) {
  const off = reduced
    ? { backgroundColor: colors.line }
    : { backgroundColor: colors.line, transform: [{ scale: 0.8 }] };
  const on = reduced
    ? { backgroundColor: colors.accent }
    : { backgroundColor: colors.accent, transform: [{ scale: 1 }] };
  const start = FIRST + index * STEP;
  return css.keyframes({
    '0%': off,
    [`${start}%`]: off,
    [`${start + RISE}%`]: on,
    [`${HOLD_UNTIL}%`]: on,
    [`${EMPTY_AT}%`]: off,
    '100%': off,
  });
}

// Construite o singură dată: aceeași referință la fiecare randare, deci animația nu repornește.
const DAY_KEYFRAMES = WEEKDAYS.map((_, i) => dayKeyframes(i, false));
const DAY_KEYFRAMES_REDUCED = WEEKDAYS.map((_, i) => dayKeyframes(i, true));

const REVEAL = css.keyframes({
  from: { opacity: 0, transform: [{ translateY: 6 }] },
  to: { opacity: 1, transform: [{ translateY: 0 }] },
});
const REVEAL_REDUCED = css.keyframes({ from: { opacity: 0 }, to: { opacity: 1 } });

export function LaunchScreen() {
  const reduced = useReducedMotion();
  // Odată ieșit, overlay-ul nu mai revine: filtrele (magazin, câte rețete) se schimbă în configurare,
  // iar o cheie nouă ar fi din nou „pending”. Tot de atunci nu mai cerem nimic, doar ecranele o fac.
  const [finished, setFinished] = useState(false);
  const { isPending } = useRecipes({ enabled: !finished }); // aceeași cerere ca tabul Plan, prin cache
  const [timedOut, setTimedOut] = useState(false);
  const [minElapsed, setMinElapsed] = useState(false);
  const started = useRef(false);

  useEffect(() => {
    const timer = setTimeout(() => setTimedOut(true), MAX_VISIBLE_MS);
    return () => clearTimeout(timer);
  }, []);

  const done = finished || (!isPending && (minElapsed || reduced)) || timedOut;
  // În randare, nu într-un efect: React refolosește randarea curentă, fără un cadru în plus.
  if (done && !finished) setFinished(true);

  // Plasă de siguranță: splash-ul nativ nu trebuie să rămână blocat dacă nu ajungem la onLayout.
  // Tot acum pornește și intrarea primului ecran (vezi lib/launch.ts), în timp ce overlay-ul iese.
  useEffect(() => {
    if (!done) return;
    SplashScreen.hide();
    markLaunchDone();
  }, [done]);

  if (done) return null;

  return (
    <Animated.View
      exiting={EXIT}
      style={styles.overlay}
      // Primul cadru al overlay-ului e pictat: abia acum predăm de la splash-ul nativ
      // și pornim ceasul duratei minime.
      onLayout={() => {
        SplashScreen.hide();
        if (started.current) return;
        started.current = true;
        setTimeout(() => setMinElapsed(true), MIN_VISIBLE_MS);
      }}
      accessible
      accessibilityRole="progressbar"
      accessibilityLabel="Se pregătește planul săptămânii"
      accessibilityViewIsModal
    >
      <Animated.View
        style={[
          styles.week,
          {
            animationName: reduced ? REVEAL_REDUCED : REVEAL,
            animationDuration: '300ms',
            animationTimingFunction: EASE_OUT,
            animationFillMode: 'both',
          },
        ]}
      >
        {WEEKDAYS.map((day, i) => (
          <View key={day} style={styles.day}>
            <Animated.View
              style={[
                styles.cell,
                {
                  animationName: (reduced ? DAY_KEYFRAMES_REDUCED : DAY_KEYFRAMES)[i],
                  animationDuration: `${CYCLE_MS}ms`,
                  animationTimingFunction: EASE_OUT,
                  animationIterationCount: 'infinite',
                  animationFillMode: 'backwards',
                },
              ]}
            />
            <Text style={styles.letter} allowFontScaling={false}>
              {day[0]}
            </Text>
          </View>
        ))}
      </Animated.View>
    </Animated.View>
  );
}

const styles = StyleSheet.create({
  overlay: {
    ...StyleSheet.absoluteFill,
    zIndex: 1,
    alignItems: 'center',
    justifyContent: 'center',
    backgroundColor: colors.background, // = backgroundColor-ul splash-ului din app.json
  },
  week: { flexDirection: 'row', gap: space.xs },
  day: { width: 18, alignItems: 'center', gap: space.sm },
  cell: { width: 12, height: 12, borderRadius: 4, backgroundColor: colors.line, transform: [{ scale: 0.8 }] },
  letter: { fontSize: 11, fontWeight: '500', color: colors.faint },
});
