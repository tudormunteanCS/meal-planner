import Ionicons from '@expo/vector-icons/Ionicons';
import { useState } from 'react';
import { Pressable, Text, View, type AccessibilityActionEvent } from 'react-native';
import Animated, { css, useReducedMotion } from 'react-native-reanimated';

import { EASE_OUT, ms } from '@/lib/motion';
import { colors, space } from '@/lib/theme';

type Props = {
  value: number;
  onChange: (value: number) => void;
  min?: number;
  max?: number;
  /** Unitatea acordată cu numărul: 1 → „persoană”, 2 → „persoane”. */
  unit: (value: number) => string;
  /** Ce reglează, citit de cititorul de ecran (de obicei întrebarea). */
  accessibilityLabel: string;
};

// Cifra nouă intră din direcția apăsării: + vine de jos, − vine de sus. Sub 150 ms, pentru că
// se apasă de zeci de ori: confirmă schimbarea fără să o încetinească.
const FROM_BELOW = css.keyframes({
  from: { opacity: 0, transform: [{ translateY: 10 }] },
  to: { opacity: 1, transform: [{ translateY: 0 }] },
});
const FROM_ABOVE = css.keyframes({
  from: { opacity: 0, transform: [{ translateY: -10 }] },
  to: { opacity: 1, transform: [{ translateY: 0 }] },
});

/**
 * Stepper − valoare +. Pentru cititorul de ecran e un singur control reglabil: swipe sus/jos pe iOS,
 * tastele de volum pe Android, cu valoarea citită complet („3 persoane”).
 */
export function Stepper({ value, onChange, min = 1, max = 10, unit, accessibilityLabel }: Props) {
  const reduced = useReducedMotion();
  const [direction, setDirection] = useState<1 | -1 | 0>(0);

  const step = (delta: 1 | -1) => {
    const next = Math.min(max, Math.max(min, value + delta));
    if (next === value) return;
    setDirection(delta);
    onChange(next);
  };

  const onAccessibilityAction = (event: AccessibilityActionEvent) => {
    if (event.nativeEvent.actionName === 'increment') step(1);
    if (event.nativeEvent.actionName === 'decrement') step(-1);
  };

  return (
    <View
      style={styles.row}
      accessible
      accessibilityRole="adjustable"
      aria-label={accessibilityLabel}
      aria-valuemin={min}
      aria-valuemax={max}
      aria-valuenow={value}
      aria-valuetext={`${value} ${unit(value)}`}
      accessibilityActions={[{ name: 'increment' }, { name: 'decrement' }]}
      onAccessibilityAction={onAccessibilityAction}
    >
      <StepButton icon="remove" label="Scade" disabled={value <= min} onPress={() => step(-1)} />

      <View style={styles.value}>
        <Animated.Text
          // Cifra se remontează la fiecare valoare, deci animația de intrare rulează la fiecare pas.
          key={value}
          style={[
            styles.number,
            direction !== 0 &&
              !reduced && {
                animationName: direction > 0 ? FROM_BELOW : FROM_ABOVE,
                animationDuration: '140ms',
                animationTimingFunction: EASE_OUT,
              },
          ]}
        >
          {value}
        </Animated.Text>
        <Text style={styles.unit}>{unit(value)}</Text>
      </View>

      <StepButton icon="add" label="Adaugă" disabled={value >= max} onPress={() => step(1)} />
    </View>
  );
}

type StepButtonProps = {
  icon: 'add' | 'remove';
  label: string;
  disabled: boolean;
  onPress: () => void;
};

function StepButton({ icon, label, disabled, onPress }: StepButtonProps) {
  const reduced = useReducedMotion();
  const [pressed, setPressed] = useState(false);

  return (
    <Pressable
      onPress={onPress}
      onPressIn={() => setPressed(true)}
      onPressOut={() => setPressed(false)}
      disabled={disabled}
      pressRetentionOffset={16}
      role="button"
      aria-label={label}
      aria-disabled={disabled}
    >
      <Animated.View
        style={[
          styles.button,
          disabled && styles.buttonDisabled,
          pressed && (reduced ? styles.pressedReduced : styles.pressed),
        ]}
      >
        <Ionicons name={icon} size={22} color={disabled ? colors.faint : colors.ink} />
      </Animated.View>
    </Pressable>
  );
}

const BUTTON = 48;

const styles = css.create({
  row: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', gap: space.md },
  value: { flex: 1, alignItems: 'center', overflow: 'hidden' },
  number: {
    fontSize: 34,
    lineHeight: 40,
    fontWeight: '700',
    letterSpacing: -0.6,
    color: colors.ink,
    fontVariant: ['tabular-nums'],
  },
  unit: { fontSize: 14, color: colors.muted },

  // 48 pt: peste ținta minimă de 44 pt, apăsat des, cu degetul mare.
  button: {
    width: BUTTON,
    height: BUTTON,
    borderRadius: BUTTON / 2,
    alignItems: 'center',
    justifyContent: 'center',
    backgroundColor: colors.background,
    borderWidth: 1,
    borderColor: colors.line,
    opacity: 1,
    transform: [{ scale: 1 }],
    transitionProperty: ['transform', 'opacity'],
    transitionDuration: [ms.press, ms.state],
    transitionTimingFunction: EASE_OUT,
  },
  buttonDisabled: { opacity: 0.5 },
  pressed: { transform: [{ scale: 0.92 }] },
  pressedReduced: { opacity: 0.6 },
});
