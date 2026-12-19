## Currency formatting. All money is stored as whole-number integers (no floating point).
class_name Money
extends RefCounted


static func format(amount: int) -> String:
	var negative := amount < 0
	var digits := str(absi(amount))
	var out := ""
	var count := 0
	for i in range(digits.length() - 1, -1, -1):
		out = digits[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return ("-$" if negative else "$") + out


static func format_signed(amount: int) -> String:
	if amount > 0:
		return "+" + format(amount)
	return format(amount)
