import { BrandMark } from '@/components/BrandMark';
import { ChoiceGrid, type ChoiceOption } from '@/components/setup/ChoiceGrid';
import { SetupStep, STEP_CONTENT_REVEAL_INDEX } from '@/components/setup/SetupStep';
import { useSetupPlan } from '@/lib/setup/SetupPlanProvider';
import { STORES, type StoreId } from '@/lib/stores';

const STORE_OPTIONS: ChoiceOption<StoreId>[] = STORES.map((store) => ({
  value: store.id,
  label: store.name,
  description: store.format,
  icon: <BrandMark source={store.logo} />,
}));

export default function StoreStep() {
  const { plan, update } = useSetupPlan();

  return (
    <SetupStep
      step="store"
      title="Unde faci cumpărăturile?"
      subtitle="Îți potrivim rețetele și lista de cumpărături după produsele și prețurile magazinului ales."
      canContinue={plan.store !== null}
      blockedLabel="Alege un magazin"
    >
      <ChoiceGrid
        accessibilityLabel="Magazine"
        options={STORE_OPTIONS}
        selected={plan.store ? [plan.store] : []}
        onChange={([store]) => update({ store: store ?? null })}
        revealFrom={STEP_CONTENT_REVEAL_INDEX}
      />
    </SetupStep>
  );
}
