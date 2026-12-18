extends RefCounted


# Java ME truncates the percentage after multiplying. Split off whole
# hundreds so ordinary 0–100% scales also work for 64-bit balances.
@warning_ignore("integer_division")
static func percent_of(value: int, percent: int) -> int:
	return (value / 100) * percent + ((value % 100) * percent) / 100


static func ratio_of(value: int, ratio: float) -> int:
	return percent_of(value, roundi(ratio * 100.0))
