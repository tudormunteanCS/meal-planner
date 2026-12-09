import { useEffect, useState, type ReactNode } from 'react';
import { Animated, type StyleProp, type ViewStyle } from 'react-native';

import { duration, easing } from '@/lib/theme';
import { useReducedMotion } from '@/lib/useReducedMotion';

// Decalaje neuniforme și scurte (30–80 ms între elemente): lista „curge” fără să pară lentă.
const STAGGER_MS = [0, 50, 90, 120, 145, 165, 180];

export function staggerDelay(index: number): number {
  return STAGGER_MS[Math.min(index, STAGGER_MS.length - 1)] + Math.max(0, index - STAGGER_MS.length + 1) * 15;
}

type Props = {
  children: ReactNode;
  index?: number;
  style?: StyleProp<ViewStyle>;
};

/**
 * Intrare o singură dată, la montare: opacity 0 -> 1 și 8 px în sus, ease-out puternic, 300 ms.
 * Nu blochează interacțiunea. Cu „Reduce Motion” rămâne doar fade-ul, fără deplasare.
 */
export function FadeIn({ children, index = 0, style }: Props) {
  const reducedMotion = useReducedMotion();
  const [progress] = useState(() => new Animated.Value(0));

  useEffect(() => {
    const anim = Animated.timing(progress, {
      toValue: 1,
      duration: duration.enter,
      delay: staggerDelay(index),
      easing: easing.out,
      useNativeDriver: true,
    });
    anim.start();
    return () => anim.stop();
  }, [index, progress]);

  const translateY = reducedMotion ? 0 : progress.interpolate({ inputRange: [0, 1], outputRange: [8, 0] });

  return <Animated.View style={[style, { opacity: progress, transform: [{ translateY }] }]}>{children}</Animated.View>;
}
