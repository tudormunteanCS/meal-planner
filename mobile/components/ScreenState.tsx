import { StyleSheet, Text, View } from 'react-native';

import { ApiError } from '@/lib/api';
import { InvalidFiltersError } from '@/lib/filters';
import { colors, radius, space } from '@/lib/theme';

import { PressableScale } from './PressableScale';

export function ErrorState({ error, onRetry }: { error: unknown; onRetry: () => void }) {
  const detail =
    error instanceof ApiError || error instanceof InvalidFiltersError
      ? error.message
      : 'Nu ne-am putut conecta la server. Verifică EXPO_PUBLIC_API_URL și că backend-ul rulează.';

  return (
    <View style={styles.center}>
      <Text style={styles.title}>Ceva n-a mers</Text>
      <Text style={styles.detail}>{detail}</Text>
      <PressableScale onPress={onRetry} style={styles.button} accessibilityRole="button">
        <Text style={styles.buttonText}>Încearcă din nou</Text>
      </PressableScale>
    </View>
  );
}

/** Schelet static (fără shimmer): conturul conținutului, ca trecerea la date să nu sară. */
export function CardSkeleton() {
  return (
    <View style={styles.skeleton} accessibilityLabel="Se încarcă">
      <View style={styles.skeletonImage} />
      <View style={styles.skeletonBody}>
        <View style={[styles.skeletonLine, { width: '80%' }]} />
        <View style={[styles.skeletonLine, { width: '55%', height: 12 }]} />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  center: { flex: 1, alignItems: 'center', justifyContent: 'center', padding: space.xxl, gap: space.sm },
  title: { fontSize: 17, fontWeight: '600', color: colors.ink },
  detail: { fontSize: 15, color: colors.muted, textAlign: 'center', lineHeight: 21 },
  button: {
    marginTop: space.md,
    paddingHorizontal: space.xl,
    paddingVertical: space.md,
    borderRadius: 999,
    backgroundColor: colors.ink,
  },
  buttonText: { color: colors.surface, fontSize: 15, fontWeight: '600' },
  // Aceeași formă ca RecipeCard: poza în stânga, textul în dreapta.
  skeleton: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: space.md,
    padding: space.md,
    borderRadius: radius.lg,
    borderWidth: StyleSheet.hairlineWidth,
    borderColor: colors.line,
    backgroundColor: colors.surface,
  },
  skeletonImage: { width: 116, height: 116, borderRadius: radius.md, backgroundColor: colors.placeholder },
  skeletonBody: { flex: 1, gap: space.sm },
  skeletonLine: { height: 16, borderRadius: 6, backgroundColor: colors.placeholder },
});
