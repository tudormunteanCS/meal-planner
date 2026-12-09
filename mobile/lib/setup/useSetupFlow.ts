import { useRouter } from 'expo-router';
import { useEffect, useRef, useState } from 'react';

import { useSetupPlan } from './SetupPlanProvider';
import { SETUP_STEPS, setupStepIndex, type SetupStepKey } from './steps';

/** Poziția unui pas în flux și trecerea la următorul (sau intrarea în aplicație, după ultimul). */
export function useSetupFlow(key: SetupStepKey) {
  const router = useRouter();
  const { completed, complete } = useSetupPlan();
  const [finishing, setFinishing] = useState(false);
  const lastPushAt = useRef(0);

  const index = setupStepIndex(key);
  const step = SETUP_STEPS[index];
  const next: (typeof SETUP_STEPS)[number] | undefined = SETUP_STEPS[index + 1];

  // Navigăm abia după ce garda din app/_layout a văzut `completed`: în același handler,
  // replace('/') ar ajunge la ruta încă protejată și ar fi redirecționat înapoi aici.
  useEffect(() => {
    if (finishing && completed) router.replace('/');
  }, [finishing, completed, router]);

  const goNext = () => {
    if (next) {
      // Un dublu-tap nu trebuie să pună pasul următor de două ori în stivă.
      const now = Date.now();
      if (now - lastPushAt.current < 600) return;
      lastPushAt.current = now;
      router.push(next.href);
    } else if (!finishing) {
      complete();
      setFinishing(true);
    }
  };

  return { step, index, total: SETUP_STEPS.length, isLast: !next, goNext };
}
