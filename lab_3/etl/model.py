"""Восстановление состояния физических таблиц якорной модели на заданную дату."""

from psycopg import sql

from etl.anchor_loader import anchor_maps
from etl.db import normalize
from etl.metadata import ENTITIES, KEYS, KNOT_NAMES, TABLES, TIES


def values_at(conn, table, owner_column, load_date):
    """Читает действовавшие значения атрибута с обеими включительными границами."""
    rows = conn.execute(sql.SQL("""SELECT {}, value FROM anchor.{}
                                  WHERE valid_from <= %s AND (valid_to IS NULL OR valid_to >= %s)""").format(
        sql.Identifier(owner_column), sql.Identifier(table)), (load_date, load_date)).fetchall()
    values = {}
    for owner, value in rows:
        if owner in values:
            raise ValueError(f"Пересекающиеся значения атрибута {table}")
        values[owner] = value
    return values


def read_model(conn, load_date):
    """Восстанавливает сущности и отношения, исключая ещё не появившиеся на дату якоря."""
    anchors = anchor_maps(conn)
    reverse = {name: {identity: bk for bk, identity in mapping.items()} for name, mapping in anchors.items()}
    knots = {name: dict(conn.execute(sql.SQL("SELECT {}, code FROM anchor.{}").format(
        sql.Identifier(f"{name}_id"), sql.Identifier(f"knot_{name}"))).fetchall()) for name in KNOT_NAMES}
    state = {table: {} for table in TABLES}
    for entity in ENTITIES:
        rows = {}
        # Якоря не имеют собственной даты: на историческую дату включаем только известные тогда атрибуты.
        for attribute in entity.attributes:
            for identity, value in values_at(conn, attribute.table, entity.id_column, load_date).items():
                bk = reverse[entity.name][identity]
                row = rows.setdefault(identity, {entity.business_key: bk})
                row[attribute.field] = knots[attribute.knot][value] if attribute.knot else normalize(value)
        state[entity.source] = {(row[entity.business_key],): row for row in rows.values()}
    for tie in TIES:
        # Свойства соединяются через tie_id конкретной версии, а не через текущую связь владельца.
        props = {attribute.field: values_at(conn, attribute.table, "tie_id", load_date) for attribute in tie.properties}
        cursor = conn.execute(sql.SQL("""SELECT * FROM anchor.{}
                                        WHERE valid_from <= %s AND (valid_to IS NULL OR valid_to >= %s)""").format(
            sql.Identifier(f"tie_{tie.name}")), (load_date, load_date))
        names = [column.name for column in cursor.description]
        for values in cursor.fetchall():
            physical = dict(zip(names, values))
            row = {f"{tie.owner}_bk": reverse[tie.owner][physical[f"{tie.owner}_id"]],
                   f"{tie.target}_bk": reverse[tie.target][physical[f"{tie.target}_id"]], "operation": "upsert"}
            if tie.slot:
                row[tie.slot] = physical[tie.slot]
            for attribute in tie.properties:
                value = props[attribute.field].get(physical["tie_id"])
                row[attribute.field] = knots[attribute.knot][value] if attribute.knot and value is not None else normalize(value)
            identity = tuple(row[column] for column in KEYS[tie.source])
            if identity in state[tie.source]:
                raise ValueError(f"Пересекающиеся версии отношения {tie.name}")
            state[tie.source][identity] = row
    return state
