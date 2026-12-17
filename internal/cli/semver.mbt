///|
/// The value parser of the version of `update`: `semver::Version::from_str`
/// (semver 1.0.25), with its error messages.
fn parse_semver(v : String) -> Unit raise CliError {
  parse_semver_version(v) catch {
    @kit.StrError(msg) =>
      raise Invalid("invalid value '\{v}' for '[VERSION]': \{msg}")
  }
}

///|
/// The semver crate's `Position` display names.
fn semver_position(pos : Int32) -> String {
  match pos {
    0 => "major version number"
    1 => "minor version number"
    2 => "patch version number"
    3 => "pre-release identifier"
    _ => "build metadata"
  }
}

///|
/// The semver crate's `QuotedChar` (Rust's `Debug` for a `char`).
fn semver_quoted(c : Char) -> String {
  match c {
    '\u{0}' => "'\\0'"
    '\'' => "'\\''"
    '\\' => "'\\\\'"
    '\n' => "'\\n'"
    '\r' => "'\\r'"
    '\t' => "'\\t'"
    _ => "'\{c}'"
  }
}

///|
/// `semver::Version::from_str` (only the validation).
fn parse_semver_version(text : String) -> Unit raise @kit.StrError {
  if text == "" {
    raise @kit.StrError("empty string, expected a semver version")
  }
  let mut rest = text[:]
  let numeric = (pos : Int32) => {
    guard rest =~ (re"^[0-9]+" as digits, after=tail) else {
      match rest {
        [c, ..] =>
          raise @kit.StrError(
            "unexpected character \{semver_quoted(c)} while parsing \{semver_position(pos)}",
          )
        [] =>
          raise @kit.StrError(
            "unexpected end of input while parsing \{semver_position(pos)}",
          )
      }
    }
    if digits is ['0', _, ..] {
      raise @kit.StrError("invalid leading zero in \{semver_position(pos)}")
    }
    let _ = @string.parse_uint64(digits, radix=10) catch {
      _ =>
        raise @kit.StrError("value of \{semver_position(pos)} exceeds u64::MAX")
    }
    rest = tail
  }
  let dot = (pos : Int32) => {
    match rest {
      ['.', .. tail] => rest = tail
      [c, ..] =>
        raise @kit.StrError(
          "unexpected character \{semver_quoted(c)} after \{semver_position(pos)}",
        )
      [] =>
        raise @kit.StrError(
          "unexpected end of input while parsing \{semver_position(pos)}",
        )
    }
  }
  let identifier = (pos : Int32) => {
    rest = for cur = rest {
      guard cur =~ (re"^[0-9A-Za-z\-]+" as seg, after=tail) else {
        raise @kit.StrError(
          "empty identifier segment in \{semver_position(pos)}",
        )
      }
      if pos == 3 && seg =~ re"^0[0-9]+$" {
        raise @kit.StrError("invalid leading zero in \{semver_position(pos)}")
      }
      match tail {
        ['.', .. next] => continue next
        _ => break tail
      }
    }
  }
  numeric(0)
  dot(0)
  numeric(1)
  dot(1)
  numeric(2)
  let mut pos = 2
  if rest is ['-', .. tail] {
    rest = tail
    pos = 3
    identifier(3)
  }
  if rest is ['+', .. tail] {
    rest = tail
    pos = 4
    identifier(4)
  }
  if rest is [c, ..] {
    raise @kit.StrError(
      "unexpected character \{semver_quoted(c)} after \{semver_position(pos)}",
    )
  }
}
