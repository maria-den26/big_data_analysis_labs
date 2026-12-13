"""Загрузка бизнес-ключей всех якорей раньше их атрибутов и отношений."""

from psycopg import sql

from etl.metadata import ENTITIES


def anchor_maps(conn):
    """Возвращает соответствия бизнес-ключей техническим идентификаторам всех якорей."""
    return {entity.name: dict(conn.execute(sql.SQL("SELECT {}, {} FROM anchor.{}").format(
        sql.Identifier(entity.business_key), sql.Identifier(entity.id_column),
        sql.Identifier(f"anchor_{entity.name}"))).fetchall()) for entity in ENTITIES}


def load_anchors(conn, package, audit):
    """Вставляет отсутствующие ключи через ON CONFLICT DO NOTHING."""
    for entity in ENTITIES:
        table = f"anchor_{entity.name}"
        for row in package["tables"][entity.source]:
            bk = row[entity.business_key]
            # Конфликт бизнес-ключа означает существующий якорь, а не повод обновлять его идентификатор.
            inserted = conn.execute(
                sql.SQL("INSERT INTO anchor.{} ({}) VALUES (%s) ON CONFLICT ({}) DO NOTHING RETURNING {}").format(
                    sql.Identifier(table), sql.Identifier(entity.business_key), sql.Identifier(entity.business_key),
                    sql.Identifier(entity.id_column)), (bk,),
            ).fetchone()
            audit.count(table, "inserted" if inserted else "skipped")
            if inserted:
                audit.change(table, {entity.business_key: bk}, "insert", None,
                             {entity.id_column: inserted[0], entity.business_key: bk})
    return anchor_maps(conn)
