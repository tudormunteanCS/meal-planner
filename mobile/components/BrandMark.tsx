import { Image, type ImageProps } from 'expo-image';
import { StyleSheet, View } from 'react-native';

type Props = {
  source: ImageProps['source'];
  size?: number;
};

/**
 * Sigla unui brand ca iconiță de aplicație: pătrat cu colțuri continue și un contur fin,
 * ca siglele pe fundal alb (Carrefour, Mega Image) să nu se topească în cardul alb.
 * Decorativă: numele brandului e mereu scris lângă ea.
 */
export function BrandMark({ source, size = 48 }: Props) {
  const shape = { width: size, height: size, borderRadius: Math.round(size * 0.27) };

  return (
    <View style={[styles.mark, shape]} aria-hidden>
      <Image source={source} style={StyleSheet.absoluteFill} contentFit="cover" accessible={false} />
      <View style={[StyleSheet.absoluteFill, styles.stroke, { borderRadius: shape.borderRadius }]} />
    </View>
  );
}

const styles = StyleSheet.create({
  mark: { overflow: 'hidden', borderCurve: 'continuous', backgroundColor: '#FFFFFF' },
  stroke: {
    borderWidth: StyleSheet.hairlineWidth,
    borderColor: 'rgba(28, 25, 23, 0.12)',
    borderCurve: 'continuous',
    pointerEvents: 'none',
  },
});
