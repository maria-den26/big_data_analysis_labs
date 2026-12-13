"""Историзация отношений по устойчивому ключу позиции и их отдельных свойств."""

from datetime import timedelta

from psycopg import sql

from etl.attribute_loader import historize, resolve_value
from etl.metadata import TIES


def close_tie(conn, tie, current, load_date, audit, business_key):
    """Закрывает свойства и родительскую версию одной транзакцией."""
    if current["valid_from"] >= load_date:
        raise ValueError(f"Нельзя переписать уже существующую дату связи {tie.name}")
    # Свойства принадлежат версии связи и не могут оставаться открытыми после её закрытия.
    for attribute in tie.properties:
        historize(conn, attribute.table, "tie_id", current["tie_id"], None, load_date, audit, business_key)
    conn.execute(sql.SQL("UPDATE anchor.{} SET valid_to = %s WHERE tie_id = %s").format(
        sql.Identifier(f"tie_{tie.name}")), (load_date - timedelta(days=1), current["tie_id"]))


def load_ties(conn, package, anchors, knots, audit, load_date):
    """Отличает замену участника, изменение свойства, добавление и явное удаление позиции."""
    for tie in TIES:
        table = f"tie_{tie.name}"
        target_column = f"{tie.target}_id"
        columns = (*tie.key_columns, target_column)
        for row in package["tables"][tie.source]:
            # Позиция сохраняется при замене услуги; технический tie_id относится к одной версии.
            business_key = {f"{tie.owner}_bk": row[f"{tie.owner}_bk"]}
            key_values = [anchors[tie.owner][row[f"{tie.owner}_bk"]]]
            if tie.slot:
                business_key[tie.slot] = row[tie.slot]
                key_values.append(row[tie.slot])
            current_row = conn.execute(sql.SQL("SELECT * FROM anchor.{} WHERE {} AND valid_to IS NULL FOR UPDATE").format(
                sql.Identifier(table), sql.SQL(" AND ").join(sql.SQL("{} = %s").format(sql.Identifier(column))
                                                          for column in tie.key_columns)), key_values)
            names = [column.name for column in current_row.description]
            values = current_row.fetchone()
            current = dict(zip(names, values)) if values else None
            if row["operation"] == "delete":
                if current is None:
                    audit.count(table, "skipped")
                else:
                    close_tie(conn, tie, current, load_date, audit, business_key)
                    audit.count(table, "deleted")
                    audit.change(table, business_key, "delete", {column: current[column] for column in columns}, None)
                continue
            target_id = anchors[tie.target][row[f"{tie.target}_bk"]]
            replacement = current is not None and current[target_column] != target_id
            if replacement and tie.immutable_owner:
                raise ValueError(f"Смена владельца запрещена: {tie.name}")
            if replacement:
                close_tie(conn, tie, current, load_date, audit, business_key)
            if current is None or replacement:
                inserted_id = conn.execute(sql.SQL("INSERT INTO anchor.{} ({}, valid_from) VALUES ({}, %s) RETURNING tie_id").format(
                    sql.Identifier(table), sql.SQL(", ").join(map(sql.Identifier, columns)),
                    sql.SQL(", ").join(sql.Placeholder() for _ in columns)),
                    (*key_values, target_id, load_date)).fetchone()[0]
                outcome = "changed" if replacement else "inserted"
                audit.count(table, outcome)
                audit.change(table, business_key, "change" if replacement else "insert",
                             {column: current[column] for column in columns} if replacement else None,
                             dict(zip(columns, (*key_values, target_id))))
            else:
                inserted_id = current["tie_id"]
                audit.count(table, "skipped")
            # Изменение только цены, класса или места не создаёт новую родительскую связь.
            for attribute in tie.properties:
                historize(conn, attribute.table, "tie_id", inserted_id,
                          resolve_value(attribute, row[attribute.field], knots), load_date, audit, business_key)
