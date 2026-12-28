// tools/prototypes/shared-core/core-hotstrings/src/json.rs

//! A small JSON reader: the core reads its rule data (typography.json) and
//! its tests read the shared vectors without another crate, since CI builds
//! it without a network.

use std::collections::BTreeMap;
use std::ops::Index;

#[derive(Clone, Debug, PartialEq)]
pub enum Value {
	Null,
	Bool(bool),
	Number(f64),
	String(String),
	Array(Vec<Value>),
	Object(BTreeMap<String, Value>),
}

static NULL: Value = Value::Null;

impl Value {
	pub fn get(&self, key: &str) -> Option<&Value> {
		match self {
			Value::Object(map) => map.get(key),
			_ => None,
		}
	}
	pub fn as_str(&self) -> Option<&str> {
		match self {
			Value::String(s) => Some(s),
			_ => None,
		}
	}
	pub fn as_bool(&self) -> Option<bool> {
		match self {
			Value::Bool(b) => Some(*b),
			_ => None,
		}
	}
	pub fn as_i64(&self) -> Option<i64> {
		match self {
			Value::Number(n) if n.fract() == 0.0 => Some(*n as i64),
			_ => None,
		}
	}
	pub fn as_u64(&self) -> Option<u64> {
		self.as_i64().and_then(|n| u64::try_from(n).ok())
	}
	pub fn as_array(&self) -> Option<&Vec<Value>> {
		match self {
			Value::Array(a) => Some(a),
			_ => None,
		}
	}
	pub fn is_null(&self) -> bool {
		*self == Value::Null
	}
}

impl Index<&str> for Value {
	type Output = Value;
	fn index(&self, key: &str) -> &Value {
		self.get(key).unwrap_or(&NULL)
	}
}

impl std::fmt::Display for Value {
	fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
		write!(f, "{self:?}")
	}
}

struct Reader<'a> {
	bytes: &'a [u8],
	at: usize,
}

impl Reader<'_> {
	fn fail<T>(&self, what: &str) -> Result<T, String> {
		Err(format!("{what} at byte {}", self.at))
	}
	fn space(&mut self) {
		while self.at < self.bytes.len() && self.bytes[self.at].is_ascii_whitespace() {
			self.at += 1;
		}
	}
	fn eat(&mut self, byte: u8) -> Result<(), String> {
		self.space();
		if self.bytes.get(self.at) == Some(&byte) {
			self.at += 1;
			Ok(())
		} else {
			self.fail(&format!("expected {:?}", byte as char))
		}
	}
	fn literal(&mut self, word: &str, value: Value) -> Result<Value, String> {
		if self.bytes[self.at..].starts_with(word.as_bytes()) {
			self.at += word.len();
			Ok(value)
		} else {
			self.fail("unknown literal")
		}
	}
	fn hex4(&mut self) -> Result<u32, String> {
		let digits = std::str::from_utf8(self.bytes.get(self.at..self.at + 4).unwrap_or_default()).unwrap_or("");
		let code = u32::from_str_radix(digits, 16).or_else(|_| self.fail("bad \\u escape"))?;
		self.at += 4;
		Ok(code)
	}
	fn string(&mut self) -> Result<String, String> {
		self.eat(b'"')?;
		let mut out = String::new();
		loop {
			let start = self.at;
			while self.at < self.bytes.len() && !matches!(self.bytes[self.at], b'"' | b'\\') {
				self.at += 1;
			}
			out.push_str(std::str::from_utf8(&self.bytes[start..self.at]).or_else(|_| self.fail("bad UTF-8"))?);
			match self.bytes.get(self.at) {
				Some(b'"') => {
					self.at += 1;
					return Ok(out);
				}
				Some(b'\\') => {
					self.at += 1;
					let escaped = *self.bytes.get(self.at).ok_or("unfinished escape")?;
					self.at += 1;
					match escaped {
						b'n' => out.push('\n'),
						b't' => out.push('\t'),
						b'r' => out.push('\r'),
						b'b' => out.push('\u{8}'),
						b'f' => out.push('\u{c}'),
						b'u' => {
							let mut code = self.hex4()?;
							if (0xD800..0xDC00).contains(&code) && self.bytes[self.at..].starts_with(b"\\u") {
								self.at += 2;
								let low = self.hex4()?;
								code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
							}
							out.push(char::from_u32(code).ok_or("bad scalar")?);
						}
						other => out.push(other as char),
					}
				}
				_ => return self.fail("unfinished string"),
			}
		}
	}
	fn value(&mut self) -> Result<Value, String> {
		self.space();
		match self.bytes.get(self.at) {
			Some(b'{') => {
				self.at += 1;
				let mut map = BTreeMap::new();
				self.space();
				if self.bytes.get(self.at) == Some(&b'}') {
					self.at += 1;
					return Ok(Value::Object(map));
				}
				loop {
					let key = self.string()?;
					self.eat(b':')?;
					map.insert(key, self.value()?);
					self.space();
					match self.bytes.get(self.at) {
						Some(b',') => self.at += 1,
						Some(b'}') => {
							self.at += 1;
							return Ok(Value::Object(map));
						}
						_ => return self.fail("expected , or }"),
					}
					self.space();
				}
			}
			Some(b'[') => {
				self.at += 1;
				let mut list = Vec::new();
				self.space();
				if self.bytes.get(self.at) == Some(&b']') {
					self.at += 1;
					return Ok(Value::Array(list));
				}
				loop {
					list.push(self.value()?);
					self.space();
					match self.bytes.get(self.at) {
						Some(b',') => self.at += 1,
						Some(b']') => {
							self.at += 1;
							return Ok(Value::Array(list));
						}
						_ => return self.fail("expected , or ]"),
					}
				}
			}
			Some(b'"') => self.string().map(Value::String),
			Some(b't') => self.literal("true", Value::Bool(true)),
			Some(b'f') => self.literal("false", Value::Bool(false)),
			Some(b'n') => self.literal("null", Value::Null),
			Some(_) => {
				let start = self.at;
				while self.at < self.bytes.len()
					&& matches!(self.bytes[self.at], b'-' | b'+' | b'.' | b'e' | b'E' | b'0'..=b'9')
				{
					self.at += 1;
				}
				let text = std::str::from_utf8(&self.bytes[start..self.at]).unwrap_or("");
				text.parse().map(Value::Number).or_else(|_| self.fail("bad number"))
			}
			None => self.fail("unexpected end"),
		}
	}
}

/// Reads one JSON document.
pub fn parse(text: &str) -> Result<Value, String> {
	let mut reader = Reader {
		bytes: text.as_bytes(),
		at: 0,
	};
	let value = reader.value()?;
	reader.space();
	if reader.at != reader.bytes.len() {
		return reader.fail("trailing text");
	}
	Ok(value)
}
