import { useEffect } from 'react';
import { StyleSheet, Text, View, type AccessibilityActionEvent, type LayoutChangeEvent } from 'react-native';
import { GestureDetector, useCompetingGestures, usePanGesture, useTapGesture } from 'react-native-gesture-handler';
import Animated, {
  Easing,
  useAnimatedReaction,
  useAnimatedStyle,
  useReducedMotion,
  useSharedValue,
  withSpring,
  withTiming,
} from 'react-native-reanimated';
import { scheduleOnRN } from 'react-native-worklets';

import { colors, space } from '@/lib/theme';

/** Corespondența valoare ↔ poziție (0–1) și pașii. Funcțiile trebuie să fie worklet-uri. */
export type SliderScale = {
  toProgress: (value: number) => number;
  fromProgress: (progress: number) => number;
  step: (value: number) => number;
  snap: (value: number) => number;
};

type Props = {
  value: number;
  onChange: (value: number) => void;
  min: number;
  max: number;
  scale: SliderScale;
  /** Un reper pe șină (ex. estimarea), cu eticheta lui. */
  marker?: { value: number; label: string } | null;
  formatValue: (value: number) => string;
  accessibilityLabel: string;
};

const THUMB = 28;
const TOUCH_HEIGHT = 48; // peste ținta minimă de 44 pt
const TRACK = 6;
const MARKER_LABEL_WIDTH = 96;

// Eliberarea are degetul pe ea: arc, fără depășire (cursorul nu trece de capetele șinei).
const SETTLE = { duration: 300, dampingRatio: 1 } as const;
const PRESS = { duration: 120, easing: Easing.bezier(0.23, 1, 0.32, 1) } as const;

function clamp01(value: number): number {
  'worklet';
  return Math.min(1, Math.max(0, value));
}

/**
 * Slider orizontal cu gest pe UI thread: cursorul urmează degetul la fiecare cadru, fără randări React.
 * React află valoarea doar când trece de un pas (useAnimatedReaction), nu la fiecare cadru.
 * Atingerea pe șină sare acolo; la eliberare cursorul se așază pe pasul cel mai apropiat.
 * Pentru cititorul de ecran e un control reglabil (swipe sus/jos), cu valoarea citită complet.
 */
export function Slider({ value, onChange, min, max, scale, marker, formatValue, accessibilityLabel }: Props) {
  const reduced = useReducedMotion();
  const width = useSharedValue(0);
  const progress = useSharedValue(scale.toProgress(value));
  const pressed = useSharedValue(0);
  const dragging = useSharedValue(false);
  const lastEmitted = useSharedValue(value);

  // Schimbări din afara gestului (acțiuni de accesibilitate, estimarea care sosește): cursorul merge acolo.
  useEffect(() => {
    if (dragging.get() || value === lastEmitted.get()) return;
    lastEmitted.set(value);
    const target = scale.toProgress(value);
    progress.set(reduced ? target : withSpring(target, SETTLE));
  }, [value, reduced, scale, dragging, lastEmitted, progress]);

  // Pe UI thread, la fiecare cadru; dar trimite către React doar când valoarea trece de un pas.
  useAnimatedReaction(
    () => scale.snap(scale.fromProgress(progress.get())),
    (snapped) => {
      if (!dragging.get() || snapped === lastEmitted.get()) return;
      lastEmitted.set(snapped);
      scheduleOnRN(onChange, snapped);
    },
  );

  const positionFromX = (x: number) => {
    'worklet';
    const track = width.get() - THUMB;
    return track > 0 ? clamp01((x - THUMB / 2) / track) : progress.get();
  };

  const settle = () => {
    'worklet';
    const snapped = scale.snap(scale.fromProgress(progress.get()));
    const target = scale.toProgress(snapped);
    progress.set(reduced ? target : withSpring(target, SETTLE));
    if (snapped !== lastEmitted.get()) {
      lastEmitted.set(snapped);
      scheduleOnRN(onChange, snapped);
    }
  };

  const pan = usePanGesture({
    // Orizontal ca să pornească, vertical ca să cedeze: derularea ecranului rămâne a ecranului.
    activeOffsetX: [-4, 4],
    failOffsetY: [-12, 12],
    onActivate: (e) => {
      'worklet';
      dragging.set(true);
      pressed.set(reduced ? 1 : withTiming(1, PRESS));
      progress.set(positionFromX(e.x));
    },
    onUpdate: (e) => {
      'worklet';
      progress.set(positionFromX(e.x));
    },
    onDeactivate: () => {
      'worklet';
      dragging.set(false);
      settle();
    },
    onFinalize: () => {
      'worklet';
      dragging.set(false);
      pressed.set(reduced ? 0 : withTiming(0, PRESS));
    },
  });

  const tap = useTapGesture({
    onActivate: (e) => {
      'worklet';
      progress.set(positionFromX(e.x));
      settle();
    },
  });

  const gesture = useCompetingGestures(pan, tap);

  const thumbStyle = useAnimatedStyle(() => ({
    transform: [
      { translateX: progress.get() * Math.max(0, width.get() - THUMB) },
      { scale: reduced ? 1 : 1 + pressed.get() * 0.12 },
    ],
  }));
  // Halo-ul apare doar cât e ținut: confirmă că sliderul e „prins”.
  const haloStyle = useAnimatedStyle(() => ({
    opacity: pressed.get(),
    transform: [
      { translateX: progress.get() * Math.max(0, width.get() - THUMB) },
      { scale: reduced ? 1 : 0.6 + pressed.get() * 0.4 },
    ],
  }));
  // Absolut și fără copii: lățimea se poate anima fără să re-așeze nimic în jur.
  const fillStyle = useAnimatedStyle(() => ({
    width: progress.get() * Math.max(0, width.get() - THUMB),
  }));

  const markerProgress = marker && marker.value >= min && marker.value <= max ? scale.toProgress(marker.value) : null;
  const markerStyle = useAnimatedStyle(() => ({
    opacity: markerProgress == null ? 0 : 1,
    transform: [{ translateX: (markerProgress ?? 0) * Math.max(0, width.get() - THUMB) }],
  }));
  const markerLabelStyle = useAnimatedStyle(() => ({
    opacity: markerProgress == null || width.get() === 0 ? 0 : 1,
    transform: [
      {
        translateX: Math.min(
          Math.max(0, THUMB / 2 + (markerProgress ?? 0) * (width.get() - THUMB) - MARKER_LABEL_WIDTH / 2),
          Math.max(0, width.get() - MARKER_LABEL_WIDTH),
        ),
      },
    ],
  }));

  const onLayout = (e: LayoutChangeEvent) => width.set(e.nativeEvent.layout.width);

  const onAccessibilityAction = (event: AccessibilityActionEvent) => {
    const name = event.nativeEvent.actionName;
    if (name === 'increment') onChange(scale.snap(value + scale.step(value)));
    if (name === 'decrement') onChange(scale.snap(value - scale.step(Math.max(min, value - 1))));
  };

  return (
    <View
      accessible
      accessibilityRole="adjustable"
      aria-label={accessibilityLabel}
      aria-valuemin={min}
      aria-valuemax={max}
      aria-valuenow={value}
      aria-valuetext={formatValue(value)}
      accessibilityActions={[{ name: 'increment' }, { name: 'decrement' }]}
      onAccessibilityAction={onAccessibilityAction}
    >
      <GestureDetector gesture={gesture}>
        <View style={styles.touch} onLayout={onLayout}>
          <View style={styles.track} />
          <Animated.View style={[styles.fill, fillStyle]} />
          <Animated.View style={[styles.marker, markerStyle]} />
          <Animated.View style={[styles.halo, haloStyle]} />
          <Animated.View style={[styles.thumb, thumbStyle]} />
        </View>
      </GestureDetector>

      <View style={styles.labels} aria-hidden>
        <Text style={styles.edge}>{formatValue(min)}</Text>
        <Text style={styles.edge}>{formatValue(max)}</Text>
        {marker ? (
          <Animated.Text style={[styles.markerLabel, markerLabelStyle]} numberOfLines={1}>
            {marker.label}
          </Animated.Text>
        ) : null}
      </View>
    </View>
  );
}

const TRACK_TOP = (TOUCH_HEIGHT - TRACK) / 2;
const HALO = 48;

const styles = StyleSheet.create({
  touch: { height: TOUCH_HEIGHT, justifyContent: 'center' },
  track: {
    position: 'absolute',
    left: THUMB / 2,
    right: THUMB / 2,
    top: TRACK_TOP,
    height: TRACK,
    borderRadius: TRACK / 2,
    backgroundColor: colors.line,
  },
  fill: {
    position: 'absolute',
    left: THUMB / 2,
    top: TRACK_TOP,
    height: TRACK,
    borderRadius: TRACK / 2,
    backgroundColor: colors.accent,
  },
  marker: {
    position: 'absolute',
    left: THUMB / 2 - 1,
    top: TRACK_TOP - 5,
    width: 2,
    height: TRACK + 10,
    borderRadius: 1,
    backgroundColor: colors.ink,
  },
  halo: {
    position: 'absolute',
    left: (THUMB - HALO) / 2,
    top: (TOUCH_HEIGHT - HALO) / 2,
    width: HALO,
    height: HALO,
    borderRadius: HALO / 2,
    backgroundColor: 'rgba(63, 98, 18, 0.14)',
  },
  thumb: {
    position: 'absolute',
    left: 0,
    top: (TOUCH_HEIGHT - THUMB) / 2,
    width: THUMB,
    height: THUMB,
    borderRadius: THUMB / 2,
    backgroundColor: colors.surface,
    borderWidth: 2,
    borderColor: colors.accent,
    boxShadow: '0 2px 8px rgba(28, 25, 23, 0.18)',
  },
  labels: { height: 20, marginTop: space.xs, flexDirection: 'row', justifyContent: 'space-between' },
  edge: { fontSize: 12, color: colors.muted, fontVariant: ['tabular-nums'] },
  markerLabel: {
    position: 'absolute',
    left: 0,
    top: 0,
    width: MARKER_LABEL_WIDTH,
    textAlign: 'center',
    fontSize: 12,
    fontWeight: '600',
    color: colors.ink,
    backgroundColor: colors.surface,
  },
});
