import type { ImageProps } from 'expo-image';

export type StoreId = 'lidl' | 'kaufland' | 'selgros' | 'auchan' | 'carrefour' | 'mega-image';

export type Store = {
  id: StoreId;
  /** Codul lanțului din catalog.store_chain. Deocamdată doar `lidl_ro` are produse importate. */
  chainCode: string;
  name: string;
  /** Formatul magazinului, afișat sub nume. */
  format: string;
  logo: ImageProps['source'];
};

// Siglele sunt ale proprietarilor lor; sursele sunt în assets/stores/CREDITS.md.
export const STORES: readonly Store[] = [
  { id: 'lidl', chainCode: 'lidl_ro', name: 'Lidl', format: 'Discounter', logo: require('../assets/stores/lidl.png') },
  {
    id: 'kaufland',
    chainCode: 'kaufland_ro',
    name: 'Kaufland',
    format: 'Hipermarket',
    logo: require('../assets/stores/kaufland.png'),
  },
  {
    id: 'selgros',
    chainCode: 'selgros_ro',
    name: 'Selgros',
    format: 'Cash & carry',
    logo: require('../assets/stores/selgros.png'),
  },
  { id: 'auchan', chainCode: 'auchan_ro', name: 'Auchan', format: 'Hipermarket', logo: require('../assets/stores/auchan.png') },
  {
    id: 'carrefour',
    chainCode: 'carrefour_ro',
    name: 'Carrefour',
    format: 'Hipermarket',
    logo: require('../assets/stores/carrefour.png'),
  },
  {
    id: 'mega-image',
    chainCode: 'mega_image_ro',
    name: 'Mega Image',
    format: 'Supermarket',
    logo: require('../assets/stores/mega-image.png'),
  },
];

export function storeById(id: StoreId | null): Store | undefined {
  return id ? STORES.find((store) => store.id === id) : undefined;
}
