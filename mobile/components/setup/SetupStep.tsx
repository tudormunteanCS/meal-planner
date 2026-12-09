import type { ReactNode } from 'react';
import { ScrollView, StyleSheet, Text, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';

import { PrimaryButton } from '@/components/PrimaryButton';
import { Reveal } from '@/components/Reveal';
import type { SetupStepKey } from '@/lib/setup/steps';
import { useSetupFlow } from '@/lib/setup/useSetupFlow';
import { colors, space } from '@/lib/theme';

type Props = {
  step: SetupStepKey;
  title: string;
  subtitle?: string;
  children: ReactNode;
  /** false până când pasul are tot ce-i trebuie; butonul principal rămâne inactiv. */
  canContinue?: boolean;
  /** Eticheta butonului cât e inactiv: ce mai trebuie făcut (ex. „Alege un magazin”). */
  blockedLabel?: string;
  /** Implicit „Continuă”, iar pe ultimul pas „Creează planul”. */
  ctaLabel?: string;
  /** Implicit trece la pasul următor; după ultimul pas deschide aplicația. */
  onContinue?: () => void;
};

/** Cât din cascada de intrare ocupă antetul: conținutul pasului pornește de aici. */
export const STEP_CONTENT_REVEAL_INDEX = 1;
const FOOTER_REVEAL_INDEX = 5;

/**
 * Șablonul unui pas din configurarea planului: titlu, explicație, conținutul pasului și butonul
 * principal fixat jos. Bara de progres și butonul înapoi sunt în SetupHeader (app/setup/_layout).
 */
export function SetupStep({
  step,
  title,
  subtitle,
  children,
  canContinue = true,
  blockedLabel,
  ctaLabel,
  onContinue,
}: Props) {
  const insets = useSafeAreaInsets();
  const flow = useSetupFlow(step);
  const readyLabel = ctaLabel ?? (flow.isLast ? 'Creează planul' : 'Continuă');

  return (
    <View style={styles.screen}>
      <ScrollView style={styles.scroll} contentContainerStyle={styles.content}>
        <Reveal index={0} style={styles.header}>
          <Text style={styles.eyebrow}>{flow.step.label}</Text>
          <Text style={styles.title} role="heading">
            {title}
          </Text>
          {subtitle ? <Text style={styles.subtitle}>{subtitle}</Text> : null}
        </Reveal>
        {children}
      </ScrollView>

      <Reveal
        index={FOOTER_REVEAL_INDEX}
        style={[styles.footer, { paddingBottom: Math.max(insets.bottom, space.lg) }]}
      >
        <PrimaryButton
          label={canContinue ? readyLabel : (blockedLabel ?? readyLabel)}
          icon={flow.isLast ? 'sparkles' : 'arrow-forward'}
          disabled={!canContinue}
          onPress={onContinue ?? flow.goNext}
        />
      </Reveal>
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  scroll: { flex: 1 },
  content: { paddingHorizontal: space.lg, paddingTop: space.lg, paddingBottom: space.xl, gap: space.xl },
  header: { gap: space.sm, paddingHorizontal: space.xs },
  eyebrow: {
    fontSize: 13,
    fontWeight: '600',
    letterSpacing: 0.8,
    textTransform: 'uppercase',
    color: colors.accent,
  },
  title: { fontSize: 34, lineHeight: 40, fontWeight: '700', letterSpacing: -0.6, color: colors.ink },
  subtitle: { fontSize: 16, lineHeight: 22, color: colors.muted },
  footer: { paddingHorizontal: space.lg, paddingTop: space.md, backgroundColor: colors.background },
});
