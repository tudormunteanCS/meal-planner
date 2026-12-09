import type { ReactNode } from 'react';
import { StyleSheet, Text, View } from 'react-native';

import { colors, radius, space } from '@/lib/theme';

type Props = {
  question: string;
  /** Explicație scurtă sub întrebare; poate depinde de răspuns. */
  hint?: string;
  children: ReactNode;
};

/** O întrebare dintr-un pas de configurare, cu controlul ei (stepper, comutator, opțiuni...). */
export function QuestionCard({ question, hint, children }: Props) {
  return (
    <View style={styles.card}>
      <View style={styles.text}>
        <Text style={styles.question}>{question}</Text>
        {hint ? <Text style={styles.hint}>{hint}</Text> : null}
      </View>
      {children}
    </View>
  );
}

const styles = StyleSheet.create({
  card: {
    padding: space.lg,
    gap: space.lg,
    borderRadius: radius.lg,
    borderCurve: 'continuous',
    borderWidth: 1,
    borderColor: colors.line,
    backgroundColor: colors.surface,
  },
  text: { gap: space.xs },
  question: { fontSize: 17, lineHeight: 22, fontWeight: '600', letterSpacing: -0.2, color: colors.ink },
  hint: { fontSize: 15, lineHeight: 20, color: colors.muted },
});
