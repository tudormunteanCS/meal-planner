"""Ce rețete intră în plan: câte a cerut utilizatorul, în ordinea planului, și, dacă are buget, doar cât încape.

Funcții pure peste costurile deja scalate la porțiile cerute (vezi queries.plan_candidates_query), testate
fără bază de date. /recipes și /shopping-list aleg rețetele doar prin choose_plan, deci au mereu aceleași.

Bugetul acoperă costul estimat al rețetelor (ingredientele în cantitatea folosită, la prețul magazinului),
același cost afișat pe fiecare rețetă și folosit la estimarea bugetului. Lista de cumpărături poate costa
mai mult: cumpără pachete întregi.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass
from decimal import Decimal


@dataclass(frozen=True)
class Candidate:
    """O rețetă activă a magazinului, în ordinea planului, cu costul ei la porțiile cerute."""

    slug: str
    cost: Decimal | None  # None: rețeta n-are cost estimat (nu poate intra într-un plan cu buget)


class BudgetTooLow(Exception):
    """Nicio combinație de `recipes` rețete nu încape în buget; `min_budget` e cea mai ieftină."""

    def __init__(self, budget: Decimal, min_budget: Decimal, recipes: int) -> None:
        super().__init__(f"Bugetul {budget} e sub minimul {min_budget} pentru {recipes} rețete")
        self.budget = budget
        self.min_budget = min_budget
        self.recipes = recipes


def _priced(candidates: Sequence[Candidate]) -> list[Candidate]:
    return [c for c in candidates if c.cost is not None]


def _cheapest_sum(costs: Sequence[Decimal], n: int) -> Decimal:
    return sum(sorted(costs)[:n], Decimal(0))


def minimum_budget(candidates: Sequence[Candidate], count: int | None) -> tuple[int, Decimal | None]:
    """Cel mai mic buget cu care planul are `count` rețete (toate, fără `count`): cele mai ieftine.

    Întoarce (câte rețete, costul lor). Dacă sunt mai puține rețete cu cost decât `count`, planul le ia
    pe toate (ca LIMIT), deci minimul e pentru câte sunt. None dacă nicio rețetă n-are cost.
    """
    costs = [c.cost for c in _priced(candidates)]
    if not costs:
        return 0, None
    n = len(costs) if count is None else min(count, len(costs))
    return n, _cheapest_sum(costs, n)


def estimated_budget(candidates: Sequence[Candidate], count: int | None) -> Decimal | None:
    """Cât costă planul fără limită de buget: primele `count` rețete, în ordinea planului."""
    costs = [c.cost for c in candidates[:count] if c.cost is not None]
    return sum(costs, Decimal(0)) if costs else None


def choose_plan(candidates: Sequence[Candidate], count: int | None, budget: Decimal | None) -> list[str]:
    """Slug-urile rețetelor din plan, în ordinea planului.

    Fără buget: primele `count` (toate, fără `count`), exact ca până acum.

    Cu buget: tot `count` rețete, dacă se poate. Se parcurg în ordinea planului și se păstrează o rețetă
    doar dacă, după ea, cele mai ieftine dintre rețetele rămase încă ajung să completeze planul în buget.
    Așa planul rămâne cât mai aproape de ordinea obișnuită (înlocuiește doar rețetele prea scumpe) și are
    mereu `count` rețete când cele mai ieftine `count` încap. Altfel: BudgetTooLow cu bugetul minim.
    Fără `count`, planul are câte rețete încap (cel puțin una).
    """
    if budget is None:
        return [c.slug for c in candidates[:count]]

    priced = _priced(candidates)
    if not priced:
        return []
    costs = [c.cost for c in priced]

    if count is None:
        # Câte rețete încap, cel mult: cele mai ieftine, adunate până trec de buget.
        n = 0
        while n < len(costs) and _cheapest_sum(costs, n + 1) <= budget:
            n += 1
        if n == 0:
            raise BudgetTooLow(budget, min(costs), 1)
    else:
        n, minimum = minimum_budget(priced, count)
        assert minimum is not None
        if minimum > budget:
            raise BudgetTooLow(budget, minimum, n)

    chosen: list[str] = []
    spent = Decimal(0)
    for i, candidate in enumerate(priced):
        need = n - len(chosen)
        if need == 0:
            break
        rest = _cheapest_sum([c.cost for c in priced[i + 1 :]], need - 1)
        if spent + candidate.cost + rest <= budget:
            chosen.append(candidate.slug)
            spent += candidate.cost
    return chosen
