"""Общий SCD Type 2 для атрибутов якорей и свойств версий связей."""

from datetime import timedelta

from psycopg import sql

from etl.metadata import ENTITIES


def resolve_value(attribute, value, knots):
    """Преобразует код справочника в технический идентификатор без подстановки неизвестных значений."""
    if attribute.knot and value is not None:
        try:
            return knots[attribute.knot][value]
        except KeyError as error:
            raise ValueError(f"Неизвестный код {attribute.knot}: {value}") from error
    return value


def historize(conn, table, owner_column, owner_id, value, load_date, audit, business_key):
    """Историзирует одно значение; None явно прекращает необязательное свойство."""
    # Сравнение в PostgreSQL корректно обрабатывает NULL и типы дат/денежных сумм.
    current = conn.execute(
        sql.SQL("""SELECT value, valid_from, value IS DISTINCT FROM %s
                   FROM anchor.{} WHERE {} = %s AND valid_to IS NULL FOR UPDATE""").format(
            sql.Identifier(table), sql.Identifier(owner_column)), (value, owner_id),
    ).fetchone()
    if (current is None and value is None) or (current is not None and not current[2]):
        audit.count(table, "skipped")
        return
    if current:
        # Два изменения в один день дали бы отрицательный интервал у старой версии.
        if current[1] >= load_date:
            raise ValueError(f"Нельзя переписать уже существующую дату атрибута {table}")
        conn.execute(sql.SQL("UPDATE anchor.{} SET valid_to = %s WHERE {} = %s AND valid_to IS NULL").format(
            sql.Identifier(table), sql.Identifier(owner_column)), (load_date - timedelta(days=1), owner_id))
    else:
        last = conn.execute(sql.SQL("SELECT max(valid_from) FROM anchor.{} WHERE {} = %s").format(
            sql.Identifier(table), sql.Identifier(owner_column)), (owner_id,)).fetchone()[0]
        if last is not None and last >= load_date:
            raise ValueError(f"Запоздавшее значение атрибута {table}")
    if value is not None:
        # При снятии назначенного места закрываем историю, но не записываем NULL как значение.
        conn.execute(sql.SQL("INSERT INTO anchor.{} ({}, value, valid_from) VALUES (%s, %s, %s)").format(
            sql.Identifier(table), sql.Identifier(owner_column)), (owner_id, value, load_date))
    outcome = "deleted" if value is None else "changed" if current else "inserted"
    operation = {"deleted": "delete", "changed": "change", "inserted": "insert"}[outcome]
    audit.count(table, outcome)
    # Закрытие и вставка версии отражаются одним бизнес-событием изменения.
    audit.change(table, dict(business_key, **{owner_column: owner_id}), operation,
                 {"value": current[0]} if current else None,
                 {"value": value} if value is not None else None)


def load_attributes(conn, package, anchors, knots, audit, load_date):
    """Применяет общий алгоритм ко всем атрибутам через декларативную конфигурацию."""
    for entity in ENTITIES:
        for row in package["tables"][entity.source]:
            bk = row[entity.business_key]
            for attribute in entity.attributes:
                historize(conn, attribute.table, entity.id_column, anchors[entity.name][bk],
                          resolve_value(attribute, row[attribute.field], knots), load_date, audit,
                          {entity.business_key: bk})
