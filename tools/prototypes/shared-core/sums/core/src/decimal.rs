// tools/prototypes/shared-core/sums/core/src/decimal.rs

//! ==============================================================================
//! MODULE: Exact decimal numbers
//! DESCRIPTION:
//! A decimal number as a 128-bit integer and a power of ten, so that 0.1 + 0.2
//! is 0.3 on every system. It reproduces what java.math.BigDecimal does for the
//! sums: exact addition, subtraction and product, a quotient rounded to sixteen
//! significant digits half to even (MathContext.DECIMAL64), and a final rounding
//! half up.
//!
//! FEATURES & RATIONALE:
//! 1. Every operation is checked: a number beyond 38 digits is no result, never
//!    a wrapped or approximated one.
//! 2. No allocation and no dependency, so the same code builds for a phone, a
//!    DLL and WebAssembly.
//! ==============================================================================

/// The significant digits a quotient keeps, as MathContext.DECIMAL64.
pub const QUOTIENT_DIGITS: u32 = 16;

/// How a number is rounded to a count of significant digits.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Rounding {
	HalfUp,
	HalfEven,
}

/// mantissa × 10^exponent.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Decimal {
	pub mantissa: i128,
	pub exponent: i32,
}

fn power_of_ten(count: u32) -> Option<i128> {
	10i128.checked_pow(count)
}

/// How many decimal digits the magnitude has; zero has one.
pub fn digit_count(value: u128) -> u32 {
	if value == 0 {
		return 1;
	}
	value.ilog10() + 1
}

impl Decimal {
	/// Reads « 12 », « 12.5 », « .5 » or « 5. »; None for anything else.
	pub fn parse(digits: &[char]) -> Option<Decimal> {
		let mut mantissa: i128 = 0;
		let mut exponent: i32 = 0;
		let mut seen_point = false;
		let mut seen_digit = false;
		for &sign in digits {
			if sign == '.' {
				if seen_point {
					return None;
				}
				seen_point = true;
				continue;
			}
			let digit = sign.to_digit(10)?;
			seen_digit = true;
			mantissa = mantissa.checked_mul(10)?.checked_add(digit as i128)?;
			if seen_point {
				exponent -= 1;
			}
		}
		seen_digit.then_some(Decimal { mantissa, exponent })
	}

	pub fn is_zero(self) -> bool {
		self.mantissa == 0
	}

	pub fn negate(self) -> Option<Decimal> {
		Some(Decimal { mantissa: self.mantissa.checked_neg()?, exponent: self.exponent })
	}

	/// This number divided by a hundred.
	pub fn percent(self) -> Option<Decimal> {
		Some(Decimal { mantissa: self.mantissa, exponent: self.exponent.checked_sub(2)? })
	}

	/// Both numbers written with the smaller exponent.
	fn aligned(self, other: Decimal) -> Option<(i128, i128, i32)> {
		let exponent = self.exponent.min(other.exponent);
		let left = self.mantissa.checked_mul(power_of_ten((self.exponent - exponent) as u32)?)?;
		let right = other.mantissa.checked_mul(power_of_ten((other.exponent - exponent) as u32)?)?;
		Some((left, right, exponent))
	}

	pub fn add(self, other: Decimal) -> Option<Decimal> {
		let (left, right, exponent) = self.aligned(other)?;
		Some(Decimal { mantissa: left.checked_add(right)?, exponent })
	}

	pub fn subtract(self, other: Decimal) -> Option<Decimal> {
		self.add(other.negate()?)
	}

	pub fn multiply(self, other: Decimal) -> Option<Decimal> {
		Some(Decimal {
			mantissa: self.mantissa.checked_mul(other.mantissa)?,
			exponent: self.exponent.checked_add(other.exponent)?,
		})
	}

	/// The quotient to sixteen significant digits, half to even; None for a zero divisor.
	pub fn divide(self, other: Decimal) -> Option<Decimal> {
		if other.is_zero() {
			return None;
		}
		let negative = (self.mantissa < 0) != (other.mantissa < 0);
		let dividend = self.mantissa.unsigned_abs();
		let divisor = other.mantissa.unsigned_abs();
		// Enough digits that one beyond the sixteenth is known exactly.
		let shift =
			(QUOTIENT_DIGITS + 1 + digit_count(divisor)).saturating_sub(digit_count(dividend));
		let scaled = dividend.checked_mul(10u128.checked_pow(shift)?)?;
		let quotient = scaled / divisor;
		let inexact = scaled % divisor != 0;
		let (kept, dropped) = round_magnitude(quotient, QUOTIENT_DIGITS, Rounding::HalfEven, inexact)?;
		let magnitude = i128::try_from(kept).ok()?;
		let exponent = self.exponent.checked_sub(other.exponent)?.checked_sub(shift as i32)?;
		Some(Decimal {
			mantissa: if negative { -magnitude } else { magnitude },
			exponent: exponent.checked_add(dropped as i32)?,
		})
	}

	/// This number with at most `digits` significant digits.
	pub fn round(self, digits: u32, rounding: Rounding) -> Option<Decimal> {
		let (kept, dropped) = round_magnitude(self.mantissa.unsigned_abs(), digits, rounding, false)?;
		let magnitude = i128::try_from(kept).ok()?;
		Some(Decimal {
			mantissa: if self.mantissa < 0 { -magnitude } else { magnitude },
			exponent: self.exponent.checked_add(dropped as i32)?,
		})
	}

	/// The number without exponent nor trailing zeros: « 0.15 », « 3000000 », « -2.5 ».
	pub fn plain(self) -> String {
		if self.is_zero() {
			return "0".to_string();
		}
		let (mut mantissa, mut exponent) = (self.mantissa, self.exponent);
		while mantissa % 10 == 0 {
			mantissa /= 10;
			exponent += 1;
		}
		let digits = mantissa.unsigned_abs().to_string();
		let mut text = String::new();
		if mantissa < 0 {
			text.push('-');
		}
		if exponent >= 0 {
			text.push_str(&digits);
			text.extend(std::iter::repeat('0').take(exponent as usize));
			return text;
		}
		let point = digits.len() as i64 + exponent as i64;
		if point > 0 {
			text.push_str(&digits[..point as usize]);
			text.push('.');
			text.push_str(&digits[point as usize..]);
		} else {
			text.push_str("0.");
			text.extend(std::iter::repeat('0').take((-point) as usize));
			text.push_str(&digits);
		}
		text
	}
}

/// Keeps `digits` significant digits of a magnitude; returns them and how many were dropped.
/// `inexact` says that something below the last digit was already left out.
fn round_magnitude(value: u128, digits: u32, rounding: Rounding, inexact: bool) -> Option<(u128, u32)> {
	let count = digit_count(value);
	if count <= digits {
		return Some((value, 0));
	}
	let dropped = count - digits;
	let unit = 10u128.checked_pow(dropped)?;
	let (mut kept, rest) = (value / unit, value % unit);
	let half = unit / 2;
	let up = match rest.cmp(&half) {
		std::cmp::Ordering::Greater => true,
		std::cmp::Ordering::Less => false,
		std::cmp::Ordering::Equal => match rounding {
			Rounding::HalfUp => true,
			Rounding::HalfEven => inexact || kept % 2 == 1,
		},
	};
	if up {
		kept += 1;
	}
	Some((kept, dropped))
}
