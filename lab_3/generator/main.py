"""Генерация JSON-пакетов, контрольных результатов и необязательная публикация в staging."""

import argparse
import hashlib
import json
from importlib.metadata import version
from pathlib import Path

from generator.config import ENTITY_TABLES, KNOTS, LOAD_DATES, LOCALE, SEED
from generator.scenarios import build_dataset
from generator.validation import field_version_counts, hotel_monthly_nights, validate_dataset, visa_problems


def serialize(value):
    """Создаёт одинаковые UTF-8 байты при повторных запусках с тем же seed."""
    return (json.dumps(value, ensure_ascii=False, sort_keys=True, indent=2) + "\n").encode("utf-8")


def export_dataset(output_dir, packages, snapshots, seed):
    """Сохраняет три пакета, справочники и результаты контрольных сценариев."""
    output_dir.mkdir(parents=True, exist_ok=True)
    files = {f"{package['load_date']}.json": package for package in packages}
    files["knots.json"] = {name: [{"code": code, "name": label} for code, label in rows]
                           for name, rows in KNOTS.items()}
    files["expected.json"] = {
        "anchor_counts": {table: len(snapshots[-1][table]) for table in ENTITY_TABLES},
        "field_version_counts": field_version_counts(snapshots),
        "unchanged_fields": ["bookings.creation_date", "customer_bookings.customer_bk", "customer_visas.customer_bk"],
        "frozen_booking": {"booking_bk": "B001", "totals": ["80000.00"] * 3},
        "hotel_price_history": {"hotel_bk": "H001", "versions": [
            {"price": "5000.00", "valid_from": LOAD_DATES[0], "valid_to": "2026-01-14"},
            {"price": "6500.00", "valid_from": LOAD_DATES[1], "valid_to": "2026-02-14"},
            {"price": "8000.00", "valid_from": LOAD_DATES[2], "valid_to": None}]},
        "hotel_h001_monthly_nights": hotel_monthly_nights(snapshots[-1], "H001"),
        "visa_problems_by_load_date": {day: visa_problems(state) for day, state in zip(LOAD_DATES, snapshots)},
        "completed_bookings": ["B001", "B002", "B009"],
        "cancelled_bookings": ["B008", "B010"],
        "individual_tour": {"booking_bk": "B004", "old_tour": "T004", "new_tour": "T013"},
        "agreed_amendments": {booking: [state["bookings"][(booking,)]["total"] for state in snapshots]
                              for booking in ("B004", "B006", "B010", "B011")},
    }
    manifest = {"seed": seed, "faker_version": version("Faker"), "locale": LOCALE,
                "load_dates": list(LOAD_DATES), "files": {},
                "row_counts": {package["load_date"]: {table: len(rows) for table, rows in package["tables"].items()}
                               for package in packages}}
    for name, value in sorted(files.items()):
        content = serialize(value)
        (output_dir / name).write_bytes(content)
        # Хешируется содержимое файла; время генерации не влияет на эталон.
        manifest["files"][name] = hashlib.sha256(content).hexdigest()
    (output_dir / "manifest.json").write_bytes(serialize(manifest))
    return manifest


def main():
    """Выполняет генерацию, валидацию и выбранный режим публикации источника."""
    parser = argparse.ArgumentParser(description="Генератор трёх исторических пакетов лабораторной № 3")
    parser.add_argument("--seed", type=int, default=SEED, help="Начальное состояние Faker")
    parser.add_argument("--output-dir", type=Path, default=Path(__file__).resolve().parents[1] / "data" / "staging")
    parser.add_argument("--load", action="store_true", help="Также опубликовать пакеты в staging")
    parser.add_argument("--date", choices=LOAD_DATES, help="Опубликовать только указанную дату при наличии предыдущих")
    args = parser.parse_args()
    if args.date and not args.load:
        parser.error("Параметр --date используется вместе с --load")
    packages, snapshots = build_dataset(args.seed)
    validate_dataset(packages, snapshots)
    # Проверка всего набора предшествует публикации даже при выборе одной даты.
    if args.load:
        from generator.source_loader import connect, publish_package

        with connect() as conn:
            for package in packages:
                if args.date is None or package["load_date"] == args.date:
                    result = publish_package(conn, package)
                    print(f"Пакет {package['load_date']}: {result}")
    manifest = export_dataset(args.output_dir, packages, snapshots, args.seed)
    print(json.dumps({"seed": args.seed, "load_dates": manifest["load_dates"],
                      "source_rows": sum(sum(counts.values()) for counts in manifest["row_counts"].values())},
                     ensure_ascii=False))


if __name__ == "__main__":
    main()
