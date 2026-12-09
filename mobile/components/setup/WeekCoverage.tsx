import { Text, View } from 'react-native';
import Animated, { css } from 'react-native-reanimated';

import { formatPortions, WEEKDAYS } from '@/lib/format';
import { DAYS_IN_WEEK, MEALS_PER_DAY } from '@/lib/setup/SetupPlanProvider';
import { EASE_OUT, ms } from '@/lib/motion';
import { colors, radius, space } from '@/lib/theme';

type Props = {
  /** Porțiile gătite în săptămână: oameni × mese dintr-o rețetă × rețete. */
  servings: number;
  /** Mesele gătite ale unei persoane în săptămână: rețete × mese dintr-o rețetă. */
  mealsPerPerson: number;
};

/** 1 -> "1", 1.5 -> "1,5". */
function formatDays(days: number): string {
  return String(Number(days.toFixed(1))).replace('.', ',');
}

function daysSentence(mealsPerPerson: number): string {
  const days = mealsPerPerson / MEALS_PER_DAY;
  const perDay = `la ${MEALS_PER_DAY} mese pe zi`;
  if (days < DAYS_IN_WEEK) return `Ajung pentru ${formatDays(days)} ${days === 1 ? 'zi' : 'zile'} din ${DAYS_IN_WEEK}, ${perDay}.`;
  if (days === DAYS_IN_WEEK) return `Ajung pentru toată săptămâna, ${perDay}.`;
  const extra = mealsPerPerson - DAYS_IN_WEEK * MEALS_PER_DAY;
  return `Ajung pentru toată săptămâna, ${perDay}, și încă ${extra} ${extra === 1 ? 'masă' : 'mese'}.`;
}

/**
 * Săptămâna L–D: fiecare zi se umple cu cât o acoperă mâncarea gătită (MEALS_PER_DAY mese pe zi),
 * deci o zi cu o singură masă e plină pe jumătate. Doar culoarea se schimbă (fără layout), în
 * cascadă scurtă de la luni spre duminică. Textul de sub ea e ce citește cititorul de ecran.
 */
export function WeekCoverage({ servings, mealsPerPerson }: Props) {
  const days = mealsPerPerson / MEALS_PER_DAY;
  const sentence = daysSentence(mealsPerPerson);

  return (
    <View style={styles.wrap}>
      <View style={styles.week} aria-hidden>
        {WEEKDAYS.map((day, i) => {
          const fill = Math.min(1, Math.max(0, days - i)); // 0, 0,5 sau 1
          return (
            <View key={day} style={styles.day}>
              <Animated.View style={[styles.cell, fill === 1 && styles.cellOn, { transitionDelay: `${i * 25}ms` }]}>
                <Animated.View
                  style={[styles.half, fill > 0 && fill < 1 && styles.halfOn, { transitionDelay: `${i * 25}ms` }]}
                />
              </Animated.View>
              <Text style={[styles.letter, fill > 0 && styles.letterOn]} allowFontScaling={false}>
                {day[0]}
              </Text>
            </View>
          );
        })}
      </View>
      <View
        style={styles.captionWrap}
        accessible
        aria-label={`${formatPortions(servings)} gătite săptămâna asta. ${sentence}`}
        accessibilityLiveRegion="polite"
      >
        <Text style={styles.caption}>
          <Text style={styles.captionStrong}>{formatPortions(servings)}</Text> gătite săptămâna asta
        </Text>
        <Text style={styles.captionMuted}>{sentence}</Text>
      </View>
    </View>
  );
}

const styles = css.create({
  wrap: {
    padding: space.lg,
    gap: space.md,
    borderRadius: radius.lg,
    borderCurve: 'continuous',
    backgroundColor: colors.accentSoft,
  },
  week: { flexDirection: 'row', gap: space.sm },
  day: { flex: 1, alignItems: 'center', gap: space.xs },
  cell: {
    width: '100%',
    height: 32,
    borderRadius: 9,
    borderCurve: 'continuous',
    backgroundColor: colors.line,
    overflow: 'hidden',
    transitionProperty: 'backgroundColor',
    transitionDuration: ms.state,
    transitionTimingFunction: EASE_OUT,
  },
  cellOn: { backgroundColor: colors.accent },
  // Jumătatea stângă a unei zile cu o singură masă: strat separat, tot doar opacitate.
  half: {
    position: 'absolute',
    left: 0,
    top: 0,
    bottom: 0,
    width: '50%',
    backgroundColor: colors.accent,
    opacity: 0,
    transitionProperty: 'opacity',
    transitionDuration: ms.state,
    transitionTimingFunction: EASE_OUT,
  },
  halfOn: { opacity: 1 },
  letter: { fontSize: 12, fontWeight: '600', color: colors.muted },
  letterOn: { color: colors.accent },
  captionWrap: { gap: 2 },
  caption: { fontSize: 15, lineHeight: 20, color: colors.ink },
  captionStrong: { fontWeight: '700', color: colors.accent, fontVariant: ['tabular-nums'] },
  captionMuted: { fontSize: 14, lineHeight: 19, color: colors.muted },
});
