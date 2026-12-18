///|
priv enum Destination {
  Direct(Output)
  Atomic(String, replace~ : Bool)
}

///|
priv struct Destinations {
  document : Destination
  sidecar : Destination?
  deps : Destination?
}

///|
priv enum FileTarget {
  MapFile
  Document
  Dependencies(String)
}

///|
fn Destinations::prepare(
  world : SystemWorld,
  config : CompileConfig,
) -> Destinations raise @kit.StrError {
  guard config.source_map is Some(Sidecar(map)) else {
    return {
      document: Direct(config.output),
      sidecar: None,
      deps: config.deps.map(dest => Direct(dest)),
    }
  }
  guard! config.output is Path(out)
  let inputs = world.dependencies()
  // Font discovery reads files outside the world's dependency store. Keep
  // them out of watch and deps, but never replace one with an output.
  fn aliases_font(path : String) -> Bool raise @platform.IoError {
    for i in 0..<world.fonts.len() {
      guard world.fonts.source(i) is Some(Path(path=font, ..)) else { continue }
      if same_output_path(path, font) {
        return true
      }
    }
    false
  }
  fn prepare(target : FileTarget) -> Destination raise @kit.StrError {
    let (path, label) = match target {
      MapFile => (map, "source map")
      Document => (out, "output file")
      Dependencies(path) => (path, "dependency file")
    }
    try {
      let replace = match entry_kind(path) {
        None => false
        Some(File) => true
        Some(Symlink) =>
          raise @kit.StrError("\{label} `\{path}` is a symbolic link")
        _ => raise @kit.StrError("\{label} `\{path}` is not a regular file")
      }
      // Check the map first so its diagnostics take precedence. Each output
      // checks the later destinations, including deps on compilation failure.
      let conflicts_deps = !(target is Dependencies(_)) &&
        config.deps is Some(Path(dep)) &&
        same_output_path(path, dep)
      if target is MapFile && conflicts_deps {
        raise @kit.StrError(
          "cannot write dependencies and source map to the same file `\{map}`",
        )
      }
      if conflicts_deps ||
        (target is MapFile && same_output_path(path, out)) ||
        inputs.any(dep => same_output_path(path, dep)) ||
        (replace && aliases_font(path)) {
        raise @kit.StrError(
          "\{label} `\{path}` would overwrite an input or output file",
        )
      }
      Atomic(path, replace~)
    } catch {
      @kit.StrError(_) as err => raise err
      err => raise @kit.StrError("failed to check \{label} `\{path}` (\{err})")
    }
  }
  let sidecar = prepare(MapFile)
  let document = prepare(Document)
  let deps = config.deps.map(dest => {
    match dest {
      Stdout => Direct(Stdout)
      Path(path) => prepare(Dependencies(path))
    }
  })
  { document, sidecar: Some(sidecar), deps, }
}

///|
fn entry_kind(path : String) -> @platform.FileKind? raise @platform.IoError {
  Some(@platform.lstat_kind(path)) catch {
    @platform.IoError(NotFound, _) => None
    err => raise err
  }
}

///|
// Missing files have no identity. Resolve their parents on the host (including
// symlinks followed by `..`) and compare canonical Unicode spellings.
fn same_output_path(
  path : String,
  other : String,
) -> Bool raise @platform.IoError {
  if path == other {
    return true
  }
  try @platform.is_same_file(path, other) catch {
    @platform.IoError(NotFound, _) => ()
    err => raise err
  } noraise {
    same => return same
  }
  // A dangling input link could become readable after publication.
  let other_kind = entry_kind(other)
  if other_kind is Some(Symlink) {
    @platform.stat_kind(other) |> ignore
  }
  // If only one name exists, the filesystem has already distinguished them.
  if other_kind is Some(_) || entry_kind(path) is Some(_) {
    return false
  }
  let a = @platform.absolutize(path)
  let b = @platform.absolutize(other)
  if a == b {
    return true
  }
  // Case sensitivity is a volume property, not an OS property. Use one
  // representative per simple-fold orbit (including both Greek sigmas).
  fn key(name : String) -> Array[Int32] {
    @unicode.nfd(name)
    .iter()
    .map(c => {
      let first = c.to_int()
      let mut least = first
      let mut current = first
      while @unicode.simple_fold_next(current) is Some(next) && next != first {
        if next < least {
          least = next
        }
        current = next
      }
      least
    })
    .collect()
  }
  guard @platform.file_name(a) is Some(x) &&
    @platform.file_name(b) is Some(y) &&
    key(x) == key(y) else {
    return false
  }
  @platform.is_same_file(
    a[:a.length() - x.length()].to_owned(),
    b[:b.length() - y.length()].to_owned(),
  ) catch {
    @platform.IoError(NotFound, _) => false
    err => raise err
  }
}

///|
async fn Destination::write(
  self : Destination,
  data : Bytes,
) -> Unit raise @platform.IoError {
  guard self is Atomic(path, replace~) else {
    guard! self is Direct(dest)
    return dest.write(data)
  }
  let dir = @platform.parent(path).unwrap_or("")
  let tmp = @platform.join(dir, ".typst-\{@platform.monotonic_nanos()}.tmp")
  try {
    // Replacing a private output must not make it readable by other users.
    let file = @fs.open(
      tmp,
      mode=WriteOnly,
      create_mode=CreateNew,
      permission=0o600,
    )
    errdefer (@fs.remove(tmp) catch { _ => () })
    {
      defer file.close()
      file.write(data)
    }
    // Only pre-existing regular files have a single-writer contract.
    @fs.rename(tmp, path, replace~)
  } catch {
    err => raise @platform.IoError(Other, err.to_string())
  }
}
