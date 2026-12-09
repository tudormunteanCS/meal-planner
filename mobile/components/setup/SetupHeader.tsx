import Ionicons from '@expo/vector-icons/Ionicons';
import { usePathname, useRouter } from 'expo-router';
import { useState } from 'react';
import { Pressable, Text, View } from 'react-native';
import Animated, { css, useReducedMotion } from 'react-native-reanimated';
import { useSafeAreaInsets } from 'react-native-safe-area-context';

import { Reveal } from '@/components/Reveal';
import { useRevealPhase } from '@/lib/launch';
import { EASE_OUT, ms } from '@/lib/motion';
import { SETUP_STEPS } from '@/lib/setup/steps';
import { colors, space } from '@/lib/theme';

/**
 * Antetul fluxului de configurare. Stă în app/setup/_layout, deasupra stivei: când un pas nou intră,
 * se mișcă doar conținutul, iar bara de progres rămâne pe loc și își umple segmentul.
 */
export function SetupHeader() {
  const insets = useSafeAreaInsets();
  const router = useRouter();
  const pathname = usePathname();

  const index = Math.max(
    0,
    SETUP_STEPS.findIndex((step) => step.href === pathname),
  );
  const total = SETUP_STEPS.length;
  // Din poziția pasului, nu doar din canGoBack(): antetul stă în layout, iar acolo canGoBack()
  // nu se reevaluează sigur la schimbarea pasului. canGoBack() rămâne pentru primul pas deschis din aplicație.
  const canGoBack = index > 0 || router.canGoBack();

  return (
    <Reveal index={0} style={[styles.bar, { paddingTop: insets.top + space.sm }]}>
      <BackButton visible={canGoBack} onPress={() => router.back()} />
      <View
        style={styles.progress}
        accessible
        role="progressbar"
        aria-label="Configurarea planului"
        aria-valuemin={1}
        aria-valuemax={total}
        aria-valuenow={index + 1}
        aria-valuetext={`Pasul ${index + 1} din ${total}`}
      >
        <StepProgress current={index} total={total} />
        <Text style={styles.count} allowFontScaling={false}>
          {index + 1}/{total}
        </Text>
      </View>
    </Reveal>
  );
}

function StepProgress({ current, total }: { current: number; total: number }) {
  const phase = useRevealPhase();
  const reduced = useReducedMotion();
  // Sub overlay-ul de lansare bara pornește goală și se umple odată cu intrarea ecranului.
  const shown = phase !== 'hidden';

  return (
    <View style={styles.segments}>
      {Array.from({ length: total }, (_, i) => (
        <View key={i} style={styles.track}>
          <Animated.View
            style={[styles.fill, reduced && styles.instant, { width: shown && i <= current ? '100%' : '0%' }]}
          />
        </View>
      ))}
    </View>
  );
}

function BackButton({ visible, onPress }: { visible: boolean; onPress: () => void }) {
  const reduced = useReducedMotion();
  const [pressed, setPressed] = useState(false);

  // Locul rămâne rezervat și pe primul pas, ca bara să nu sară când apare butonul.
  return (
    <Pressable
      onPress={onPress}
      onPressIn={() => setPressed(true)}
      onPressOut={() => setPressed(false)}
      disabled={!visible}
      hitSlop={8}
      role="button"
      aria-label="Înapoi"
      aria-hidden={!visible}
    >
      <Animated.View
        style={[
          styles.back,
          !visible && styles.hidden,
          pressed && (reduced ? styles.pressedReduced : styles.pressed),
        ]}
      >
        <Ionicons name="chevron-back" size={22} color={colors.ink} />
      </Animated.View>
    </Pressable>
  );
}

// css.create: stiluri cu tranziții Reanimated (acceptă easing-ul ca obiect).
const styles = css.create({
  bar: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: space.md,
    paddingHorizontal: space.lg,
    paddingBottom: space.sm,
    backgroundColor: colors.background,
  },
  back: {
    width: 44,
    height: 44,
    borderRadius: 22,
    alignItems: 'center',
    justifyContent: 'center',
    backgroundColor: colors.surface,
    borderWidth: 1,
    borderColor: colors.line,
    opacity: 1,
    transform: [{ scale: 1 }],
    transitionProperty: ['transform', 'opacity'],
    transitionDuration: [ms.press, ms.state],
    transitionTimingFunction: EASE_OUT,
  },
  hidden: { opacity: 0 },
  pressed: { transform: [{ scale: 0.94 }] },
  pressedReduced: { opacity: 0.7 },

  progress: { flex: 1, flexDirection: 'row', alignItems: 'center', gap: space.md },
  segments: { flex: 1, flexDirection: 'row', gap: space.xs },
  track: { flex: 1, height: 4, borderRadius: 2, overflow: 'hidden', backgroundColor: colors.line },
  // Absolut și fără copii: lățimea se poate anima fără să re-așeze nimic în jur.
  fill: {
    position: 'absolute',
    top: 0,
    bottom: 0,
    left: 0,
    borderRadius: 2,
    backgroundColor: colors.accent,
    transitionProperty: 'width',
    transitionDuration: ms.fill,
    transitionTimingFunction: EASE_OUT,
  },
  instant: { transitionDuration: '0ms' },
  count: { minWidth: 28, textAlign: 'right', fontSize: 13, fontWeight: '600', color: colors.muted, fontVariant: ['tabular-nums'] },
});
