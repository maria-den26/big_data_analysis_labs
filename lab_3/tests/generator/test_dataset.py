"""Контрольные бизнес-сценарии, воспроизводимость и отклонение противоречивых данных."""

import hashlib
import tempfile
import unittest
from copy import deepcopy
from pathlib import Path

from generator.config import SEED
from generator.entities import change
from generator.main import export_dataset, serialize
from generator.relationships import booking_cost
from generator.scenarios import build_dataset
from generator.validation import hotel_monthly_nights, validate_dataset, validate_snapshot, visa_problems


class DatasetTests(unittest.TestCase):
    """Проверяет результаты сценариев независимо от будущего загрузчика якорной модели."""

    @classmethod
    def setUpClass(cls):
        """Один раз строит исходный набор для независимых проверок."""
        cls.packages, cls.snapshots = build_dataset()

    def test_reproducibility_and_export(self):
        """Повторный seed даёт одинаковые файлы и проверяемые SHA-256."""
        repeated, snapshots = build_dataset()
        self.assertEqual(self.packages, repeated)
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            first = export_dataset(path, self.packages, self.snapshots, SEED)
            before = {file.name: file.read_bytes() for file in path.iterdir()}
            self.assertEqual(first, export_dataset(path, repeated, snapshots, SEED))
            self.assertEqual(before, {file.name: file.read_bytes() for file in path.iterdir()})
            for name, digest in first["files"].items():
                self.assertEqual(hashlib.sha256((path / name).read_bytes()).hexdigest(), digest)

    def test_other_seed_preserves_business_controls(self):
        """Другой seed меняет синтетические имена, сохраняя бизнес-сценарии."""
        packages, snapshots = build_dataset(SEED + 1)
        self.assertNotEqual(serialize(packages), serialize(self.packages))
        validate_dataset(packages, snapshots)

    def test_history_coverage_and_replay(self):
        """Инкременты восстанавливают снимки; изменяемые поля имеют 2–3 состояния."""
        coverage = validate_dataset(self.packages, self.snapshots)
        self.assertEqual(coverage["hotels.price"], 3)
        self.assertEqual(coverage["bookings.creation_date"], 1)
        self.assertEqual(coverage["customer_visas.customer_bk"], 1)

    def test_frozen_contract_and_market_prices(self):
        """Договор остаётся 80 000 ₽, хотя расчёт по текущим ценам меняется."""
        # Числа заданы независимо от расчётной функции, чтобы не проверять генератор им самим.
        self.assertEqual([state["bookings"][("B001",)]["total"] for state in self.snapshots], ["80000.00"] * 3)
        self.assertEqual([booking_cost(state, "B001") for state in self.snapshots],
                         ["80000.00", "90500.00", "101000.00"])

    def test_individual_tour_and_agreed_supplement(self):
        """Индивидуальный договор меняет тур и сумму без изменения общего тура T004."""
        self.assertEqual(self.snapshots[0]["tour_bookings"][("B004",)]["tour_bk"], "T004")
        self.assertEqual(self.snapshots[1]["tour_bookings"][("B004",)]["tour_bk"], "T013")
        self.assertEqual([state["bookings"][("B004",)]["total"] for state in self.snapshots],
                         ["78300.00", "99650.00", "99650.00"])
        self.assertEqual(self.snapshots[1]["tour_hotels"][("T004", "main")]["hotel_bk"], "H004")

    def test_visa_renewal_and_problem(self):
        """Продление исправляет V001, а V003 остаётся просроченной на дату вылета."""
        self.assertEqual([visa_problems(state) for state in self.snapshots],
                         [["B001", "B003"], ["B003", "B004"], ["B003"]])

    def test_month_boundary_and_cancellations(self):
        """Четыре январские и три февральские ночи учитываются для двух покупателей."""
        self.assertEqual(hotel_monthly_nights(self.snapshots[-1], "H001"), {"2026-01": 8, "2026-02": 6})
        deleted = sum(row.get("operation") == "delete" for rows in self.packages[-1]["tables"].values() for row in rows)
        self.assertEqual(deleted, 7)
        for booking in ("B008", "B010"):
            self.assertEqual(self.snapshots[-1]["bookings"][(booking,)]["total"], "0.00")

    def test_multiple_hotels_and_fixed_amendment(self):
        """Размещение на 3 и 4 ночи даёт 96 600 ₽; последующее изменение не переоценивает договор."""
        self.assertEqual(self.snapshots[1]["bookings"][("B006",)]["total"], "96600.00")
        self.assertEqual(booking_cost(self.snapshots[2], "B006"), "88600.00")
        self.assertEqual(self.snapshots[2]["bookings"][("B006",)]["total"], "96600.00")

    def test_existing_visa_has_no_second_fee(self):
        """Повторная поездка C001 использует имеющуюся визу без начисления её оформления."""
        self.assertEqual(self.snapshots[2]["bookings"][("B017",)]["total"], "108450.00")
        self.assertFalse(self.snapshots[2]["booking_visas"][("B017", "entry")]["requires_processing"])

    def test_invalid_visa_owner(self):
        """Виза другого клиента не принимается даже при совпадении страны."""
        state = deepcopy(self.snapshots[-1])
        change(state, "booking_visas", ("B017", "entry"), visa_bk="V002")
        with self.assertRaisesRegex(ValueError, "Виза другого клиента"):
            validate_snapshot(state, "2026-02-15")

    def test_invalid_personal_flight(self):
        """После общей замены рейса нельзя оставить старый персональный вылет."""
        state = deepcopy(self.snapshots[1])
        change(state, "booking_flights", ("B007", "outbound"), flight_bk="F013")
        with self.assertRaisesRegex(ValueError, "Персональные перелёты"):
            validate_snapshot(state, "2026-01-15")

    def test_invalid_new_contract_amount(self):
        """Начальная стоимость нового договора должна совпасть с составом услуг."""
        state = deepcopy(self.snapshots[-1])
        change(state, "bookings", "B015", total="999999.00")
        with self.assertRaisesRegex(ValueError, "Неверная начальная стоимость"):
            validate_snapshot(state, "2026-02-15")

    def test_duplicate_passenger_seat(self):
        """Два покупателя общего тура не могут занимать одно место на одном вылете."""
        state = deepcopy(self.snapshots[0])
        change(state, "booking_flights", ("B002", "outbound"), seat="11A")
        with self.assertRaisesRegex(ValueError, "Повторное место"):
            validate_snapshot(state, "2026-01-01")


if __name__ == "__main__":
    unittest.main()
