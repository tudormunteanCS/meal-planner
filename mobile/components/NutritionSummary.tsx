import { StyleSheet, Text, View } from 'react-native';

import { formatGrams, formatKcal } from '@/lib/format';
import { MACROS } from '@/lib/nutrition';
import { colors, radius, space } from '@/lib/theme';
import type { Nutrition } from '@/lib/types';

import { PressableScale } from './PressableScale';

type Props = {
  nutrition: Nutrition;
  onPress: () => void;
};

/** Rândul compact de pe pagina rețetei: kcal și macronutrienții pe porție; deschide ecranul de nutriție. */
export function NutritionSummary({ nutrition, onPress }: Props) {
  const label = [
    `${formatKcal(nutrition.kcal)} pe porție`,
    ...MACROS.map((m) => `${m.label} ${formatGrams(nutrition[m.key])}`),
  ].join(', ');

  return (
    <PressableScale
      onPress={onPress}
      style={styles.card}
      accessibilityRole="button"
      accessibilityLabel={`Valori nutriționale estimate: ${label}`}
      accessibilityHint="Deschide valorile nutriționale"
    >
      <Stat value={String(Math.round(nutrition.kcal))} label="kcal" />
      {MACROS.map((m) => (
        <Stat key={m.key} value={formatGrams(nutrition[m.key])} label={m.label} />
      ))}
      <Text style={styles.chevron}>›</Text>
    </PressableScale>
  );
}

function Stat({ value, label }: { value: string; label: string }) {
  return (
    <View style={styles.stat}>
      <Text style={styles.value}>{value}</Text>
      <Text style={styles.label} numberOfLines={1}>
        {label}
      </Text>
    </View>
  );
}

const styles = StyleSheet.create({
  card: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: space.sm,
    paddingVertical: space.md,
    paddingLeft: space.lg,
    paddingRight: space.md,
    borderRadius: radius.md,
    backgroundColor: colors.surface,
    borderWidth: StyleSheet.hairlineWidth,
    borderColor: colors.line,
  },
  stat: { flex: 1, gap: 2 },
  value: { fontSize: 17, fontWeight: '600', color: colors.ink, fontVariant: ['tabular-nums'] },
  label: { fontSize: 12, color: colors.muted },
  chevron: { fontSize: 22, color: colors.faint, marginLeft: space.xs },
});
