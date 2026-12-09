import { Easing } from 'react-native';

export const colors = {
  background: '#FAFAF9',
  surface: '#FFFFFF',
  ink: '#1C1917',
  muted: '#78716C',
  faint: '#A8A29E',
  line: '#E7E5E4',
  placeholder: '#EFEDEA',
  accent: '#3F6212',
  accentSoft: '#F3F6EC', // accent ~6% peste alb: fundalul unei opțiuni alese
  danger: '#B91C1C',
} as const;

export const space = { xs: 4, sm: 8, md: 12, lg: 16, xl: 24, xxl: 32 } as const;
export const radius = { md: 12, lg: 20 } as const;

// Curbele din ghidul lui Emil Kowalski: ease-out puternic pentru intrări și feedback la apăsare.
// Easing-urile implicite sunt prea slabe; ease-in nu se folosește în UI.
export const easing = {
  out: Easing.bezier(0.23, 1, 0.32, 1),
  inOut: Easing.bezier(0.77, 0, 0.175, 1),
};

export const duration = {
  press: 160, // feedback la apăsare: 100–160 ms
  release: 200,
  enter: 300,
} as const;
