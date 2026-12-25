// Results kept by content (not upstream: the part of comemo that needs no
// constraints).
//
// Upstream memoizes some functions that have no tracked argument: pure
// functions of what their arguments hash to. The ones here are those whose
// results are expensive and that a document asks for again and again:
// decoding a raster image (`RasterImage::new_impl`, `image_raster.mbt`),
// highlighting raw text (`Packed<RawElem>::highlight`, `text_raw.mbt`) and
// the image conversion of the PDF exporter (typst-pdf's `convert_raster`,
// `pdf/image.mbt`). Unlike the memoized calls of `memo.mbt` they need no
// world, introspector, route or sink, so a result is valid for as long as
// the process runs, within a compilation and in the next one.
//
// - A result is found by the 128-bit fingerprint of the arguments, as
//   comemo finds it by their hash. Large data (the bytes of an image) is
//   hashed once per `Bytes` object ([data_hash]), where upstream keeps the
//   hash in the `Bytes` (`LazyHash`). `Bytes` are immutable: an object that
//   is the view of a buffer somebody still writes to must not be hashed.
// - Lifetime is comemo's: every entry has an age, a hit sets it to zero,
//   [evict] adds one to each and drops those above `max_age`. A process
//   that never calls [evict] keeps everything, as one using comemo does.
//   The decode caches are of the same kind ([ContentCache]): syntaxes and
//   themes of `raw`, bibliographies, CSL styles, PDF documents, plugins and
//   the results of their calls (upstream memoizes `RawSyntax::decode`,
//   `RawTheme::decode`, `Bibliography::decode`, `CslStyle::from_data`,
//   `PdfDocument::new`, `Plugin::module`, `PluginFunc::call` and
//   `transition`). They were dropped as a whole on every `max_age`-th
//   [evict] before the stores of memoized calls outlived a compilation;
//   a kept call that holds the module of a plugin needs the plugin's
//   entry to live as long as comemo's does, or `==` between that module
//   and the plugin loaded again says something else than upstream's watch.
// - The three caches of results are used whenever memoization is on
//   ([set_layout_memo_enabled]), in a compilation and outside of one (an
//   export): the switch exists to compare results with and without
//   memoization, and these are memoized results. With it off nothing is
//   looked up and nothing is stored. The decode caches do not ask the
//   switch, as they never did: that a plugin loaded twice is one module
//   is something a document can see (`==`), with one compilation and with
//   memoization off. `evict(0)` empties them like everything else.
// - Results are immutable objects (images, content) or copied by the caller
//   (the array of highlighted lines), like upstream's, which are behind
//   `Arc`s or cloned out of the cache.
// - Errors are kept like results (comemo caches the `Result`): the second
//   use of a broken image reports what the first did.

///|
/// Whether results are kept by content: with memoization on
/// ([set_layout_memo_enabled]), in and outside of compilations.
pub fn content_memo_enabled() -> Bool {
  memo_enabled.val
}

///|
/// What [evict] calls besides dropping its own caches (comemo's
/// `register_evictor`).
let evictors : Array[(Int32) -> Unit] = []

///|
/// Registers a function that [evict] calls with its `max_age` (comemo's
/// `register_evictor`): for caches of packages that `library` does not know.
pub fn register_evictor(f : (Int32) -> Unit) -> Unit {
  evictors.push(f)
}

///|
priv struct ContentEntry[T] {
  value : T
  /// The number of [evict] calls since the entry was made or found.
  mut age : Int32
}

///|
/// The results of a pure function, by the fingerprint of its arguments
/// (comemo's cache of a memoized function without tracked arguments).
pub struct ContentCache[T] {
  priv entries : Map[U128, ContentEntry[T]]
  /// Whether [evict] knows the cache (it does from the first entry on).
  priv mut registered : Bool
}

///|
pub fn[T] ContentCache::new() -> ContentCache[T] {
  { entries: Map([]), registered: false, }
}

///|
/// The result for a key, if there is one. Finding it makes it young again.
///
/// Not in a second run of the recording check (`memo_check.mbt`), which
/// must leave no trace: it evaluates the files that the first run found
/// evaluated, and a plugin that one of them loads would be asked for in
/// every compilation and never get old, where upstream's is evicted (the
/// pinned sequence `plugin` of the `recompile` stage shows the difference:
/// a kept call returns the module of a plugin that upstream has loaded
/// again as another).
pub fn[T] ContentCache::get(self : ContentCache[T], key : U128) -> T? {
  match self.entries.get(key) {
    Some(entry) => {
      if !memo_check_running.val {
        entry.age = 0
      }
      Some(entry.value)
    }
    None => None
  }
}

///|
/// Keeps the result for a key, replacing an earlier one. (Not in a second
/// run of the recording check: see [ContentCache::get].)
pub fn[T] ContentCache::insert(
  self : ContentCache[T],
  key : U128,
  value : T,
) -> Unit {
  if memo_check_running.val {
    return
  }
  if !self.registered {
    self.registered = true
    register_evictor(max_age => self.evict(max_age))
  }
  self.entries[key] = { value, age: 0, }
}

///|
/// comemo's `evict`: every entry gets older by one, and those that were not
/// found for more than `max_age` calls are dropped (all of them for zero).
pub fn[T] ContentCache::evict(self : ContentCache[T], max_age : Int32) -> Unit {
  let dropped = []
  for key, entry in self.entries {
    entry.age += 1
    if entry.age > max_age {
      dropped.push(key)
    }
  }
  for key in dropped {
    self.entries.remove(key)
  }
}

///|
/// The number of results.
pub fn[T] ContentCache::length(self : ContentCache[T]) -> Int32 {
  self.entries.length()
}

///|
/// Drops every result (`evict(0)` for this cache alone).
pub fn[T] ContentCache::clear(self : ContentCache[T]) -> Unit {
  self.entries.clear()
}

// The hash of data.

///|
priv struct DataHashEntry {
  data : Bytes
  hash : U128
  /// The number of [sweep_data_hashes] calls since the hash was asked for.
  mut age : Int32
}

///|
/// `hash128` of data that was hashed before, by the identity of the `Bytes`
/// (upstream: the `LazyHash` inside `Bytes`, so data is hashed once however
/// often it is part of a key). There is no map by identity, so the objects
/// are filed under what is cheap to read of them ([data_probe]).
///
/// An entry keeps its data alive, and an object that the world has replaced
/// (a file is read again after `World::reset`) or that was made for one
/// call (the copy of a glyph's bitmap in an export) is never asked for
/// again. So the table is swept where the things are that ask for hashes:
/// when a compilation starts and in every [evict] ([sweep_data_hashes]). An
/// entry goes with the third sweep after it was last asked for: in a watch
/// session, whose sweeps are the start of a compilation and the `evict`
/// after it, that is a compilation later, and the objects of a host that
/// hands out the same `Bytes` again are hashed once. `evict(0)` drops all.
let data_hashes : Map[Int32, Array[DataHashEntry]] = Map([])

///|
/// Data below this length is hashed on every call: that costs less than
/// finding it.
let data_hash_min_length : Int32 = 256

///|
/// Where an object is filed in [data_hashes]: its length and a few of its
/// bytes (at least [data_hash_min_length] of them exist).
fn data_probe(data : Bytes) -> Int32 {
  let n = data.length()
  let mut h = n
  let step = n / 16
  for i in 0..<16 {
    h = h * 31 + data[i * step].to_int()
  }
  for i in (n - 16)..<n {
    h = h * 31 + data[i].to_int()
  }
  h
}

///|
/// `hash128` of data (upstream `Bytes` hashes as the `u128` of its
/// `LazyHash`): computed once per object and kept by its identity.
pub fn data_hash(data : Bytes) -> U128 {
  if data.length() < data_hash_min_length {
    return data_hash_uncached(data)
  }
  let probe = data_probe(data)
  match data_hashes.get(probe) {
    Some(bucket) => {
      for entry in bucket {
        if physical_equal(entry.data, data) {
          entry.age = 0
          return entry.hash
        }
      }
      let hash = data_hash_uncached(data)
      bucket.push({ data, hash, age: 0, })
      hash
    }
    None => {
      let hash = data_hash_uncached(data)
      data_hashes[probe] = [{ data, hash, age: 0, }]
      hash
    }
  }
}

///|
/// [data_hash] of data that is made for one call and asked for once (the
/// content stream of a page in an export): the same hash, computed and not
/// filed under the object, which nobody will ask for again and which the
/// table would keep alive until its third sweep.
pub fn transient_data_hash(data : Bytes) -> U128 {
  data_hash_uncached(data)
}

///|
fn data_hash_uncached(data : Bytes) -> U128 {
  let h = take_hasher()
  // `[u8]`: a length prefix, then the bytes.
  h.write_usize(data.length())
  h.write_bytes(data[:])
  let hash = h.finish128()
  return_hasher(h)
  hash
}

///|
/// The sweeps an entry of [data_hashes] stays for after it was asked for.
let data_hash_max_age : Int32 = 2

///|
/// Makes the hashes of [data_hashes] older by one and drops those of the
/// objects that were not asked for in more than [data_hash_max_age] sweeps:
/// called when a compilation starts and by [evict].
fn sweep_data_hashes() -> Unit {
  let dropped = []
  for probe, bucket in data_hashes {
    for entry in bucket {
      entry.age += 1
    }
    bucket.retain(entry => entry.age <= data_hash_max_age)
    if bucket.is_empty() {
      dropped.push(probe)
    }
  }
  for probe in dropped {
    data_hashes.remove(probe)
  }
}
