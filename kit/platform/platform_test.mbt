///|
test "absolutize keeps backslashes and parent components on Unix" {
  if @platform.os() == Windows {
    return
  }
  inspect(@platform.absolutize("/tmp/a\\b"), content="/tmp/a\\b")
  inspect(
    @platform.absolutize("/tmp/./link/../x//y"),
    content="/tmp/link/../x/y",
  )
  inspect(@platform.absolutize("/"), content="/")
}

///|
test "double backslashes are not UNC prefixes on Unix" {
  if @platform.os() == Windows {
    return
  }
  inspect(@platform.is_absolute("\\\\server\\share"), content="false")
  inspect(@platform.join("/base", "\\\\x"), content="/base/\\\\x")
}

///|
test "path helpers" {
  @debug.debug_inspect(
    @platform.parent("/a/b/c.typ"),
    content=(
      #|Some("/a/b")
    ),
  )
  @debug.debug_inspect(
    @platform.parent("/a"),
    content=(
      #|Some("/")
    ),
  )
  @debug.debug_inspect(@platform.parent("/"), content="None")
  @debug.debug_inspect(
    @platform.parent("c.typ"),
    content=(
      #|Some("")
    ),
  )
  @debug.debug_inspect(
    @platform.file_name("/a/b/c.typ"),
    content=(
      #|Some("c.typ")
    ),
  )
  @debug.debug_inspect(@platform.file_name("/a/.."), content="None")
  inspect(@platform.join("/a", "b"), content="/a/b")
  inspect(@platform.join("/a/", "b"), content="/a/b")
  inspect(@platform.join("/a", "/b"), content="/b")
}

///|
test "file errors" {
  let err = try @platform.read_file("/nonexistent/typst-mbt-test") catch {
    e => "\{@debug.to_string(e.kind())}: \{e}"
  } noraise {
    _ => "ok"
  }
  inspect(err, content="NotFound: No such file or directory (os error 2)")
  let err = try @platform.read_file("a\u{0}b") catch {
    e => "\{@debug.to_string(e.kind())}: \{e}"
  } noraise {
    _ => "ok"
  }
  inspect(
    err,
    content="InvalidInput: file name contained an unexpected NUL byte",
  )
  // The directory of the tests is the module's or the package's.
  let dir = if @platform.exists("kit/platform") { "kit/platform" } else { "." }
  let err = try @platform.read_file(dir) catch {
    e => "\{@debug.to_string(e.kind())}: \{e}"
  } noraise {
    _ => "ok"
  }
  inspect(err, content="IsADirectory: Is a directory (os error 21)")
}

///|
test "os errors" {
  inspect(
    @platform.os_error(2),
    content="No such file or directory (os error 2)",
  )
  inspect(@platform.os_error(24), content="Too many open files (os error 24)")
  @debug.debug_inspect(@platform.os_error(2).kind(), content="NotFound")
}

///|
test "monotonic clock" {
  let start = @platform.monotonic_nanos()
  let mut sum = 0
  for i in 0..<100000 {
    sum += i
  }
  inspect(sum > 0 && @platform.monotonic_nanos() >= start, content="true")
}

///|
test "is_same_file" {
  // The directory of the tests is the module's or the package's.
  let dir = if @platform.exists("kit/platform") { "kit/platform" } else { "." }
  let file = @platform.join(dir, "moon.pkg")
  inspect(@platform.is_same_file(file, file), content="true")
  inspect(
    @platform.is_same_file(file, @platform.join(dir, "./moon.pkg")),
    content="true",
  )
  inspect(
    @platform.is_same_file(file, @platform.join(dir, "platform.mbt")),
    content="false",
  )
  let missing = try
    @platform.is_same_file(file, @platform.join(dir, "no-such-file"))
  catch {
    err => err.kind() == NotFound
  } noraise {
    _ => false
  }
  inspect(missing, content="true")
}

///|
test "read_dir: the entries without `.` and `..`" {
  let dir = "_build/kit_platform_test/listing"
  @platform.create_dir_all(@platform.join(dir, "sub"))
  @platform.write_file(@platform.join(dir, "a.txt"), b"a")
  @platform.write_file(@platform.join(dir, ".hidden"), b"")
  @platform.write_file(@platform.join(dir, "sub/inside"), b"")
  let names = @platform.read_dir(dir)
  names.sort()
  inspect(names.join(", "), content="sub, a.txt, .hidden")
  let entries = @platform.read_dir_entries(dir).map(entry => entry.name)
  entries.sort()
  inspect(entries.join(", "), content="sub, a.txt, .hidden")
  inspect(
    @platform.read_dir(@platform.join(dir, "sub")).join(", "),
    content="inside",
  )
}
