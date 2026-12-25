// Port of `hayro-jbig2/src/arithmetic_decoder.rs`.
//
// Note: This is a copy of the arithmetic decoder from `hayro-jpeg2000`,
// keep the two in sync.
//
// The arithmetic decoder, described in Annex C.
//
// The arithmetic decoder keeps track of some state and continuously receives
// context labels as input, each time yielding a new bit from the original data
// as output.
//
// (Upstream passes `&mut ArithmeticDecoderContext` into a context vector;
// here the contexts are `FixedArray[Byte]`s (bits 0-6 = index, bit 7 = mps,
// as upstream's packed `u8`) and the decoder takes the array and the index.)

///|
priv struct ArithmeticDecoder {
  /// The underlying encoded data.
  data : BytesView
  /// The C-register (see Table C.1).
  mut c : UInt32
  /// The A-register (see Table C.1).
  mut a : UInt32
  /// The pointer to the current byte.
  mut base_pointer : Int32
  /// The bit shift counter.
  mut shift_count : UInt32
}

///|
fn ArithmeticDecoder::new(data : BytesView) -> ArithmeticDecoder {
  let decoder = { data, c: 0, a: 0, base_pointer: 0, shift_count: 0, }
  decoder.initialize()
  decoder
}

///|
/// Read the next bit using the given context label.
#inline
fn ArithmeticDecoder::read_bit(
  self : ArithmeticDecoder,
  contexts : FixedArray[Byte],
  index : Int32,
) -> UInt32 {
  self.decode(contexts, index)
}

///|
/// The INITDEC procedure from C.3.5.
///
/// We use the version from Annex G in <https://www.itu.int/rec/T-REC-T.88-201808-I>.
fn ArithmeticDecoder::initialize(self : ArithmeticDecoder) -> Unit {
  self.c = (self.current_byte().to_uint() ^ 0xff) << 16
  self.read_byte()
  self.c = self.c << 7
  self.shift_count -= 7
  self.a = 0x8000
}

///|
/// The BYTEIN procedure from C.3.4.
///
/// We use the version from Annex G from <https://www.itu.int/rec/T-REC-T.88-201808-I>.
#inline
fn ArithmeticDecoder::read_byte(self : ArithmeticDecoder) -> Unit {
  if self.current_byte() == 0xff {
    let b1 = self.next_byte()
    if b1 > 0x8f {
      self.shift_count = 8
    } else {
      self.base_pointer += 1
      self.c = self.c + 0xfe00 - (self.current_byte().to_uint() << 9)
      self.shift_count = 7
    }
  } else {
    self.base_pointer += 1
    self.c = self.c + 0xff00 - (self.current_byte().to_uint() << 8)
    self.shift_count = 8
  }
}

///|
/// The RENORMD procedure from C.3.3.
#inline
fn ArithmeticDecoder::renormalize(self : ArithmeticDecoder) -> Unit {
  // Original code:
  // loop {
  //     if self.shift_count == 0 {
  //         self.read_byte();
  //     }
  //
  //     self.a <<= 1;
  //     self.c <<= 1;
  //     self.shift_count -= 1;
  //
  //     if self.a & 0x8000 != 0 {
  //         break;
  //     }
  // }

  // Optimization: Batch shifts.
  while (self.a & 0x8000) == 0 {
    if self.shift_count == 0 {
      self.read_byte()
    }
    let shifts_needed = self.a.clz().reinterpret_as_uint() - 16
    let batch = if shifts_needed < self.shift_count {
      shifts_needed
    } else {
      self.shift_count
    }
    let batch_i = batch.reinterpret_as_int()
    self.a = self.a << batch_i
    self.c = self.c << batch_i
    self.shift_count -= batch
  }
}

// (`exchange_lps` / `exchange_mps` are kept upstream only "for reference";
// the unified branchless version in `decode` is what runs.)

///|
/// The DECODE procedure from C.3.2.
///
/// We use the version from Annex G from <https://www.itu.int/rec/T-REC-T.88-201808-I>.
#inline
fn ArithmeticDecoder::decode(
  self : ArithmeticDecoder,
  contexts : FixedArray[Byte],
  index : Int32,
) -> UInt32 {
  let context = contexts[index].to_uint()
  // (`QE_TABLE[context.index()]`, packed into one word; see `qe_packed`.)
  let qe_entry = qe_packed[(context & 0x7F).reinterpret_as_int()]
  let qe = qe_entry & 0xFFFF
  let mps = context >> 7
  self.a -= qe

  // This is a faster version that reduces branching, which has shown
  // itself to be the main limiting factor for better performance.
  // We short-circuit the case where just the most probably symbol is
  // returned, and otherwise use a code path that works for both,
  // MPS_EXCHANGE and LPS_EXCHANGE.
  if self.c >> 16 < self.a && (self.a & 0x8000) != 0 {
    return mps
  }

  // Unified branchless MPS_EXCHANGE / LPS_EXCHANGE.
  //
  // exchange_mps: d = mps ^ cond,       flip when cond,      index = cond*nlps + inv*nmps
  // exchange_lps: d = mps ^ inv_cond,   flip when inv_cond,  index = cond*nmps + inv*nlps
  //
  // This is equivalent to XOR-ing cond with is_lps, so we can handle
  // both paths with a single branchless computation.
  //
  // As can be seen above, renormalization is always performed.
  let is_lps : UInt32 = if self.c >> 16 >= self.a { 1 } else { 0 }

  // LPS: C -= A << 16 (no-op when MPS).
  let lps_mask = 0U - is_lps // 0xFFFF_FFFF if LPS, 0 if MPS
  self.c -= (self.a << 16) & lps_mask

  // Same condition as in exchange_mps / exchange_lps.
  let cond : UInt32 = if self.a < qe { 1 } else { 0 }

  // LPS: a = qe (no-op when MPS, a stays as a - qe).
  self.a = (self.a & lps_mask.lnot()) | (qe & lps_mask)

  // unified: d = mps ^ (cond ^ is_lps)
  let d = mps ^ cond ^ is_lps

  // unified: flip mps when (cond ^ is_lps) & switch
  let flip = (cond ^ is_lps) & (qe_entry >> 31)

  // unified: the result is always exactly nmps or nlps —
  //          pick nlps when (cond ^ is_lps) == 1, nmps otherwise.
  let new_index = if (cond ^ is_lps) != 0 {
    (qe_entry >> 24) & 0x7F
  } else {
    (qe_entry >> 16) & 0x7F
  }
  contexts[index] = (((mps ^ flip) << 7) | new_index).to_byte()
  self.renormalize()
  d
}

///|
#inline
fn ArithmeticDecoder::current_byte(self : ArithmeticDecoder) -> Byte {
  let p = self.base_pointer
  if p >= 0 && p < self.data.length() {
    self.data[p]
  } else {
    // "The number of bytes corresponding to the coding passes is
    // specified in the packet header. Often at that point there are
    // more symbols to be decoded. Therefore, the decoder shall extend
    // the input bit stream to the arithmetic coder with 0xFF bytes,
    // as necessary, until all symbols have been decoded."
    0xFF
  }
}

///|
#inline
fn ArithmeticDecoder::next_byte(self : ArithmeticDecoder) -> Byte {
  let p = self.base_pointer + 1
  if p >= 0 && p < self.data.length() {
    self.data[p]
  } else {
    0xFF
  }
}

///|
/// A fresh context vector (`vec![ArithmeticDecoderContext::default(); n]`).
fn new_contexts(n : Int32) -> FixedArray[Byte] {
  FixedArray::make(n, b'\x00')
}

///|
/// `qe_table` packed as `qe | nmps << 16 | nlps << 24 | switch << 31`.
let qe_packed : ReadOnlyArray[UInt32] = [
  0x81015601U, 0x06023401U, 0x09031801U, 0x0C040AC1U, 0x1D050521U, 0x21260221U,
  0x86075601U, 0x0E085401U, 0x0E094801U, 0x0E0A3801U, 0x110B3001U, 0x120C2401U,
  0x140D1C01U, 0x151D1601U, 0x8E0F5601U, 0x0E105401U, 0x0F115101U, 0x10124801U,
  0x11133801U, 0x12143401U, 0x13153001U, 0x13162801U, 0x14172401U, 0x15182201U,
  0x16191C01U, 0x171A1801U, 0x181B1601U, 0x191C1401U, 0x1A1D1201U, 0x1B1E1101U,
  0x1C1F0AC1U, 0x1D2009C1U, 0x1E2108A1U, 0x1F220521U, 0x20230441U, 0x212402A1U,
  0x22250221U, 0x23260141U, 0x24270111U, 0x25280085U, 0x26290049U, 0x272A0025U,
  0x282B0015U, 0x292C0009U, 0x2A2D0005U, 0x2B2D0001U, 0x2E2E5601U,
]
