import { useState, type ReactNode } from 'react';
import { Animated, Pressable, type PressableProps, type StyleProp, type ViewStyle } from 'react-native';

import { duration, easing } from '@/lib/theme';
import { useReducedMotion } from '@/lib/useReducedMotion';

type Props = Omit<PressableProps, 'style' | 'children'> & {
  children: ReactNode;
  style?: StyleProp<ViewStyle>;
  /** 0.95–0.98; implicit 0.97, ca feedback-ul să fie simțit, nu văzut. */
  scaleTo?: number;
};

/**
 * Orice element apăsabil se micșorează puțin cât e ținut apăsat, ca interfața să confirme atingerea.
 * Animăm doar transform/opacity, pe native driver. Cu „Reduce Motion”, feedback-ul devine opacitate.
 */
export function PressableScale({ children, style, scaleTo = 0.97, onPressIn, onPressOut, ...rest }: Props) {
  const reducedMotion = useReducedMotion();
  const [pressed] = useState(() => new Animated.Value(0));

  const animateTo = (toValue: number, ms: number) =>
    Animated.timing(pressed, { toValue, duration: ms, easing: easing.out, useNativeDriver: true }).start();

  const animatedStyle = reducedMotion
    ? { opacity: pressed.interpolate({ inputRange: [0, 1], outputRange: [1, 0.7] }) }
    : { transform: [{ scale: pressed.interpolate({ inputRange: [0, 1], outputRange: [1, scaleTo] }) }] };

  return (
    <Pressable
      {...rest}
      onPressIn={(e) => {
        animateTo(1, duration.press);
        onPressIn?.(e);
      }}
      onPressOut={(e) => {
        animateTo(0, duration.release);
        onPressOut?.(e);
      }}
    >
      <Animated.View style={[style, animatedStyle]}>{children}</Animated.View>
    </Pressable>
  );
}
