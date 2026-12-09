import Ionicons from '@expo/vector-icons/Ionicons';
import { useState, type ComponentProps } from 'react';
import { Pressable } from 'react-native';
import Animated, { css, useReducedMotion } from 'react-native-reanimated';

import { EASE_OUT, ms } from '@/lib/motion';
import { colors, space } from '@/lib/theme';

type Props = {
  label: string;
  onPress: () => void;
  disabled?: boolean;
  /** Iconiță după text, doar cât butonul e activ (ex. săgeata „mai departe”). */
  icon?: ComponentProps<typeof Ionicons>['name'];
  accessibilityHint?: string;
};

/**
 * Butonul principal al unui ecran: plin, înalt de 56 pt, cât tot rândul.
 * Inactiv, eticheta spune ce lipsește (ex. „Alege un magazin”), nu doar că nu se poate apăsa.
 */
export function PrimaryButton({ label, onPress, disabled = false, icon, accessibilityHint }: Props) {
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
      accessibilityHint={accessibilityHint}
    >
      <Animated.View
        style={[
          styles.button,
          disabled && styles.buttonDisabled,
          pressed && (reduced ? styles.pressedReduced : styles.pressed),
        ]}
      >
        <Animated.Text style={[styles.label, disabled && styles.labelDisabled]} numberOfLines={1}>
          {label}
        </Animated.Text>
        {icon && !disabled ? <Ionicons name={icon} size={20} color={colors.surface} /> : null}
      </Animated.View>
    </Pressable>
  );
}

// css.create: stiluri cu tranziții Reanimated (acceptă easing-ul ca obiect).
const styles = css.create({
  button: {
    minHeight: 56,
    paddingHorizontal: space.xl,
    borderRadius: 999,
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'center',
    gap: space.sm,
    backgroundColor: colors.ink,
    opacity: 1,
    transform: [{ scale: 1 }],
    transitionProperty: ['transform', 'opacity', 'backgroundColor'],
    transitionDuration: [ms.press, ms.press, ms.state],
    transitionTimingFunction: EASE_OUT,
  },
  buttonDisabled: { backgroundColor: colors.line },
  pressed: { transform: [{ scale: 0.97 }] },
  pressedReduced: { opacity: 0.8 },
  label: {
    fontSize: 17,
    fontWeight: '600',
    color: colors.surface,
    transitionProperty: 'color',
    transitionDuration: ms.state,
    transitionTimingFunction: EASE_OUT,
  },
  labelDisabled: { color: colors.muted },
});
