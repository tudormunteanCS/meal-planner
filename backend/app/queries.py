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

from .filters import RecipeFilters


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


def _query(template: LiteralString, where: Where) -> tuple[sql.Composed, dict[str, Any]]:
    return sql.SQL(template).format(where=where.sql()), where.params


# ------------------------------------------------------------------- magazin

def store_query(filters: RecipeFilters) -> tuple[sql.Composed, dict[str, Any]]:
    """Lanțul cerut există în catalog.store_chain?"""
    where = Where().add("code = %(store)s", store=filters.store)
    return _query("SELECT id, code, name FROM catalog.store_chain WHERE {where}", where)


# -------------------------------------------------------------------- rețete

def recipes_query(
    filters: RecipeFilters, slugs: Sequence[str] | None = None
) -> tuple[sql.Composed, dict[str, Any]]:
    """Rețetele active cu costul și produsele magazinului ales (planner.recipe_detail are un rând per lanț)."""
    where = Where().add("is_active").add("chain = %(store)s", store=filters.store)
    if slugs is not None:
        where.add("slug = ANY (%(slugs)s)", slugs=list(slugs))
    return _query(
        """
        SELECT id, slug, name_ro, description, servings, prep_minutes, cook_minutes, steps, tags,
               ingredients, estimated_cost_ron, estimated_cost_per_serving_ron, cost_complete,
               kcal_per_serving, protein_g_per_serving, fat_g_per_serving, carbs_g_per_serving,
               fiber_g_per_serving, nutrition_complete, nutrition_source, image_path, image_sha256
        FROM planner.recipe_detail
        WHERE {where}
        ORDER BY id
        """,
        where,
    )


def active_slugs_query(slugs: Sequence[str] | None = None) -> tuple[sql.Composed, dict[str, Any]]:
    """Slug-urile rețetelor active: toate, sau doar cele din `slugs` care există."""
    where = Where().add("is_active")
    if slugs is not None:
        where.add("slug = ANY (%(slugs)s)", slugs=list(slugs))
    return _query("SELECT slug FROM planner.recipe WHERE {where} ORDER BY id", where)


# ------------------------------------------------------- lista de cumpărături

def needs_query(filters: RecipeFilters, slugs: Sequence[str]) -> tuple[sql.Composed, dict[str, Any]]:
    """Cantitățile obligatorii din rețete, însumate pe ingredient, în default_unit-ul lui.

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
               sum((e->>'quantity_default_unit')::numeric)    AS needed,
               bool_or(e->>'quantity_default_unit' IS NULL)   AS unconvertible,
               array_agg(DISTINCT r.slug ORDER BY r.slug)     AS used_in
        FROM planner.recipe_detail r
        CROSS JOIN LATERAL jsonb_array_elements(r.ingredients) e
        WHERE {where}
        GROUP BY 1, 2, 3, 4, 5, 6, 7
        ORDER BY name
        """,
        where,
    )


def options_query(
    filters: RecipeFilters, ingredient_ids: Sequence[int]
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
