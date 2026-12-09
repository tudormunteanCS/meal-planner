import Ionicons from '@expo/vector-icons/Ionicons';
import { useState, type ReactNode } from 'react';
import { Pressable, StyleSheet, Text, useWindowDimensions, View } from 'react-native';
import Animated, { css, useReducedMotion } from 'react-native-reanimated';

import { Reveal } from '@/components/Reveal';
import { EASE_OUT, ms } from '@/lib/motion';
import { colors, radius, space } from '@/lib/theme';

export type ChoiceOption<T extends string> = {
  value: T;
  label: string;
  description?: string;
  /** Orice element de ~48 pt: o siglă (BrandMark), o iconiță, un emoji. */
  icon?: ReactNode;
};

type Props<T extends string> = {
  options: readonly ChoiceOption<T>[];
  selected: readonly T[];
  onChange: (selected: T[]) => void;
  /** false (implicit): o singură opțiune, ca un grup radio. true: oricâte, ca niște căsuțe de bifat. */
  multiple?: boolean;
  /** Numele grupului, citit de cititorul de ecran (ex. „Magazine”). */
  accessibilityLabel: string;
  columns?: number;
  /** De la ce index pornește cascada de intrare (după antetul ecranului). */
  revealFrom?: number;
};

// Peste acest font scale (setările de accesibilitate pentru text mare) trecem pe o coloană,
// ca numele să nu se rupă în două cuvinte pe rând.
const ONE_COLUMN_FONT_SCALE = 1.5;

/**
 * Grilă de opțiuni selectabile, pentru orice pas de configurare: magazin, dietă, alergii...
 * Selecția se schimbă doar la atingere și nu navighează singură (WCAG 3.2.2): pasul are buton propriu.
 */
export function ChoiceGrid<T extends string>({
  options,
  selected,
  onChange,
  multiple = false,
  accessibilityLabel,
  columns = 2,
  revealFrom = 1,
}: Props<T>) {
  const { fontScale } = useWindowDimensions();
  const cols = fontScale >= ONE_COLUMN_FONT_SCALE ? 1 : columns;

  const rows: ChoiceOption<T>[][] = [];
  for (let i = 0; i < options.length; i += cols) rows.push(options.slice(i, i + cols));

  const press = (value: T) => {
    if (!multiple) {
      onChange([value]);
    } else {
      onChange(selected.includes(value) ? selected.filter((v) => v !== value) : [...selected, value]);
    }
  };

  return (
    <View
      style={styles.grid}
      role={multiple ? 'group' : 'radiogroup'}
      aria-label={accessibilityLabel}
    >
      {rows.map((row, r) => (
        <View key={r} style={styles.row}>
          {row.map((option, c) => (
            // Cascadă pe diagonală: fiecare rând și fiecare coloană vin cu un pas mai târziu.
            <Reveal key={option.value} index={revealFrom + r + c} style={styles.cell}>
              <ChoiceTile
                option={option}
                selected={selected.includes(option.value)}
                multiple={multiple}
                onPress={() => press(option.value)}
              />
            </Reveal>
          ))}
          {Array.from({ length: cols - row.length }, (_, i) => (
            <View key={`empty-${i}`} style={styles.cell} />
          ))}
        </View>
      ))}
    </View>
  );
}

type TileProps<T extends string> = {
  option: ChoiceOption<T>;
  selected: boolean;
  multiple: boolean;
  onPress: () => void;
};

/**
 * Starea aleasă nu se bazează doar pe culoare (WCAG 1.4.1): apare bifa și conturul devine gros.
 * Fundalul, conturul și bifa sunt straturi separate care își schimbă doar opacitatea, pe UI thread,
 * deci grosimea marginii nu se schimbă și nimic nu se re-așază.
 */
function ChoiceTile<T extends string>({ option, selected, multiple, onPress }: TileProps<T>) {
  const reduced = useReducedMotion();
  const [pressed, setPressed] = useState(false);

  return (
    <Pressable
      style={styles.pressable}
      onPress={onPress}
      onPressIn={() => setPressed(true)}
      onPressOut={() => setPressed(false)}
      pressRetentionOffset={16}
      role={multiple ? 'checkbox' : 'radio'}
      aria-checked={selected}
      aria-label={option.description ? `${option.label}, ${option.description}` : option.label}
    >
      <Animated.View style={[styles.tile, pressed && (reduced ? styles.pressedReduced : styles.pressed)]}>
        <Animated.View style={[styles.tint, selected && styles.visible]} />

        <View style={styles.top}>
          {option.icon ?? <View />}
          <View style={[styles.indicator, multiple && styles.indicatorSquare]}>
            <Animated.View
              style={[
                styles.indicatorFill,
                multiple && styles.indicatorSquare,
                selected && (reduced ? styles.visible : styles.indicatorFillOn),
              ]}
            >
              <Ionicons name="checkmark" size={16} color={colors.surface} />
            </Animated.View>
          </View>
        </View>

        <View style={styles.text}>
          <Text style={styles.label} numberOfLines={2}>
            {option.label}
          </Text>
          {option.description ? <Text style={styles.description}>{option.description}</Text> : null}
        </View>

        <Animated.View style={[styles.ring, selected && styles.visible]} />
      </Animated.View>
    </Pressable>
  );
}

const INDICATOR = 24;

const fade = {
  opacity: 0,
  transitionProperty: 'opacity',
  transitionDuration: ms.state,
  transitionTimingFunction: EASE_OUT,
} as const;

// css.create: stiluri cu tranziții Reanimated (acceptă easing-ul ca obiect).
const styles = css.create({
  grid: { gap: space.md },
  row: { flexDirection: 'row', gap: space.md },
  cell: { flex: 1 },
  pressable: { flex: 1 },

  tile: {
    flex: 1,
    minHeight: 132,
    padding: space.lg,
    gap: space.md,
    justifyContent: 'space-between',
    borderRadius: radius.lg,
    borderCurve: 'continuous',
    borderWidth: 1,
    borderColor: colors.line,
    backgroundColor: colors.surface,
    opacity: 1,
    transform: [{ scale: 1 }],
    transitionProperty: ['transform', 'opacity'],
    transitionDuration: ms.press,
    transitionTimingFunction: EASE_OUT,
  },
  pressed: { transform: [{ scale: 0.97 }] },
  pressedReduced: { opacity: 0.7 },

  // Sub conținut: nuanța și o strălucire discretă în culoarea accentului.
  tint: {
    ...StyleSheet.absoluteFill,
    margin: -1,
    borderRadius: radius.lg,
    borderCurve: 'continuous',
    backgroundColor: colors.accentSoft,
    boxShadow: '0 8px 24px -8px rgba(63, 98, 18, 0.35)',
    ...fade,
  },
  // Peste conținut: conturul de 2 pt acoperă marginea de 1 pt a cardului.
  ring: {
    ...StyleSheet.absoluteFill,
    margin: -1,
    borderRadius: radius.lg,
    borderCurve: 'continuous',
    borderWidth: 2,
    borderColor: colors.accent,
    pointerEvents: 'none',
    ...fade,
  },
  visible: { opacity: 1 },

  top: { flexDirection: 'row', alignItems: 'flex-start', justifyContent: 'space-between' },
  // Cercul gol are 4.8:1 față de alb (WCAG 1.4.11 cere 3:1 pentru starea unui control).
  indicator: {
    width: INDICATOR,
    height: INDICATOR,
    borderRadius: INDICATOR / 2,
    borderWidth: 1.5,
    borderColor: colors.muted,
  },
  indicatorSquare: { borderRadius: 7 },
  indicatorFill: {
    position: 'absolute',
    top: -1.5,
    left: -1.5,
    width: INDICATOR,
    height: INDICATOR,
    borderRadius: INDICATOR / 2,
    alignItems: 'center',
    justifyContent: 'center',
    backgroundColor: colors.accent,
    opacity: 0,
    transform: [{ scale: 0.6 }],
    transitionProperty: ['opacity', 'transform'],
    transitionDuration: ms.state,
    transitionTimingFunction: EASE_OUT,
  },
  indicatorFillOn: { opacity: 1, transform: [{ scale: 1 }] },

  text: { gap: 2 },
  label: { fontSize: 17, fontWeight: '600', letterSpacing: -0.2, color: colors.ink },
  description: { fontSize: 13, color: colors.muted },
});
