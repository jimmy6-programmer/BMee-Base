"""Debug script: simulate the validator logic directly outside of Flutter"""
import sys

# ── Mobile Money validator (CURRENT file version) ──────────────────────────
def _validatePhoneNumber_current(value, country):
    trimmed = value.strip()
    if trimmed == "": return False
    digits = ''.join(c for c in trimmed if c.isdigit())
    if len(digits) < 9: return False
    countryCodeMap = {'RW': '+250', 'CM': '+237'}
    if country == 'RW' or country == 'CM':
        expectedDigits = countryCodeMap[country].replace('+', '')
        if expectedDigits is not None and not digits.startswith(expectedDigits):
            return False
    return True

# ── Card validator ─────────────────────────────────────────────────────────
def _cardNumberValid(controller_text):
    return controller_text.replaceAll(' ', '').length == 16

print("=== Mobile Money Validator Tests ===")
tests_mm = [
    ("", None, "empty"),
    ("+250 788 123 456", "RW", "Rwanda valid"),
    ("+237 612 345 67", "CM", "Cameroon valid"),
    ("+351 912 345 678", "RW", "Wrong country code for RW"),
    ("788123456", "RW", "No prefix, digits-only"),
    ("12345678", "RW", "Too short"),
]
for value, country, label in tests_mm:
    result = _validatePhoneNumber_current(value, country)
    print(f"  {label:30s}: {result}  (value={value!r}, country={country!r})")

print("\n=== Card Number Validator Tests ===")
tests_card = [
    ("1234 5678 9012 3456", True, "16 digits formatted"),
    ("1234567890123456", True, "16 digits unformatted"),
    ("1234 5678 9012 345", False, "15 digits"),
    ("1234 5678 9012 34", False, "14 digits"),
]
for value, expected, label in tests_card:
    result = _cardNumberValid(value)
    status = "PASS" if result == expected else "FAIL"
    print(f"  [{status}] {label:30s}: got={result} exp={expected}")
