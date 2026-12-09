"""Alegerea rețetelor din plan (app/plan.py): limită, buget, bugetul minim. Fără bază de date."""

from decimal import Decimal
from itertools import combinations

import pytest

from app.plan import BudgetTooLow, Candidate, choose_plan, estimated_budget, minimum_budget


def plan(*costs: float | None) -> list[Candidate]:
    """Rețete r0, r1, ... în ordinea planului, cu costurile date."""
    return [Candidate(f"r{i}", None if c is None else Decimal(str(c))) for i, c in enumerate(costs)]


def cost(candidates: list[Candidate], slugs: list[str]) -> Decimal:
    by_slug = {c.slug: c.cost for c in candidates}
    return sum((by_slug[s] for s in slugs), Decimal(0))


# ------------------------------------------------------------- fără buget

def test_without_budget_takes_the_first_recipes_like_before():
    c = plan(30, 10, 20, 5)
    assert choose_plan(c, 2, None) == ["r0", "r1"]
    assert choose_plan(c, None, None) == ["r0", "r1", "r2", "r3"]
    assert choose_plan(c, 10, None) == ["r0", "r1", "r2", "r3"]  # mai puține decât limit: toate


def test_without_budget_keeps_recipes_without_cost():
    assert choose_plan(plan(None, 10), 2, None) == ["r0", "r1"]


# --------------------------------------------------------------- cu buget

def test_budget_that_fits_the_usual_plan_changes_nothing():
    c = plan(10, 20, 30, 5)
    assert choose_plan(c, 3, Decimal(60)) == ["r0", "r1", "r2"]


def test_budget_replaces_only_the_recipes_that_do_not_fit():
    c = plan(10, 50, 20, 5, 8)
    chosen = choose_plan(c, 3, Decimal(40))
    assert chosen == ["r0", "r2", "r3"]  # r1 prea scumpă; restul în ordinea planului
    assert cost(c, chosen) <= 40


def test_budget_equal_to_the_minimum_takes_the_cheapest():
    c = plan(10, 50, 20, 5, 8)
    assert choose_plan(c, 3, Decimal(23)) == ["r0", "r3", "r4"]


def test_budget_below_the_minimum_reports_it():
    c = plan(10, 50, 20, 5, 8)
    with pytest.raises(BudgetTooLow) as exc:
        choose_plan(c, 3, Decimal("22.99"))
    assert exc.value.min_budget == Decimal(23)
    assert exc.value.recipes == 3


def test_minimum_counts_only_the_recipes_that_exist():
    c = plan(10, 50)
    with pytest.raises(BudgetTooLow) as exc:
        choose_plan(c, 5, Decimal(30))
    assert (exc.value.min_budget, exc.value.recipes) == (Decimal(60), 2)


def test_recipes_without_cost_are_left_out_when_there_is_a_budget():
    c = plan(None, 10, 20)
    assert choose_plan(c, 2, Decimal(100)) == ["r1", "r2"]
    assert minimum_budget(c, 2) == (2, Decimal(30))


def test_no_priced_recipes_means_an_empty_plan():
    assert choose_plan(plan(None, None), 2, Decimal(100)) == []
    assert minimum_budget(plan(None), 2) == (0, None)


def test_without_limit_takes_as_many_as_fit():
    c = plan(10, 50, 20, 5, 8)
    chosen = choose_plan(c, None, Decimal(25))
    assert len(chosen) == 3 and cost(c, chosen) <= 25
    with pytest.raises(BudgetTooLow) as exc:
        choose_plan(c, None, Decimal(4))
    assert (exc.value.min_budget, exc.value.recipes) == (Decimal(5), 1)


@pytest.mark.parametrize("seed", range(40))
def test_greedy_choice_is_always_full_and_within_budget(seed):
    """Comparat cu forța brută: dacă vreo combinație de `count` rețete încape, alegerea are `count`
    rețete, încape și e în ordinea planului; dacă nu, BudgetTooLow cu minimul exact."""
    import random

    rng = random.Random(seed)
    c = plan(*[round(rng.uniform(1, 40), 2) for _ in range(rng.randint(1, 9))])
    count = rng.randint(1, 6)
    budget = Decimal(rng.randint(1, 120))
    n = min(count, len(c))
    feasible = [combo for combo in combinations(c, n) if sum(x.cost for x in combo) <= budget]
    if not feasible:
        with pytest.raises(BudgetTooLow) as exc:
            choose_plan(c, count, budget)
        assert exc.value.min_budget == min(sum(x.cost for x in combo) for combo in combinations(c, n))
        return
    chosen = choose_plan(c, count, budget)
    assert len(chosen) == n
    assert cost(c, chosen) <= budget
    order = [x.slug for x in c]
    assert chosen == sorted(chosen, key=order.index)


# ---------------------------------------------------------------- /budget

def test_minimum_and_estimate():
    c = plan(10, 50, 20, 5, 8)
    assert minimum_budget(c, 3) == (3, Decimal(23))
    assert estimated_budget(c, 3) == Decimal(80)
    assert minimum_budget(c, None) == (5, Decimal(93))
    assert estimated_budget(c, None) == Decimal(93)
    assert estimated_budget(plan(None), 1) is None
