"""Query-urile API-ului, construite dinamic după filtrele din request, fără SQL injection.

Regula, singura care contează:
  * textul SQL se compune DOAR din bucăți scrise în cod: `Where.add` primește `LiteralString`
    (un type checker refuză un str construit la rulare, ex. un f-string cu o valoare din request);
  * valorile din request ajung DOAR ca parametri legați, `%(nume)s`. psycopg 3 le trimite separat de
    textul query-ului (protocolul extins Postgres: query-ul și valorile în mesaje diferite), deci o
    valoare ca  lidl_ro' OR '1'='1  e comparată ca text, nu interpretată ca SQL;
  * numele de tabele/coloane nu vin niciodată din request. Dacă va fi nevoie (ex. sortare aleasă de
    utilizator), doar printr-o listă albă de `sql.Identifier`, niciodată prin concatenare.

Fiecare funcție `*_query` întoarce (query, params), gata pentru `conn.execute(query, params)`.
"""

from __future__ import annotations

from collections.abc import Sequence
from typing import Any, LiteralString

from psycopg import sql

from .filters import PlanFilters, RecipeFilters


class Where:
    """Condiții unite cu AND, adăugate după ce filtre există în request.

    >>> w = Where().add("r.is_active").add("r.chain = %(store)s", store="lidl_ro")
    """

    def __init__(self) -> None:
        self._conditions: list[sql.Composable] = []
        self.params: dict[str, Any] = {}

    def add(self, condition: LiteralString, **params: Any) -> Where:
        for name, value in params.items():
            if f"%({name})s" not in condition:
                raise ValueError(f"Parametrul {name!r} nu apare în condiția {condition!r}")
            if name in self.params and self.params[name] != value:
                raise ValueError(f"Parametrul {name!r} are deja altă valoare")
        self._conditions.append(sql.SQL(condition))
        self.params.update(params)
        return self

    def __bool__(self) -> bool:
        return bool(self._conditions)

    def sql(self) -> sql.Composable:
        if not self._conditions:
            return sql.SQL("TRUE")
        return sql.SQL(" AND ").join(sql.SQL("({})").format(c) for c in self._conditions)


def _query(
    template: LiteralString, where: Where, **params: Any
) -> tuple[sql.Composed, dict[str, Any]]:
    """`params`: valori legate din afara WHERE-ului (ex. `LIMIT %(limit)s`), verificate ca la `Where.add`."""
    for name in params:
        if f"%({name})s" not in template:
            raise ValueError(f"Parametrul {name!r} nu apare în query")
        if name in where.params:
            raise ValueError(f"Parametrul {name!r} e deja în WHERE")
    return sql.SQL(template).format(where=where.sql()), {**where.params, **params}


# ------------------------------------------------------------------- magazin

def store_query(filters: PlanFilters) -> tuple[sql.Composed, dict[str, Any]]:
    """Lanțul cerut există în catalog.store_chain?"""
    where = Where().add("code = %(store)s", store=filters.store)
    return _query("SELECT id, code, name FROM catalog.store_chain WHERE {where}", where)


# -------------------------------------------------------------------- rețete

# Ordinea planului: rețetele active ale magazinului după id. Ce rețete intră efectiv (limit, buget) alege
# app/plan.py din plan_candidates_query; recipes_query primește apoi slug-urile alese.
# LIMIT NULL în Postgres = fără limită, deci `limit` lipsă înseamnă toate rețetele.
_PLAN_ORDER: LiteralString = "ORDER BY id LIMIT %(limit)s"


def _plan_where(filters: PlanFilters, slugs: Sequence[str] | None = None) -> Where:
    where = Where().add("is_active").add("chain = %(store)s", store=filters.store)
    if slugs is not None:
        where.add("slug = ANY (%(slugs)s)", slugs=list(slugs))
    return where


# Factorul cu care se înmulțesc cantitățile și costul unei rețete `r`: porțiile cerute / porțiile pentru
# care sunt scrise cantitățile (după sql/007 toate sunt 1, dar formula nu depinde de asta).
# servings lipsă → NULL / x = NULL → 1: rețeta exact cum e în bază.
_SCALE: LiteralString = "coalesce(%(servings)s::numeric / r.servings, 1)"


def recipes_query(
    filters: PlanFilters, slugs: Sequence[str] | None = None
) -> tuple[sql.Composed, dict[str, Any]]:
    """Rețetele planului cu costul și produsele magazinului ales (planner.recipe_detail are un rând per lanț),
    scalate la `filters.servings` porții: cantitățile și costul fiecărui ingredient, costul rețetei.

    Costul și nutriția pe porție nu depind de numărul de porții. display_text („2 linguri”) e scris pentru
    cantitatea din bază, deci la alt număr de porții dispare și aplicația afișează cantitatea scalată.
    """
    return _query(
        """
        SELECT r.id, r.slug, r.name_ro, r.description,
               coalesce(%(servings)s::int, r.servings)        AS servings,
               r.prep_minutes, r.cook_minutes, r.steps, r.tags,
               coalesce(scaled.ingredients, '[]'::jsonb)      AS ingredients,
               round(r.estimated_cost_ron * s.k, 2)           AS estimated_cost_ron,
               r.estimated_cost_per_serving_ron, r.cost_complete,
               r.kcal_per_serving, r.protein_g_per_serving, r.fat_g_per_serving, r.carbs_g_per_serving,
               r.fiber_g_per_serving, r.nutrition_complete, r.nutrition_source, r.image_path, r.image_sha256
        FROM planner.recipe_detail r
        CROSS JOIN LATERAL (SELECT """
        + _SCALE
        + """ AS k) s
        CROSS JOIN LATERAL (
            SELECT jsonb_agg(
                     e || jsonb_build_object(
                       'quantity',              round((e->>'quantity')::numeric * s.k, 2),
                       'quantity_default_unit', round((e->>'quantity_default_unit')::numeric * s.k, 2),
                       'estimated_cost_ron',    round((e->>'estimated_cost_ron')::numeric * s.k, 2),
                       'display_text',          CASE WHEN s.k = 1 THEN e->'display_text' ELSE 'null'::jsonb END
                     ) ORDER BY x.ord) AS ingredients
            FROM jsonb_array_elements(r.ingredients) WITH ORDINALITY AS x(e, ord)
        ) scaled
        WHERE {where}
        """
        + _PLAN_ORDER,
        _plan_where(filters, slugs),
        limit=filters.limit,
        servings=filters.servings,
    )


def plan_candidates_query(filters: PlanFilters) -> tuple[sql.Composed, dict[str, Any]]:
    """Toate rețetele active ale magazinului, în ordinea planului, cu costul la `filters.servings` porții.

    Fără LIMIT: alegerea (câte, ce încape în buget) o face app/plan.py. Costul e calculat exact ca
    estimated_cost_ron din recipes_query, ca suma rețetelor alese să fie suma costurilor afișate.
    """
    return _query(
        """
        SELECT r.slug, round(r.estimated_cost_ron * s.k, 2) AS cost
        FROM planner.recipe_detail r
        CROSS JOIN LATERAL (SELECT """
        + _SCALE
        + """ AS k) s
        WHERE {where}
        ORDER BY r.id
        """,
        _plan_where(filters),
        servings=filters.servings,
    )


def active_slugs_query(slugs: Sequence[str]) -> tuple[sql.Composed, dict[str, Any]]:
    """Care dintre `slugs` sunt rețete active (ca să răspundem 404 pentru celelalte)."""
    where = Where().add("is_active").add("slug = ANY (%(slugs)s)", slugs=list(slugs))
    return _query("SELECT slug FROM planner.recipe WHERE {where} ORDER BY id", where)


# ------------------------------------------------------- lista de cumpărături

def needs_query(filters: PlanFilters, slugs: Sequence[str]) -> tuple[sql.Composed, dict[str, Any]]:
    """Cantitățile obligatorii din rețete, scalate la `filters.servings` porții fiecare (ca în recipes_query)
    și însumate pe ingredient, în default_unit-ul lui.

    quantity_default_unit e NULL când unitatea rețetei nu se poate converti (lipsește grams_per_piece etc.).
    Filtrul pe lanț e obligatoriu: fără el, fiecare ingredient s-ar aduna o dată pentru fiecare lanț.
    """
    where = (
        Where()
        .add("r.is_active")
        .add("r.chain = %(store)s", store=filters.store)
        .add("r.slug = ANY (%(slugs)s)", slugs=list(slugs))
        .add("NOT (e->>'is_optional')::boolean")
    )
    return _query(
        """
        SELECT (e->'ingredient'->>'id')::int                  AS ingredient_id,
               e->'ingredient'->>'slug'                       AS slug,
               e->'ingredient'->>'name_ro'                    AS name,
               e->'ingredient'->>'default_unit'               AS default_unit,
               (e->'ingredient'->>'grams_per_piece')::numeric AS grams_per_piece,
               (e->'ingredient'->>'grams_per_ml')::numeric    AS grams_per_ml,
               (e->'ingredient'->>'is_pantry')::boolean       AS is_pantry,
               sum((e->>'quantity_default_unit')::numeric * """
        + _SCALE
        + """) AS needed,
               bool_or(e->>'quantity_default_unit' IS NULL)   AS unconvertible,
               array_agg(DISTINCT r.slug ORDER BY r.slug)     AS used_in
        FROM planner.recipe_detail r
        CROSS JOIN LATERAL jsonb_array_elements(r.ingredients) e
        WHERE {where}
        GROUP BY 1, 2, 3, 4, 5, 6, 7
        ORDER BY name
        """,
        where,
        servings=filters.servings,
    )


def options_query(
    filters: PlanFilters, ingredient_ids: Sequence[int]
) -> tuple[sql.Composed, dict[str, Any]]:
    """Toate produsele confirmate ale magazinului ales pentru ingredientele date (nu doar cel mai
    ieftin pe kg: pentru 200 ml de ulei, sticla de 1 l e mai ieftină decât bidonul de 5 l)."""
    where = (
        Where()
        .add("pi.confirmed")
        .add("pi.ingredient_id = ANY (%(ids)s)", ids=list(ingredient_ids))
        .add("pf.chain = %(store)s", store=filters.store)
    )
    return _query(
        """
        SELECT pi.ingredient_id, pf.id AS product_id, pf.name_raw AS name, pf.size_raw, pf.category,
               pf.price_ron, pf.pack_qty, pf.pack_unit::text AS pack_unit, p.sold_by_weight,
               pf.price_per_unit, pf.per_unit
        FROM planner.product_ingredient pi
        JOIN catalog.product_food pf ON pf.id = pi.product_id
        JOIN catalog.product p       ON p.id = pi.product_id
        WHERE {where}
        """,
        where,
    )
